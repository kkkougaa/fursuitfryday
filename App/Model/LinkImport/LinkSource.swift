import Foundation

/// 공유 링크 안의 파일 하나
struct RemoteItem: Identifiable, Hashable, Sendable {
    /// 공급처 안의 파일 ID
    let id: String
    let name: String
    let size: Int64?
    let takenAt: Date?
    let isVideo: Bool
    let thumbURL: URL
    /// 하위 폴더 이름 (맨 위면 nil)
    let folder: String?
}

/// 링크 하나를 읽은 결과
struct RemoteListing: Sendable {
    /// "gdrive" | "mybox" | "amazon"
    let provider: String
    let title: String
    /// "공급처:폴더ID" — 같은 링크를 다시 열었는지 알아보는 데 쓴다
    let folderKey: String
    /// "공급처:owner:공유자ID" — 같은 사람이 준 링크인지 (모르면 nil)
    let ownerKey: String?
    let ownerName: String?
    let items: [RemoteItem]

    func importKey(_ item: RemoteItem) -> String { "\(provider):\(item.id)" }

    var providerName: String {
        switch provider {
        case "gdrive": return "구글 드라이브"
        case "mybox": return "네이버 마이박스"
        case "amazon": return "아마존 사진"
        default: return provider
        }
    }
}

/// 공급처 하나. 셋 다 공식 공개 방식이 아니라 공유 페이지가 쓰는 요청을 따라 한다 —
/// 깨졌다 싶으면 tools/probe-links.sh 로 같은 순서를 먼저 재현해 본다.
protocol LinkSource: Sendable {
    func list() async throws -> RemoteListing
    func thumbnail(_ item: RemoteItem) async throws -> Data
    /// 원본을 dir 안의 임시 파일로 받는다
    func download(_ item: RemoteItem, to dir: URL) async throws -> URL
}

enum LinkError: Error, Equatable {
    case unsupported, notFound, password, blocked, expired, empty, network

    var text: String {
        switch self {
        case .unsupported: return "구글 드라이브·네이버 마이박스·아마존 사진 공유 링크만 읽을 수 있어요"
        case .notFound: return "링크가 없어졌거나 공유가 꺼졌어요"
        case .password: return "비밀번호가 걸린 링크예요. 비밀번호 입력은 아직 안 돼요"
        case .blocked: return "사진사가 다운로드를 막아 둔 링크예요"
        case .expired: return "기간이 끝났거나 열람 횟수를 다 쓴 링크예요"
        case .empty: return "가져올 사진이 없어요"
        case .network: return "링크를 읽지 못했어요"
        }
    }
}

/// 공급처들이 같이 쓰는 요청 도우미
enum LinkHTTP {
    static let agent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    /// 쿠키를 공급처마다 따로 담는 세션
    static func session() -> URLSession {
        // ephemeral 은 처음부터 세션 전용 쿠키 통을 갖는다. HTTPCookieStorage() 를 새로 만들어 끼우면
        // iOS 에서는 쿠키를 담지 않아서 마이박스가 "Invalid Folder Cookie" 를 돌려줬다.
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieAcceptPolicy = .always
        c.timeoutIntervalForRequest = 30
        c.timeoutIntervalForResource = 60 * 30
        c.httpAdditionalHeaders = ["User-Agent": agent]
        return URLSession(configuration: c)
    }

    static func data(_ session: URLSession, _ url: URL, method: String = "GET", headers: [String: String] = [:]) async throws -> (Data, HTTPURLResponse) {
        var req = URLRequest(url: url)
        req.httpMethod = method
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        let (data, resp): (Data, URLResponse)
        do { (data, resp) = try await session.data(for: req) } catch { throw LinkError.network }
        guard let http = resp as? HTTPURLResponse else { throw LinkError.network }
        if http.statusCode == 404 || http.statusCode == 410 { throw LinkError.notFound }
        guard (200..<300).contains(http.statusCode) else { throw LinkError.network }
        return (data, http)
    }

    static func json(_ session: URLSession, _ url: URL, headers: [String: String] = [:]) async throws -> [String: Any] {
        let (data, _) = try await data(session, url, headers: headers)
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw LinkError.network }
        return obj
    }

    /// 원본을 파일로. 이름이 겹치지 않게 앞에 짧은 표식을 붙인다.
    static func file(_ session: URLSession, _ url: URL, name: String, to dir: URL, headers: [String: String] = [:]) async throws -> (URL, HTTPURLResponse) {
        var req = URLRequest(url: url)
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        let (temp, resp): (URL, URLResponse)
        do { (temp, resp) = try await session.download(for: req) } catch { throw LinkError.network }
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            try? FileManager.default.removeItem(at: temp)
            throw LinkError.network
        }
        let dest = dir.appendingPathComponent(String(UUID().uuidString.prefix(8)) + "-" + name.replacingOccurrences(of: "/", with: "_"))
        try? FileManager.default.removeItem(at: dest)
        do { try FileManager.default.moveItem(at: temp, to: dest) } catch { throw LinkError.network }
        return (dest, http)
    }

    static let videoExtensions: Set<String> = ["mp4", "mov", "m4v", "avi", "mkv", "3gp"]
    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "webp", "tif", "tiff", "dng", "gif", "bmp", "arw", "cr2", "cr3", "nef", "raf", "orf", "rw2"]

    static func isVideo(name: String) -> Bool { videoExtensions.contains((name as NSString).pathExtension.lowercased()) }
    static func isMedia(name: String) -> Bool {
        let ext = (name as NSString).pathExtension.lowercased()
        return videoExtensions.contains(ext) || imageExtensions.contains(ext)
    }
}

enum LinkSources {
    /// 글 안에서 첫 주소를 뽑는다 — 카톡에서 "사진 여기 있어요 https://…" 통째로 붙여넣어도 되게
    static func firstURL(in raw: String) -> URL? {
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        let range = NSRange(raw.startIndex..., in: raw)
        return detector?.firstMatch(in: raw, options: [], range: range)?.url
            ?? URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func make(for raw: String) async throws -> any LinkSource {
        guard var url = firstURL(in: raw), let first = url.host?.lowercased() else { throw LinkError.unsupported }
        // 짧은 주소는 넘어간 곳을 보고 가른다
        if first == "naver.me" || first.hasSuffix(".naver.me") {
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.setValue(LinkHTTP.agent, forHTTPHeaderField: "User-Agent")
            guard let (_, resp) = try? await URLSession.shared.data(for: req), let final = resp.url else { throw LinkError.network }
            url = final
        }
        let host = url.host?.lowercased() ?? ""
        if host == "drive.google.com" || host == "docs.google.com" {
            guard let id = GoogleDriveSource.folderId(from: url) else { throw LinkError.unsupported }
            return GoogleDriveSource(folderId: id, single: GoogleDriveSource.isFile(url))
        }
        if host.hasSuffix("mybox.naver.com") {
            guard let key = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "shareKey" })?.value
            else { throw LinkError.unsupported }
            return MyboxSource(shareKey: key)
        }
        if host.contains("amazon."), url.path.contains("/share/") {
            let parts = url.path.split(separator: "/")
            guard let i = parts.firstIndex(of: "share"), i + 1 < parts.count else { throw LinkError.unsupported }
            return AmazonPhotosSource(host: host, shareId: String(parts[i + 1]))
        }
        throw LinkError.unsupported
    }
}
