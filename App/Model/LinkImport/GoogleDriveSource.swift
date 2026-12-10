import Foundation

/// 구글 드라이브 "링크가 있는 모든 사용자" 공유 폴더(또는 파일 하나).
/// 목록은 폴더 미리보기 페이지(embeddedfolderview)의 HTML 에서 읽는다 — 열쇠(API 키)가 필요 없다.
/// 목록에 크기·촬영 시각은 없다.
struct GoogleDriveSource: LinkSource {
    let folderId: String
    /// 폴더가 아니라 파일 하나를 공유한 링크
    var single = false
    private let session = LinkHTTP.session()

    init(folderId: String, single: Bool = false) {
        self.folderId = folderId
        self.single = single
    }

    static func isFile(_ url: URL) -> Bool { url.path.contains("/file/d/") }

    /// /drive/folders/{id}, /drive/mobile/folders/{id}, /drive/u/0/folders/{id}, /file/d/{id}, open?id={id}
    static func folderId(from url: URL) -> String? {
        let parts = url.path.split(separator: "/").map(String.init)
        for marker in ["folders", "d"] {
            if let i = parts.firstIndex(of: marker), i + 1 < parts.count { return parts[i + 1] }
        }
        return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "id" }?.value
    }

    func list() async throws -> RemoteListing {
        if single {
            let item = RemoteItem(id: folderId, name: "\(folderId).jpg", size: nil, takenAt: nil, isVideo: false,
                                  thumbURL: thumb(folderId), folder: nil)
            return RemoteListing(provider: "gdrive", title: "공유된 사진", folderKey: "gdrive:\(folderId)",
                                 ownerKey: nil, ownerName: nil, items: [item])
        }
        var items: [RemoteItem] = []
        var seen: Set<String> = [folderId]
        var title = ""
        // 하위 폴더는 끝까지 따라 들어간다 (같은 폴더를 두 번 읽지 않게)
        var queue: [(id: String, name: String?)] = [(folderId, nil)]
        while !queue.isEmpty {
            let (id, name) = queue.removeFirst()
            let page = try await read(id)
            if id == folderId { title = page.title }
            for e in page.entries {
                if e.isFolder {
                    if seen.insert(e.id).inserted { queue.append((e.id, [name, e.name].compactMap { $0 }.joined(separator: "/"))) }
                } else if LinkHTTP.isMedia(name: e.name) {
                    items.append(RemoteItem(id: e.id, name: e.name, size: nil, takenAt: nil, isVideo: LinkHTTP.isVideo(name: e.name),
                                            thumbURL: thumb(e.id), folder: name))
                }
            }
        }
        return RemoteListing(provider: "gdrive", title: title.isEmpty ? "구글 드라이브 폴더" : title,
                             folderKey: "gdrive:\(folderId)", ownerKey: nil, ownerName: nil, items: items)
    }

    private func thumb(_ id: String) -> URL { URL(string: "https://drive.google.com/thumbnail?id=\(id)&sz=w400")! }

    private struct Entry { let id: String; let name: String; let isFolder: Bool }

    private func read(_ id: String) async throws -> (title: String, entries: [Entry]) {
        guard let url = URL(string: "https://drive.google.com/embeddedfolderview?id=\(id)") else { throw LinkError.network }
        let (data, _) = try await LinkHTTP.data(session, url)
        guard let html = String(data: data, encoding: .utf8) else { throw LinkError.network }
        var entries: [Entry] = []
        // <div class="flip-entry" id="entry-{ID}"> … <a href="…/file/d/{ID}/…" 또는 "…/drive/folders/{ID}"> … <div class="flip-entry-title">{이름}</div>
        for chunk in html.components(separatedBy: "class=\"flip-entry\" id=\"entry-").dropFirst() {
            guard let end = chunk.firstIndex(of: "\"") else { continue }
            let entryId = String(chunk[..<end])
            let name = Self.between(chunk, "class=\"flip-entry-title\">", "</div>").map(Self.unescape) ?? entryId
            let isFolder = (Self.between(chunk, "href=\"", "\"") ?? "").contains("/folders/")
            entries.append(Entry(id: entryId, name: name, isFolder: isFolder))
        }
        let title = Self.between(html, "<title>", "</title>").map(Self.unescape)?
            .replacingOccurrences(of: " - Google Drive", with: "") ?? ""
        return (title, entries)
    }

    static func between(_ s: String, _ a: String, _ b: String) -> String? {
        guard let r1 = s.range(of: a), let r2 = s.range(of: b, range: r1.upperBound..<s.endIndex) else { return nil }
        return String(s[r1.upperBound..<r2.lowerBound])
    }

    static func unescape(_ s: String) -> String {
        var out = s
        for (k, v) in [("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&#x27;", "'")] {
            out = out.replacingOccurrences(of: k, with: v)
        }
        return out
    }

    func thumbnail(_ item: RemoteItem) async throws -> Data {
        try await LinkHTTP.data(session, item.thumbURL).0
    }

    func download(_ item: RemoteItem, to dir: URL) async throws -> URL {
        guard let url = URL(string: "https://drive.usercontent.google.com/download?id=\(item.id)&export=download") else { throw LinkError.network }
        let (file, resp) = try await LinkHTTP.file(session, url, name: item.name, to: dir)
        // 큰 파일은 원본 대신 "바이러스 검사를 못 했어요" 확인 페이지가 온다 — 그 폼 값으로 한 번 더
        guard (resp.mimeType ?? "").contains("html") else { return file }
        let html = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        try? FileManager.default.removeItem(at: file)
        var c = URLComponents(string: "https://drive.usercontent.google.com/download")!
        var q = [URLQueryItem(name: "id", value: item.id), URLQueryItem(name: "export", value: "download")]
        for field in ["confirm", "uuid", "at"] {
            if let v = Self.between(html, "name=\"\(field)\" value=\"", "\"") { q.append(URLQueryItem(name: field, value: v)) }
        }
        c.queryItems = q
        guard let again = c.url else { throw LinkError.network }
        let (real, resp2) = try await LinkHTTP.file(session, again, name: item.name, to: dir)
        if (resp2.mimeType ?? "").contains("html") {
            try? FileManager.default.removeItem(at: real)
            throw LinkError.network
        }
        return real
    }
}
