import Foundation
import Photos
import SwiftUI
import UIKit
import Vision

/// 올린 사진 찾기 — 처음 한 번, 내 X 미디어 탭의 사진·영상을 앨범 사진과 대조해 사용 기록을 채운다.
///
/// fxtwitter 의 다음 페이지 요청은 자주 404·500 으로 실패하지만 기다렸다 다시 하면 된다 — 그래서 페이지마다 여러 번 시도한다.
/// 대조는 그림 전체의 특징값 거리로 한다. 기준 숫자는 실제 사진으로 재 본 값이 아니므로 자동 적용하지 않고 확인을 거친다.
@MainActor
final class PostedFinder: ObservableObject {
    struct Post: Sendable {
        let id: String
        let date: Date
        /// 작은 크기 그림 주소, 가로세로 (모르면 0)
        let images: [(url: URL, width: Int, height: Int)]
    }

    struct Match: Identifiable, Sendable {
        var id: String { "\(postId)|\(localId)" }
        let postId: String
        let postDate: Date
        let image: URL
        let localId: String
        let distance: Float
        let sure: Bool
    }

    enum Phase: Equatable {
        case idle
        case reading(posts: Int, until: Date?)
        case comparing(done: Int, total: Int)
        case review
        case applied(Int)
        case failed(String)
    }

    @Published var phase: Phase = .idle
    @Published private(set) var matches: [Match] = []
    @Published var picked: Set<String> = []
    /// 글을 끝까지 다 못 읽었으면 어디까지 봤는지
    @Published private(set) var stoppedAt: Date?
    @Published private(set) var postCount = 0

    private var work: Task<Void, Never>?

    nonisolated static let sureMax: Float = 0.35
    nonisolated static let maybeMax: Float = 0.6
    nonisolated static let margin: Float = 0.8
    nonisolated static let aspectSlack = 0.04

