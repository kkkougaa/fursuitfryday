import Foundation
import SwiftUI
import UIKit

/// 링크에서 가져오기 — 읽기 → 고르기 → 저장. 화면(LinkImportView) 하나가 하나씩 들고 있는다.
///
/// - 다 받지 않는다. 기본은 아무것도 안 고른 상태이고, "전부 받기"로 한 번에 고를 수 있다.
/// - 미리보기를 받는 대로 퍼슈트 분석을 해서, 내 퍼슈트로 보이는 사진을 위 구역으로 올린다.
/// - 저장하면서 바로 사진사·행사를 기록한다. 앱에 와서 다시 체크하지 않아도 되게.
@MainActor
final class LinkImporter: ObservableObject {
    enum Phase: Equatable {
        case idle
        case reading
        case choosing
        case saving(done: Int, total: Int)
        case finished(saved: Int, failed: Int)
        case failed(String)
    }

    @Published var phase: Phase = .idle
    @Published private(set) var listing: RemoteListing?
    @Published var picked: Set<String> = []
    /// 폴더 이름에 내 닉네임·퍼슈트 이름·X 아이디가 적힌 항목 ID, 목록 순
    /// (한 링크에 여러 사람 폴더가 섞여 올 때 — "코우가 님" 폴더 같은 것)
    @Published private(set) var named: [String] = []
    /// 내 퍼슈트로 보이는 항목 ID, 닮은 순
    @Published private(set) var mine: [String] = []
    /// 나머지의 정렬 순서 (본보기가 모자라면 닮은 순, 아니면 목록 순서)
    @Published private(set) var rest: [String] = []
    @Published private(set) var analyzed = 0
    /// 본보기가 모자라 "내 퍼슈트"를 가를 수 없다
    @Published private(set) var noExemplars = false
    @Published private(set) var thumbs: [String: UIImage] = [:]
    @Published var shooterId: String?
    @Published var eventId: String?
    /// 이미 받은 항목 ID
    @Published private(set) var already: Set<String> = []
    /// 마지막 저장에서 실패한 항목 — "다시 시도"에 쓴다
    @Published private(set) var failedIds: Set<String> = []

    private var source: (any LinkSource)?
    private var work: Task<Void, Never>?
    private var distances: [String: Float] = [:]

    var items: [RemoteItem] { listing?.items ?? [] }
    func item(_ id: String) -> RemoteItem? { items.first { $0.id == id } }

    /// 전부 받기 — 이미 받은 것은 빼고 전부 고른다
    var allPicked: Bool {
        get { let want = Set(items.map(\.id)).subtracting(already); return !want.isEmpty && want.isSubset(of: picked) }
        set { picked = newValue ? Set(items.map(\.id)).subtracting(already) : [] }
    }

    /// 고른 것의 예상 크기. 크기를 모르는 공급처(구글)면 nil.
    var pickedBytes: Int64? {
        let sizes = items.filter { picked.contains($0.id) }.map(\.size)
        guard !sizes.isEmpty, !sizes.contains(where: { $0 == nil }) else { return nil }
        return sizes.compactMap { $0 }.reduce(0, +)
    }

    func toggle(_ id: String) {
        if picked.contains(id) { picked.remove(id) } else { picked.insert(id) }
    }

    func pickMine() { picked.formUnion(mine.filter { !already.contains($0) }) }
    func pickNamed() { picked.formUnion(named.filter { !already.contains($0) }) }

    /// 폴더 이름에서 찾을 내 이름들. 공백·대소문자는 무시한다.
    static func myNames(_ catalog: Catalog) -> [String] {
        var raw = [catalog.me.nick, catalog.me.x ?? ""]
        for suit in catalog.suits { raw += [suit.name, suit.x ?? ""] }
        let names = raw.map { Self.squash(normX($0) ?? $0) }.filter { $0.count >= 2 }
        return Array(Set(names))
    }

    static func squash(_ s: String) -> String {
        s.lowercased().filter { !$0.isWhitespace && $0 != "@" }
    }

    func cancel() {
        work?.cancel()
        work = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }

    // MARK: 읽기

