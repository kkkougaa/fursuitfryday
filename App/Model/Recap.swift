import Foundation
import Photos
import SwiftUI

/// 연말 결산 — 달마다 행사 하나와 대표 사진 한 장, 그리고 "올해의 한 장".
/// 고르지 않은 달은 그 달에 사진이 제일 많은 행사(클로즈드 제외)로 자동으로 채운다.
struct Recap: Codable, Hashable {
    /// "1"…"12"
    var months: [String: RecapMonth] = [:]
    /// 올해의 한 장 (사진첩 로컬 ID). 없으면 처음 채워진 달의 사진.
    var hero: String?
    /// 카드에서 행사 이름 대신 로고
    var logo: Bool?
    var dark: Bool?
    /// 카드 아래 숫자 중 뺄 것: "events" · "photos" · "posted"
    var hiddenStats: [String]?
    /// 카드 모양 — RecapLayout 의 rawValue. 없으면 기본.
    var layout: String?
    /// 사진마다 맞춘 위치 · 크롭. 달 사진은 사진첩 로컬 ID, 올해의 한 장은 "hero:" + 로컬 ID.
    var crops: [String: RecapCrop]?
    /// 찍어 준 사람 이름을 사진 귀퉁이에 작게 (없으면 켬)
    var credits: Bool?
    /// "올해의 한 장" 글자 자리 — RecapLabelPos 의 rawValue. 없으면 왼쪽 아래.
    var heroLabel: String?
}

/// "올해의 한 장" 글자를 둘 자리
enum RecapLabelPos: String, CaseIterable {
    case bottomLeading, bottomTrailing, topLeading, topTrailing, hidden

    var title: String {
        switch self {
        case .bottomLeading: "왼쪽 아래"
        case .bottomTrailing: "오른쪽 아래"
        case .topLeading: "왼쪽 위"
        case .topTrailing: "오른쪽 위"
        case .hidden: "안 넣기"
        }
    }

    var alignment: Alignment {
        switch self {
        case .bottomLeading, .hidden: .bottomLeading
        case .bottomTrailing: .bottomTrailing
        case .topLeading: .topLeading
        case .topTrailing: .topTrailing
        }
    }
}

/// 칸 안에서 보여 줄 사진의 가운데 (사진 안 비율 0…1) 와 확대 배율 (1…3)
struct RecapCrop: Codable, Hashable {
    var x: Double = 0.5
    var y: Double = 0.5
    var zoom: Double = 1

    static func key(hero: Bool, _ localId: String) -> String { hero ? "hero:" + localId : localId }

    /// 칸(size)에 채웠을 때 그림 크기와 왼쪽 위 위치
    func place(_ image: CGSize, in size: CGSize) -> CGRect {
        let iw = max(image.width, 1), ih = max(image.height, 1)
        let s = max(size.width / iw, size.height / ih) * min(max(zoom, 1), 3)
        let w = iw * s, h = ih * s
        let ox = min(0, max(size.width - w, size.width / 2 - x * w))
        let oy = min(0, max(size.height - h, size.height / 2 - y * h))
        return CGRect(x: ox, y: oy, width: w, height: h)
    }

    /// 가장자리 너머로는 못 가게, 실제로 움직일 수 있는 범위로 가운데를 묶는다
    func clamped(_ image: CGSize, in size: CGSize) -> RecapCrop {
        var c = self
        c.zoom = min(max(zoom, 1), 3)
        let r = c.place(image, in: size)
        let hx = size.width / 2 / r.width, hy = size.height / 2 / r.height
        c.x = min(max(x, hx), 1 - hx)
        c.y = min(max(y, hy), 1 - hy)
        return c
    }
}

/// 결산 카드 모양 네 가지. 모두 12달을 한 줄에 4장씩 3줄로 놓는다.
enum RecapLayout: String, CaseIterable {
    case basic, center, photos, cover

    var title: String {
        switch self {
        case .basic: "기본"
        case .center: "가운데"
        case .photos: "사진 크게"
        case .cover: "꽉 차게"
        }
    }
}

struct RecapMonth: Codable, Hashable {
    /// 행사 ID
    var event: String?
    /// 행사 없이 직접 쓴 제목
    var title: String?
    /// 대표 사진 (사진첩 로컬 ID)
    var photo: String?
    /// 카드에서 이름을 가린다 (클로즈드 행사)
    var hideName: Bool?
    /// "이 달 비우기" — 자동으로도 채우지 않는다
    var skip: Bool?
}

/// 화면과 카드가 쓰는, 한 달의 최종 모습
struct RecapSlot: Identifiable {
    enum Kind { case event, manual, empty }
    let month: Int
    var kind: Kind = .empty
    var event: EventRecord?
    var title: String = ""
    var asset: PHAsset?
    var hidden = false
    /// 직접 고르지 않고 자동으로 채운 달
    var auto = false
    var photoCount = 0
    var id: Int { month }
}

@MainActor
enum RecapPlan {
    static var cal: Calendar { .western }

    static func ym(_ date: Date?) -> (Int, Int)? {
        guard let date else { return nil }
        let c = cal.dateComponents([.year, .month], from: date)
        guard let y = c.year, let m = c.month else { return nil }
        return (y, m)
    }

