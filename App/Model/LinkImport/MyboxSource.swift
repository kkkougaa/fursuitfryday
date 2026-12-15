import Foundation

/// 네이버 마이박스 공유 폴더. 로그인 없이 공유 페이지와 같은 순서로 읽는다.
/// ① 링크 정보(property) — 이 응답이 NDV_SHARE 쿠키를 준다. 원본 받기에 이 쿠키가 필요하다.
/// ② 폴더 목록(folder/list) — 하위 폴더는 끝까지 따라간다
/// ③ 원본(download.api) — ①의 쿠키로
struct MyboxSource: LinkSource {
    let shareKey: String
    private let session = LinkHTTP.session()
    private static let api = "https://api.mybox.naver.com"
    private static let headers = ["Referer": "https://mybox.naver.com/", "Origin": "https://mybox.naver.com"]

    init(shareKey: String) {
        // 주소에서 꺼낸 값은 한 번 풀려 있다 — 요청할 때 다시 싼다
        self.shareKey = shareKey.removingPercentEncoding ?? shareKey
    }

    private var key: String { shareKey.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? shareKey }

    /// 링크 정보가 준 쿠키를 직접 들고 다닌다. 세션 쿠키 통에만 맡기면 기기에서 빠지는 일이 있었다.
    private let jar = CookieJar()

    private var headers: [String: String] {
        var h = Self.headers
        if let c = jar.header { h["Cookie"] = c }
        return h
    }