    func open(_ link: String, store: CatalogStore) {
        cancel()
        phase = .reading
        listing = nil
        picked = []
        mine = []
        named = []
        rest = []
        analyzed = 0
        thumbs = [:]
        distances = [:]
        failedIds = []
        work = Task { [weak self] in
            do {
                let source = try await LinkSources.make(for: link)
                let listing = try await source.list()
                guard let self, !Task.isCancelled else { return }
                guard !listing.items.isEmpty else { throw LinkError.empty }
                self.source = source
                self.listing = listing
                let done = store.catalog.imported ?? [:]
                self.already = Set(listing.items.filter { done[listing.importKey($0)] != nil }.map(\.id))
                let names = Self.myNames(store.catalog)
                self.named = names.isEmpty ? [] : listing.items.filter { item in
                    // 폴더 경로와 파일 이름 둘 다 본다 ("코우가 님/DSC_01.jpg", "kouga_001.jpg")
                    let f = Self.squash((item.folder ?? "") + "/" + item.name)
                    return names.contains { f.contains($0) }
                }.map(\.id)
                let named = Set(self.named)
                self.rest = listing.items.map(\.id).filter { !named.contains($0) }
                self.prefill(listing, store: store)
                self.phase = .choosing
                await self.analyze(listing, source: source, store: store)
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.phase = .failed((error as? LinkError ?? .network).text)
            }
        }
    }

    /// 사진사·행사를 미리 채운다. 설계 문서 "자동으로 채우기" 순서.
    private func prefill(_ listing: RemoteListing, store: CatalogStore) {
        let links = store.catalog.linkShooters ?? [:]
        let known = { (id: String?) in id.flatMap { store.shooter($0) == nil ? nil : $0 } }
        shooterId = known(links[listing.folderKey]) ?? known(listing.ownerKey.flatMap { links[$0] })
        if shooterId == nil {
            // 사진사별 파일 이름 규칙에 절반 넘게 맞으면 그 사진사
            let named = store.catalog.shooters.filter { !($0.filePattern ?? "").isEmpty }
            var votes: [String: Int] = [:]
            for item in listing.items {
                if let s = named.first(where: { $0.matches(fileName: item.name) }) { votes[s.id, default: 0] += 1 }
            }
            if let best = votes.max(by: { $0.value < $1.value }), best.value * 2 > listing.items.count { shooterId = best.key }
        }
        // 행사: 촬영 시각이 가장 많이 몰린 날이 기간에 들어가는 행사. 날짜가 없으면 폴더 이름에 행사 이름이 들어 있는지.
        let days = listing.items.compactMap(\.takenAt).map(Day.string)
        let dated = store.catalog.events.filter { $0.date != nil }
        if let top = Dictionary(grouping: days, by: { $0 }).max(by: { $0.value.count < $1.value.count })?.key {
            eventId = dated.first { ($0.date ?? "") <= top && top <= ($0.lastDay ?? "") }?.id
        }
        if eventId == nil {
            let title = listing.title.lowercased()
            eventId = store.catalog.events.first { !$0.name.isEmpty && title.contains($0.name.lowercased()) }?.id
        }
    }