    func cancel() {
        work?.cancel()
        work = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func start(handle: String, library: PhotoLibrary, store: CatalogStore) {
        cancel()
        matches = []
        picked = []
        stoppedAt = nil
        phase = .reading(posts: 0, until: nil)
        UIApplication.shared.isIdleTimerDisabled = true
        work = Task { [weak self] in
            defer { UIApplication.shared.isIdleTimerDisabled = false }
            guard let self else { return }
            let posts: [Post]
            do {
                posts = try await self.collect(handle)
            } catch {
                if Task.isCancelled { return }
                self.phase = .failed((error as? FindError)?.text ?? FindError.network.text)
                return
            }
            if Task.isCancelled { return }
            self.postCount = posts.count
            guard !posts.isEmpty else {
                self.phase = .failed("사진·영상을 올린 글을 찾지 못했어요")
                return
            }
            // 이미 그 글 링크가 기록된 사진은 건너뛴다
            let assets = library.all
            var recorded: [String: Set<String>] = [:]
            for a in assets {
                let urls = store.record(library.key(for: a)).usages.compactMap(\.url)
                if !urls.isEmpty { recorded[a.localIdentifier] = Set(urls.compactMap { Self.statusId($0) }) }
            }
            self.phase = .comparing(done: 0, total: assets.count)
            let found = await self.compare(posts, assets: assets, recorded: recorded)
            if Task.isCancelled { return }
            self.matches = found
            self.picked = Set(found.filter(\.sure).map(\.id))
            self.phase = .review
        }
    }

    func apply(handle: String, library: PhotoLibrary, store: CatalogStore) {
        var n = 0
        for m in matches where picked.contains(m.id) {
            guard let asset = library.byId[m.localId] else { continue }
            let url = "x.com/\(handle)/status/\(m.postId)"
            store.update([library.key(for: asset)]) { r in
                guard !r.usages.contains(where: { $0.url == url }) else { return }
                r.usages.append(Usage(ch: "x", url: url, date: Day.string(m.postDate)))
                r.plannedAt = nil
            }
            n += 1
        }
        UserDefaults.standard.set(Date(), forKey: "fff.posted.scanned")
        phase = .applied(n)
    }

    static func statusId(_ url: String) -> String? {
        guard let r = url.range(of: "/status/") else { return nil }
        return String(url[r.upperBound...].prefix { $0.isNumber })
    }

    // MARK: 글 모으기

    enum FindError: Error {
        case notFound, network

        var text: String {
            switch self {
            case .notFound: return "그 아이디를 찾지 못했어요 (비공개 계정은 읽을 수 없어요)"
            case .network: return "지금 X 글을 읽을 수 없어요. 잠시 뒤 다시 해 주세요"
            }
        }
    }

    private func collect(_ handle: String) async throws -> [Post] {
        var posts: [Post] = []
        var cursor: String?
        var pages = 0
        while !Task.isCancelled {
            var c = URLComponents(string: "https://api.fxtwitter.com/2/profile/\(handle)/media")!
            if let cursor { c.queryItems = [URLQueryItem(name: "cursor", value: cursor)] }
            guard let url = c.url else { break }
            guard let page = await Self.page(url) else {
                // 첫 페이지부터 안 되면 실패, 중간이면 거기까지로 대조한다
                if pages == 0 { throw FindError.network }
                stoppedAt = posts.last?.date
                break
            }
            if page.code == 404 && pages == 0 { throw FindError.notFound }
            pages += 1
            for r in page.results {
                guard r["reposted_by"] == nil || r["reposted_by"] is NSNull, let id = r["id"] as? String else { continue }
                let date = (r["created_timestamp"] as? Double).map { Date(timeIntervalSince1970: $0) } ?? Date()
                let all = (r["media"] as? [String: Any])?["all"] as? [[String: Any]] ?? []
                let images: [(url: URL, width: Int, height: Int)] = all.compactMap { m in
                    let raw = (m["type"] as? String) == "photo" ? m["url"] as? String : m["thumbnail_url"] as? String
                    guard let raw, var u = URLComponents(string: raw) else { return nil }
                    u.queryItems = [URLQueryItem(name: "name", value: "small")]
                    guard let small = u.url else { return nil }
                    return (small, m["width"] as? Int ?? 0, m["height"] as? Int ?? 0)
                }
                if !images.isEmpty { posts.append(Post(id: id, date: date, images: images)) }
            }
            phase = .reading(posts: posts.count, until: posts.last?.date)
            guard !page.results.isEmpty, let next = page.cursor, next != cursor else { break }
            cursor = next
            try? await Task.sleep(for: .milliseconds(800))
        }
        return posts
    }

    /// 한 페이지. 실패하면 점점 길게 기다리며 8번까지. 404 는 첫 페이지에서만 "없는 아이디"로 본다(중간 404 는 흔들림).
    private static func page(_ url: URL) async -> (code: Int, results: [[String: Any]], cursor: String?)? {
        var req = URLRequest(url: url)
        req.setValue("FursuitFryday-iOS", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 20
        var lastCode = 0
        for attempt in 0..<8 {
            if Task.isCancelled { return nil }
            if let (data, resp) = try? await URLSession.shared.data(for: req), let http = resp as? HTTPURLResponse {
                lastCode = http.statusCode
                if http.statusCode == 200, let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                    let results = obj["results"] as? [[String: Any]] ?? []
                    let cursor = (obj["cursor"] as? [String: Any])?["bottom"] as? String
                    return (200, results, cursor)
                }
            }
            try? await Task.sleep(for: .seconds(2 + attempt * 2))
        }
        // 계속 404 면 아이디가 없는 것일 수 있다 — 첫 페이지에서만 그렇게 본다
        return lastCode == 404 && !url.absoluteString.contains("cursor=") ? (404, [], nil) : nil
    }

    // MARK: 대조

    private func compare(_ posts: [Post], assets: [PHAsset], recorded: [String: Set<String>]) async -> [Match] {
        // 1. 트윗 그림 특징값
        var postVectors: [(post: Post, image: URL, aspect: Double, vector: [Float])] = []
        for post in posts {
            for img in post.images {
                if Task.isCancelled { return [] }
                guard let (data, _) = try? await URLSession.shared.data(from: img.url), let cg = UIImage(data: data)?.cgImage else { continue }
                let vector = await Task.detached(priority: .userInitiated) { Self.featurePrint(cg) }.value
                guard let vector else { continue }
                let aspect = img.width > 0 && img.height > 0 ? Double(img.width) / Double(img.height) : Double(cg.width) / Double(cg.height)
                postVectors.append((post, img.url, aspect, vector))
            }
        }
        // 2. 앨범 사진 특징값 (기기에 남겨 다시 쓴다)
        let cache = PrintCache.shared
        var albumVectors: [(asset: PHAsset, vector: [Float])] = []
        for (i, a) in assets.enumerated() {
            if Task.isCancelled { return [] }
            let id = a.localIdentifier
            let v: [Float]?
            if let cached = await cache.get(id) { v = cached } else {
                v = await Task.detached(priority: .userInitiated) { Self.image(id).flatMap(Self.featurePrint) }.value
                if let v { await cache.set(id, v) }
            }
            if let v { albumVectors.append((a, v)) }
            if i % 20 == 0 { phase = .comparing(done: i, total: assets.count) }
        }
        await cache.flush()
        // 3. 글마다 가장 닮은 앨범 사진 — 계산이 많아서 뒤에서 돌린다
        let album = albumVectors.map { (id: $0.asset.localIdentifier, shot: $0.asset.creationDate,
                                        w: $0.asset.pixelWidth, h: $0.asset.pixelHeight, vector: $0.vector) }
        let targets = postVectors.map { (postId: $0.post.id, date: $0.post.date, image: $0.image, aspect: $0.aspect, vector: $0.vector) }
        let skip = recorded
        let found = await Task.detached(priority: .userInitiated) { () -> [Match] in
            var out: [Match] = []
            let slack: TimeInterval = 86400
            for p in targets {
                if Task.isCancelled { return [] }
                var best: (i: Int, d: Float)?
                var second: Float = .greatestFiniteMagnitude
                for (i, a) in album.enumerated() {
                    if let shot = a.shot, shot > p.date.addingTimeInterval(slack) { continue }
                    if skip[a.id]?.contains(p.postId) == true { continue }
                    let d = Self.distance(p.vector, a.vector)
                    if d < (best?.d ?? .greatestFiniteMagnitude) {
                        if let b = best { second = b.d }
                        best = (i, d)
                    } else if d < second {
                        second = d
                    }
                }
                guard let best, best.d <= Self.maybeMax else { continue }
                let a = album[best.i]
                let mine = a.h > 0 ? Double(a.w) / Double(a.h) : 0
                let aspectOK = mine > 0 && (abs(mine - p.aspect) / p.aspect <= Self.aspectSlack
                                            || abs(1 / mine - p.aspect) / p.aspect <= Self.aspectSlack)
                let sure = best.d <= Self.sureMax && best.d <= second * Self.margin && aspectOK
                out.append(Match(postId: p.postId, postDate: p.date, image: p.image, localId: a.id, distance: best.d, sure: sure))
            }
            return out
        }.value
        // 같은 글·같은 사진이 겹치면 하나만
        var seen: Set<String> = []
        return found.filter { seen.insert($0.id).inserted }.sorted { $0.postDate > $1.postDate }
    }

    nonisolated static func featurePrint(_ image: CGImage) -> [Float]? {
        let request = VNGenerateImageFeaturePrintRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        guard (try? handler.perform([request])) != nil, let obs = request.results?.first, obs.elementType == .float else { return nil }
        var v = obs.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        let norm = sqrt(v.reduce(0) { $0 + $1 * $1 })
        if norm > 0 { for i in v.indices { v[i] /= norm } }
        return v
    }

    nonisolated static func distance(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count else { return .greatestFiniteMagnitude }
        var sum: Float = 0
        for i in a.indices { let d = a[i] - b[i]; sum += d * d }
        return sqrt(sum)
    }

    /// 대조용 작은 그림(긴 변 약 512px). 영상이면 대표 화면.
    nonisolated static func image(_ localId: String) -> CGImage? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [localId], options: nil).firstObject else { return nil }
        let o = PHImageRequestOptions()
        o.isSynchronous = true
        o.deliveryMode = .highQualityFormat
        o.resizeMode = .fast
        o.isNetworkAccessAllowed = true
        final class Box: @unchecked Sendable { var image: CGImage? }
        let box = Box()
        PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 512, height: 512), contentMode: .aspectFit, options: o) { img, _ in
            box.image = img?.cgImage
        }
        return box.image
    }
}

/// 앨범 사진의 그림 전체 특징값. 다시 찾을 때 계산을 건너뛴다.
actor PrintCache {
    static let shared = PrintCache()
    private var map: [String: Data] = [:]
    private var loaded = false
    private var dirty = false
    private let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("posted-prints.plist")

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let data = try? Data(contentsOf: url), let m = try? PropertyListDecoder().decode([String: Data].self, from: data) { map = m }
    }

    func get(_ id: String) -> [Float]? {
        load()
        return map[id].map { d in d.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) } }
    }

    func set(_ id: String, _ v: [Float]) {
        load()
        map[id] = v.withUnsafeBufferPointer { Data(buffer: $0) }
        dirty = true
    }

    func flush() {
        guard dirty else { return }
        dirty = false
        let e = PropertyListEncoder()
        e.outputFormat = .binary
        if let data = try? e.encode(map) { try? data.write(to: url, options: .atomic) }
    }
}