    /// 행사 날짜("2026-05-03")의 해·달
    static func ym(_ day: String?) -> (Int, Int)? {
        guard let p = day?.split(separator: "-").compactMap({ Int($0) }), p.count >= 2 else { return nil }
        return (p[0], p[1])
    }

    /// 그 달에 찍은 사진
    /// 그 해 사진 전부
    static func assets(_ library: PhotoLibrary, year: Int) -> [PHAsset] {
        library.all.filter { a in ym(a.creationDate)?.0 == year }
    }

    static func assets(_ library: PhotoLibrary, year: Int, month: Int) -> [PHAsset] {
        library.all.filter { a in ym(a.creationDate).map { $0 == (year, month) } ?? false }
    }

    /// 그 달에 열린 행사 (사진 많은 순)
    static func events(_ store: CatalogStore, _ library: PhotoLibrary, year: Int, month: Int) -> [(EventRecord, [PHAsset])] {
        store.catalog.events
            .filter { ym($0.date).map { $0 == (year, month) } ?? false }
            .map { ($0, library.assets(event: $0.id)) }
            .sorted { $0.1.count > $1.1.count }
    }

    /// 행사의 대표 사진 기본값: 올린 사진 중 첫 장, 없으면 첫 장
    static func cover(_ assets: [PHAsset], _ store: CatalogStore, _ library: PhotoLibrary) -> PHAsset? {
        assets.first { store.record(library.key(for: $0)).isUsed } ?? assets.first
    }

    static func asset(_ library: PhotoLibrary, _ localId: String?) -> PHAsset? {
        guard let localId else { return nil }
        return library.all.first { $0.localIdentifier == localId }
    }

    static func slots(_ store: CatalogStore, _ library: PhotoLibrary, year: Int) -> [RecapSlot] {
        let recap = store.catalog.recaps?[String(year)] ?? Recap()
        return (1...12).map { m in
            var slot = RecapSlot(month: m)
            let saved = recap.months[String(m)]
            if saved?.skip == true { return slot }
            if let saved, saved.event != nil || saved.title != nil {
                if let id = saved.event, let e = store.event(id) {
                    let photos = library.assets(event: id)
                    slot.kind = .event
                    slot.event = e
                    slot.title = e.name
                    slot.photoCount = photos.count
                    slot.asset = asset(library, saved.photo) ?? cover(photos, store, library)
                } else if let t = saved.title, !t.isEmpty {
                    slot.kind = .manual
                    slot.title = t
                    slot.asset = asset(library, saved.photo)
                }
                slot.hidden = saved.hideName ?? (slot.event?.isClosed ?? false)
                if slot.kind != .empty { return slot }
            }
            // 자동: 클로즈드가 아닌 행사 중 사진이 제일 많은 것
            if let hit = events(store, library, year: year, month: m).first(where: { !$0.0.isClosed && !$0.1.isEmpty }) {
                let (e, photos) = hit
                slot.kind = .event
                slot.event = e
                slot.title = e.name
                slot.photoCount = photos.count
                slot.asset = asset(library, saved?.photo) ?? cover(photos, store, library)
                slot.auto = true
            }
            return slot
        }
    }

    static func hero(_ store: CatalogStore, _ library: PhotoLibrary, year: Int, slots: [RecapSlot]) -> (PHAsset, RecapSlot?)? {
        let recap = store.catalog.recaps?[String(year)] ?? Recap()
        if let a = asset(library, recap.hero) {
            return (a, slots.first { $0.asset?.localIdentifier == a.localIdentifier })
        }
        guard let s = slots.first(where: { $0.asset != nil && !$0.hidden }), let a = s.asset else { return nil }
        return (a, s)
    }

    struct Stats {
        var events = 0
        var photos = 0
        var posted = 0
    }

    static func stats(_ store: CatalogStore, _ library: PhotoLibrary, year: Int) -> Stats {
        var s = Stats()
        let today = Day.today
        s.events = store.catalog.events.filter { e in
            guard ym(e.date)?.0 == year, let d = e.date else { return false }
            return d <= today && (e.going || !library.assets(event: e.id).isEmpty)
        }.count
        s.photos = library.all.filter { ym($0.creationDate)?.0 == year }.count
        let prefix = String(year) + "-"
        s.posted = store.catalog.photos.values.filter { r in r.usages.contains { $0.date.hasPrefix(prefix) } }.count
        return s
    }

    /// 사진이 있는 해들, 최근 순
    static func years(_ library: PhotoLibrary) -> [Int] {
        let ys = Set(library.all.compactMap { ym($0.creationDate)?.0 })
        let now = cal.component(.year, from: Date())
        return Array(ys.union([now])).sorted(by: >)
    }
}

extension CatalogStore {
    func updateRecap(_ year: Int, _ change: (inout Recap) -> Void) {
        edit { c in
            var all = c.recaps ?? [:]
            var r = all[String(year)] ?? Recap()
            change(&r)
            all[String(year)] = r
            c.recaps = all
        }
    }
}