    /// 미리보기를 받으며 퍼슈트 분석. 동시에 4장씩.
    private func analyze(_ listing: RemoteListing, source: any LinkSource, store: CatalogStore) async {
        let suits = Set(store.activeSuits.map(\.personId))
        let ready = await SuitMatcher.shared.ready(for: suits)
        noExemplars = !ready
        let ids = listing.items
        typealias Look = (id: String, image: UIImage?, sure: Bool, distance: Float?)
        let look: @Sendable (RemoteItem) async -> Look = { item in
            guard let data = try? await source.thumbnail(item), let image = UIImage(data: data) else { return (item.id, nil, false, nil) }
            guard !suits.isEmpty, let cg = image.cgImage, let score = await SuitMatcher.shared.mine(cg, suits: suits) else {
                return (item.id, image, false, nil)
            }
            return (item.id, image, score.sure, score.distance)
        }
        await withTaskGroup(of: Look.self) { group in
            var queue = ids.makeIterator()
            for _ in 0..<4 { if let item = queue.next() { group.addTask { await look(item) } } }
            for await (id, image, sure, distance) in group {
                if Task.isCancelled { group.cancelAll(); return }
                if let image { thumbs[id] = image }
                analyzed += 1
                if let distance {
                    distances[id] = distance
                    if sure && ready && !named.contains(id) {
                        mine.append(id)
                        mine.sort { (distances[$0] ?? .infinity) < (distances[$1] ?? .infinity) }
                        rest.removeAll { $0 == id }
                    }
                }
                if let item = queue.next() { group.addTask { await look(item) } }
            }
        }
        // 본보기가 모자라면 위 구역 대신 나머지를 닮은 순으로 세운다 (기존 "순서만 바꾸기"와 같은 원칙)
        if !ready, !distances.isEmpty {
            let order = Dictionary(ids.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
            rest.sort { a, b in
                switch (distances[a], distances[b]) {
                case let (x?, y?): return x < y
                case (_?, nil): return true
                case (nil, _?): return false
                default: return (order[a] ?? 0) < (order[b] ?? 0)
                }
            }
        }
    }

    // MARK: 저장

    func save(library: PhotoLibrary, store: CatalogStore) {
        guard let listing, let source, !picked.isEmpty else { return }
        do {
            _ = try library.requireAlbum()
        } catch {
            // 고른 것은 그대로 두고 알리기만 한다
            toast((error as? PhotoLibrary.AlbumError)?.text ?? "앨범을 열지 못했어요")
            return
        }
        let chosen = listing.items.filter { picked.contains($0.id) }
        // 남은 공간이 예상 크기보다 적으면 시작하지 않는다
        if let need = pickedBytes,
           let free = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
               .volumeAvailableCapacityForImportantUsage, free < need + 200_000_000 {
            toast("저장 공간이 모자라요. \(Self.size(need)) 이 필요한데 \(Self.size(free)) 남았어요.")
            return
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("link-import", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let shooter = shooterId, event = eventId
        failedIds = []
        phase = .saving(done: 0, total: chosen.count)
        UIApplication.shared.isIdleTimerDisabled = true

        work = Task { [weak self] in
            var done = 0
            var failed: Set<String> = []
            let fetch: @Sendable (RemoteItem) async -> (RemoteItem, String?) = { item in
                guard let file = try? await source.download(item, to: dir) else { return (item, nil) }
                let saved = await library.save(file: file, name: item.name, isVideo: item.isVideo)
                try? FileManager.default.removeItem(at: file)
                return (item, saved)
            }
            await withTaskGroup(of: (RemoteItem, String?).self) { group in
                var queue = chosen.makeIterator()
                // 동시에 2장씩 받는다
                for _ in 0..<2 { if let item = queue.next() { group.addTask { await fetch(item) } } }
                for await (item, localId) in group {
                    guard let self else { return }
                    // 그만 받기: 새로 받지는 않되, 이미 앨범에 들어간 사진의 기록은 끝까지 남긴다
                    if Task.isCancelled { group.cancelAll() }
                    if let localId {
                        // 그새 클라우드 키를 받았을 수 있다
                        let key = library.key(localId: localId)
                        store.update([key]) { r in
                            if let event { r.event = event }
                            if let shooter { r.shooter = shooter }
                        }
                        store.remember(imported: [listing.importKey(item): key], links: [], shooter: nil)
                        self.already.insert(item.id)
                        self.picked.remove(item.id)
                        done += 1
                    } else if !Task.isCancelled {
                        failed.insert(item.id)
                    }
                    self.phase = .saving(done: done + failed.count, total: chosen.count)
                    if !Task.isCancelled, let item = queue.next() { group.addTask { await fetch(item) } }
                }
            }
            guard let self else { return }
            // 이 링크 · 이 공유자 → 사진사를 기억해 두면 다음에 미리 채운다
            if done > 0 {
                store.remember(imported: [:], links: [listing.folderKey] + (listing.ownerKey.map { [$0] } ?? []), shooter: shooter)
            }
            UIApplication.shared.isIdleTimerDisabled = false
            self.failedIds = failed
            self.phase = .finished(saved: done, failed: failed.count)
        }
    }

    static func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