    private func get(_ path: String, _ query: String, retry: Bool = true) async throws -> [String: Any] {
        guard let url = URL(string: "\(Self.api)\(path)?\(query)") else { throw LinkError.network }
        let (data, resp) = try await LinkHTTP.data(session, url, headers: headers)
        jar.take(resp)
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw LinkError.network }
        let code = (obj["code"] as? String) ?? (obj["code"] as? NSNumber)?.stringValue
        if code == "0", let result = obj["result"] as? [String: Any] { return result }
        // 4209 = 폴더 쿠키 없음/만료 — 링크 정보를 다시 받아 쿠키를 새로 받고 한 번 더
        if code == "4209", retry, path != "/service/v2/link/property" {
            _ = try await get("/service/v2/link/property", "shareKey=\(key)", retry: false)
            return try await get(path, query, retry: false)
        }
        throw LinkError.notFound
    }

    func list() async throws -> RemoteListing {
        let p = try await get("/service/v2/link/property", "shareKey=\(key)")
        if p["hasPassword"] as? Bool == true { throw LinkError.password }
        if p["blockDownload"] as? Bool == true { throw LinkError.blocked }
        if (p["accessibleCount"] as? Int) == 0 { throw LinkError.expired }
        if let expire = p["expireDate"] as? Double, expire > 0, Date(timeIntervalSince1970: expire / 1000) < Date() { throw LinkError.expired }
        guard let root = p["resourceKey"] as? String else { throw LinkError.notFound }
        let title = p["resourceName"] as? String ?? "마이박스 폴더"
        let ownerName = p["ownerName"] as? String
        let ownerIdx = (p["ownerIdx"] as? Int).map(String.init) ?? (p["ownerId"] as? String)

        // 공유 페이지처럼 열람 횟수를 한 번 쓴다 — 사진사가 정한 제한을 지키려고. 실패해도 계속 읽는다.
        if let url = URL(string: "\(Self.api)/service/v2/share/link/decrease/\(root)/accessCount") {
            _ = try? await LinkHTTP.data(session, url, method: "PATCH", headers: headers)
        }

        if p["resourceType"] as? String == "file" {
            let item = RemoteItem(id: root, name: title, size: nil, takenAt: nil, isVideo: LinkHTTP.isVideo(name: title),
                                  thumbURL: URL(string: "https://mybox.naver.com")!, folder: nil)
            return RemoteListing(provider: "mybox", title: title, folderKey: "mybox:\(root)",
                                 ownerKey: ownerIdx.map { "mybox:owner:\($0)" }, ownerName: ownerName, items: [item])
        }

        var items: [RemoteItem] = []
        var queue: [(key: String, name: String?)] = [(root, nil)]
        var seen: Set<String> = [root]
        while !queue.isEmpty {
            let (folder, name) = queue.removeFirst()
            var start = 0
            while true {
                let r = try await get("/service/link/folder/list",
                                      "shareKey=\(key)&resourceKey=\(folder)&startNum=\(start)&pagingRow=200&sort=create&order=desc")
                let list = r["list"] as? [[String: Any]] ?? []
                for e in list {
                    guard let rk = e["resourceKey"] as? String else { continue }
                    let path = (e["subPath"] as? String ?? "").split(separator: "/").last.map(String.init) ?? rk
                    if e["resourceType"] as? String == "folder" {
                        if seen.insert(rk).inserted { queue.append((rk, [name, path].compactMap { $0 }.joined(separator: "/"))) }
                        continue
                    }
                    let type = e["fileType"] as? String ?? ""
                    guard type == "image" || type == "video" || LinkHTTP.isMedia(name: path) else { continue }
                    if e["isProtected"] as? Bool == true || e["isPasswordLocked"] as? Bool == true { continue }
                    // 썸네일은 파일 번호 + 파일별 토큰으로 받는다
                    let no = (e["resourceNo"] as? NSNumber)?.stringValue ?? ""
                    let token = (e["authToken"] as? String ?? "").addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
                    let thumb = URL(string: "https://thumb2.photo.mybox.naver.com/\(no)?type=m740_390_2&shared_url=\(token)")!
                    let created = (e["createDate"] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) }
                    items.append(RemoteItem(id: rk, name: path, size: (e["resourceSize"] as? NSNumber)?.int64Value,
                                            takenAt: created, isVideo: type == "video" || LinkHTTP.isVideo(name: path),
                                            thumbURL: thumb, folder: name))
                }
                let total = r["totalCount"] as? Int ?? 0
                start += list.count
                if list.isEmpty || start >= total { break }
            }
        }
        return RemoteListing(provider: "mybox", title: title, folderKey: "mybox:\(root)",
                             ownerKey: ownerIdx.map { "mybox:owner:\($0)" }, ownerName: ownerName, items: items)
    }

    func thumbnail(_ item: RemoteItem) async throws -> Data {
        try await LinkHTTP.data(session, item.thumbURL, headers: headers).0
    }

    func download(_ item: RemoteItem, to dir: URL) async throws -> URL {
        guard let url = URL(string: "https://files.mybox.naver.com/file/download.api?resourceKey=\(item.id)&linkAction=true&svcType=WEB")
        else { throw LinkError.network }
        if jar.header == nil { _ = try await get("/service/v2/link/property", "shareKey=\(key)", retry: false) }
        for attempt in 0..<2 {
            let (file, resp) = try await LinkHTTP.file(session, url, name: item.name, to: dir, headers: headers)
            // 쿠키가 없거나 만료되면 JSON 오류가 200 으로 온다 — 쿠키를 새로 받고 한 번 더
            guard (resp.mimeType ?? "").contains("json") else { return file }
            try? FileManager.default.removeItem(at: file)
            if attempt == 0 { _ = try await get("/service/v2/link/property", "shareKey=\(key)", retry: false) }
        }
        throw LinkError.network
    }
}

/// 응답의 Set-Cookie 에서 마이박스 쿠키를 꺼내 담아 둔다
final class CookieJar: @unchecked Sendable {
    private let lock = NSLock()
    private var cookies: [String: String] = [:]

    var header: String? {
        lock.lock(); defer { lock.unlock() }
        return cookies.isEmpty ? nil : cookies.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
    }

    func take(_ resp: HTTPURLResponse) {
        guard let url = resp.url else { return }
        var fields: [String: String] = [:]
        for (k, v) in resp.allHeaderFields {
            if let k = k as? String, let v = v as? String { fields[k] = v }
        }
        let found = HTTPCookie.cookies(withResponseHeaderFields: fields, for: url)
        guard !found.isEmpty else { return }
        lock.lock(); defer { lock.unlock() }
        for c in found { cookies[c.name] = c.value }
    }
}
