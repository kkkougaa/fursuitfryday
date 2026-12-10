import Foundation

/// 아마존 사진 공유 링크. 공유 → (공유 모음) → 안쪽 모음 → 사진 목록, 200장씩.
/// 목록이 크기·촬영 시각·고유 지문(md5)까지 준다. 원본은 서명된 주소로 넘어가 받는다.
struct AmazonPhotosSource: LinkSource {
    /// 링크의 호스트를 그대로 쓴다 (amazon.co.jp, amazon.com …)
    let host: String
    let shareId: String
    private let session = LinkHTTP.session()

    init(host: String, shareId: String) {
        self.host = host
        self.shareId = shareId
    }

    private var common: String { "shareId=\(shareId)&resourceVersion=V2&ContentType=JSON" }

    private func get(_ path: String, _ query: String) async throws -> [String: Any] {
        guard let url = URL(string: "https://\(host)/drive/v1/\(path)?\(query)&\(common)") else { throw LinkError.network }
        return try await LinkHTTP.json(session, url)
    }

    func list() async throws -> RemoteListing {
        let share = try await get("shares/\(shareId)", "")
        guard let node = share["nodeInfo"] as? [String: Any], let rootId = node["id"] as? String else { throw LinkError.notFound }
        var title = node["name"] as? String ?? ""
        var ownerId: String?
        var collection = rootId
        // 공유 모음이면 안쪽에 실제 모음(앨범·폴더)이 하나 들어 있다
        if (node["kind"] as? String ?? "").hasPrefix("SHARED") {
            let inner = try await get("nodes/\(rootId)/children", "asset=ALL&limit=1&searchOnFamily=true&offset=0")
            if let first = (inner["data"] as? [[String: Any]])?.first, let id = first["id"] as? String {
                collection = id
                title = first["name"] as? String ?? title
                ownerId = first["ownerId"] as? String
            }
        }
        let filter = "kind:(FILE* OR FOLDER*) AND contentProperties.contentType:(image* OR video*) AND status:(AVAILABLE*)"
            .addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        var items: [RemoteItem] = []
        var offset = 0
        while true {
            let page = try await get("nodes/\(collection)/children",
                                     "asset=ALL&filters=\(filter)&limit=200&offset=\(offset)&searchOnFamily=true&lowResThumbnail=true")
            let data = page["data"] as? [[String: Any]] ?? []
            for e in data {
                guard let id = e["id"] as? String, (e["kind"] as? String) == "FILE" else { continue }
                ownerId = ownerId ?? e["ownerId"] as? String
                let name = e["name"] as? String ?? id
                let props = e["contentProperties"] as? [String: Any] ?? [:]
                let type = props["contentType"] as? String ?? ""
                let thumb = URL(string: "https://\(host)/drive/v1/nodes/\(id)/contentRedirection?shareId=\(shareId)&querySuffix=%3FviewBox%3D400")!
                items.append(RemoteItem(id: id, name: Self.clean(name), size: (props["size"] as? NSNumber)?.int64Value,
                                        takenAt: (props["contentDate"] as? String).flatMap(iso.date(from:)),
                                        isVideo: type.hasPrefix("video") || LinkHTTP.isVideo(name: name), thumbURL: thumb, folder: nil))
            }
            offset += data.count
            if data.isEmpty || offset >= (page["count"] as? Int ?? 0) { break }
        }
        return RemoteListing(provider: "amazon", title: title.isEmpty ? "아마존 사진" : title, folderKey: "amazon:\(collection)",
                             ownerKey: ownerId.map { "amazon:owner:\($0)" }, ownerName: nil, items: items)
    }

    /// 웹에서 올리면 "_DSC9864 (2026-12-08T12_31_35.727).jpg" 처럼 올린 시각이 붙는다 — 원래 이름으로 되돌린다.
    /// 사진사별 파일명 규칙이 이 이름을 본다.
    static func clean(_ name: String) -> String {
        guard let r = name.range(of: #" \(\d{4}-\d{2}-\d{2}T[\d_.]+\)(?=\.[A-Za-z0-9]+$)"#, options: .regularExpression) else { return name }
        return name.replacingCharacters(in: r, with: "")
    }

    func thumbnail(_ item: RemoteItem) async throws -> Data {
        try await LinkHTTP.data(session, item.thumbURL).0
    }

    func download(_ item: RemoteItem, to dir: URL) async throws -> URL {
        guard let url = URL(string: "https://\(host)/drive/v1/nodes/\(item.id)/contentRedirection?shareId=\(shareId)&download=true")
        else { throw LinkError.network }
        return try await LinkHTTP.file(session, url, name: item.name, to: dir).0
    }
}
