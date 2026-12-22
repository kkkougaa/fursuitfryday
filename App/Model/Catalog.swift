import Foundation
import SwiftUI

// 기록(DB)의 모양. 사진 파일은 읽기만 하고, 태그·사용 이력·일정은 전부 여기에만 있다.
// 내보내기로 나가는 catalog.json 이 이 구조 그대로다. 웹 버전 catalog 의 뼈대를 따랐다.
//
// ⚠ 디코더는 자동 생성이라 없는 키를 만나면 실패한다. 나중에 필드를 더할 때는 옵셔널로 넣는다.

func uid(_ prefix: String) -> String { prefix + String(UUID().uuidString.prefix(8)).lowercased() }

/// 게시 기록 한 건
struct Usage: Codable, Hashable, Identifiable {
    var id = uid("u")
    /// instagram | x | blog | linkedin | threads | etc | "" (링크 없이 기록)
    var ch = ""
    /// http(s):// 를 뗀 주소
    var url: String?
    var date = Day.today
}

struct PhotoRecord: Codable, Hashable {
    /// 어느 행사 사진인지. 사진마다 따로 정한다.
    var event: String?
    var shooter: String?
    var people: [String] = []
    var tags: [String] = []
    var usages: [Usage] = []
    /// 업로드 후보로 담은 시각. 대기열 순서가 된다.
    var plannedAt: Date?
    /// 올릴 때 쓸 멘트 초안. 사용하기에서 태그·크레딧 앞에 붙는다. 옛 기록 파일에 없는 키라 옵셔널.
    var caption: String?
    var updatedAt = Date.nowSec

    var isUsed: Bool { !usages.isEmpty }
    var isPlanned: Bool { plannedAt != nil }
    /// 행사나 사진사가 아직 비어 있다
    var isUnfiled: Bool { event == nil || shooter == nil }
}

struct Shooter: Codable, Hashable, Identifiable {
    var id = uid("s")
    var name: String
    var x: String?
    /// 정사각 JPEG (예전 것은 96px, 지금은 400px)
    var avatar: Data?
    var unknown = false
    /// 이 사진사가 주는 파일의 이름 규칙. "HARU_" 처럼 앞부분, 또는 "*_haru*" 처럼 별표를 쓴 모양.
    /// 맞는 사진은 묻지 않고 이 사진사로 채운다.
    var filePattern: String?

    /// 파일 이름이 규칙에 맞는가 (대소문자 무시)
    func matches(fileName: String) -> Bool {
        guard let rule = filePattern?.trimmingCharacters(in: .whitespaces).lowercased(), !rule.isEmpty else { return false }
        let name = fileName.lowercased()
        guard rule.contains("*") else { return name.hasPrefix(rule) }
        // 별표는 "아무 글자나". 조각들이 순서대로 다 나오면 맞는 것으로 본다.
        let parts = rule.components(separatedBy: "*")
        var rest = Substring(name)
        for (i, part) in parts.enumerated() where !part.isEmpty {
            if i == 0 {
                guard rest.hasPrefix(part) else { return false }
                rest = rest.dropFirst(part.count)
            } else if i == parts.count - 1 {
                return rest.hasSuffix(part)
            } else {
                guard let r = rest.range(of: part) else { return false }
                rest = rest[r.upperBound...]
            }
        }
        return true
    }
}

/// 사진에 같이 찍힌 퍼슈트(사람). 내 퍼슈트는 Suit 가 짝으로 가리킨다.
struct Person: Codable, Hashable, Identifiable {
    var id = uid("p")
    var name: String
    var role: String?
    var x: String?
    var avatar: Data?
}

struct CareLog: Codable, Hashable, Identifiable {
    var id = uid("cl")
    var kinds: [String] = []
    var note: String?
    var at = Day.today
    /// 없으면 "아직 안 함"
    var doneAt: String?
}

/// 내 퍼슈트 대장
struct Suit: Codable, Hashable, Identifiable {
    var id = uid("su")
    var name: String
    var x: String?
    var avatar: Data?
    var maker: String?
    var debutAt: String?
    var birthday: String?
    var personId: String
    var memo: String?
    var retiredAt: String?
    var log: [CareLog] = []
}

struct Me: Codable, Hashable {
    var nick = ""
    var x: String?
    var avatar: Data?
}

struct Opts: Codable, Hashable {
    /// 복사 글에 행사명 해시태그를 넣는다
    var eventTag = true
    /// 기본 해시태그
    var tags: [String] = []
    /// 작가 아이디 앞 글자: # 또는 @
    var prefix = "#"
    var emoji = "📷"
    var homeTitle = "#FursuitFryday🍤"
    var homeTab = ""
    var accent = "blue"
    var accentHex = ""
    var friday = true
    /// 홈의 "업로드 후보 n장" 줄. nil = 켬. 옛 기록 파일에 없는 키라 옵셔널로 둔다.
    var plannedStrip: Bool?

    var showPlanned: Bool { plannedStrip ?? true }
}

struct Catalog: Codable, Equatable {
    var v = 1
    var updatedAt = Date.distantPast
    var me = Me()
    var opts = Opts()
    var events: [EventRecord] = []
    var eventTags: [EventTag] = []
    var todos: [Todo] = []
    /// 짐 챙기기 공용 목록. 새로 시작하면 비어 있다 (예전 기록 파일은 저장된 목록을 그대로 읽는다).
    var packing: [PackItem] = []
    var shooters: [Shooter] = []
    var people: [Person] = []
    var suits: [Suit] = []
    var careTags: [EventTag] = [("세탁", "blue"), ("에어링", "teal"), ("털 정리", "green"), ("수리", "red"), ("헤드", "purple"), ("바디", "amber"), ("발·손", "pink")]
        .map { EventTag(name: $0.0, color: $0.1) }
    /// 자유 태그. 설정에서만 만든다.
    var tags: [String] = []
    /// 카메라 → 사진사. 사용자가 "앞으로"를 켠 것만.
    var rules: [String: String] = [:]
    /// 거절한 제안 키
    var dismissed: [String] = []
    /// 지운 항목 표시 ("events:e12ab", "tags:이름" …). 합칠 때 되살아나지 않게 한다.
    var deleted: [String] = []
    /// 키는 사진의 클라우드 ID(없으면 "local:" + 로컬 ID)
    var photos: [String: PhotoRecord] = [:]
    /// 링크에서 받은 사진: "공급처:파일ID" → 사진 키. 같은 링크를 다시 열면 "받음"으로 보인다.
    /// 아래 둘 다 옛 기록 파일에 없는 키라 옵셔널이다(합성 Decodable 은 키가 없으면 실패한다).
    var imported: [String: String]?
    /// "공급처:폴더ID" · "공급처:owner:공유자ID" → 사진사 ID. 같은 링크·같은 공유자면 사진사를 미리 채운다.
    var linkShooters: [String: String]?
    /// 연말 결산: "2026" → 그해에 고른 것. 옛 기록 파일에 없는 키라 옵셔널.
    var recaps: [String: Recap]?

    /// 두 기록을 합친다. 사진은 장마다 나중에 고친 쪽, 나머지는 더 최근에 고친 기록이 이기고
    /// 한쪽에만 있는 항목은 남긴다. 지운 항목은 되살리지 않는다.
    static func merge(_ a: Catalog, _ b: Catalog) -> Catalog {
        let (newer, older) = a.updatedAt >= b.updatedAt ? (a, b) : (b, a)
        var out = newer
        out.deleted = Array(Set(a.deleted).union(b.deleted)).sorted()
        let gone = Set(out.deleted)
        for (key, r) in older.photos {
            if let mine = out.photos[key], mine.updatedAt >= r.updatedAt { continue }
            out.photos[key] = r
        }
        func join<E: Identifiable>(_ kind: String, _ x: [E], _ y: [E]) -> [E] where E.ID == String {
            (x + y.filter { e in !x.contains { $0.id == e.id } }).filter { !gone.contains("\(kind):\($0.id)") }
        }
        out.events = join("events", newer.events, older.events)
        out.eventTags = join("eventTags", newer.eventTags, older.eventTags)
        out.todos = join("todos", newer.todos, older.todos)
        out.packing = join("packing", newer.packing, older.packing)
        out.shooters = join("shooters", newer.shooters, older.shooters)
        out.people = join("people", newer.people, older.people)
        out.suits = join("suits", newer.suits, older.suits)
        out.careTags = join("careTags", newer.careTags, older.careTags)
        out.tags = (newer.tags + older.tags.filter { !newer.tags.contains($0) }).filter { !gone.contains("tags:\($0)") }
        out.dismissed = Array(Set(a.dismissed).union(b.dismissed)).sorted()
        for (cam, id) in older.rules where out.rules[cam] == nil { out.rules[cam] = id }
        out.imported = (newer.imported ?? [:]).merging(older.imported ?? [:]) { mine, _ in mine }
        out.linkShooters = (newer.linkShooters ?? [:]).merging(older.linkShooters ?? [:]) { mine, _ in mine }
        out.recaps = (newer.recaps ?? [:]).merging(older.recaps ?? [:]) { mine, _ in mine }
        out.dropGone()
        return out
    }

    /// 지운 행사·사진사·퍼슈트를 아직 가리키는 사진에서 그 지정을 뗀다.
    /// 그대로 두면 "미지정"도 아니고 어느 행사에도 안 속해서, 행사별로 묶는 사진 탭에서 사진이 통째로 안 보인다.
    /// 뗀 것이 있으면 true.
    @discardableResult
    mutating func dropGone() -> Bool {
        let gone = Set(deleted)
        guard !gone.isEmpty else { return false }
        var changed = false
        for (key, r) in photos {
            var now = r
            if let id = r.event, gone.contains("events:\(id)") { now.event = nil }
            if let id = r.shooter, gone.contains("shooters:\(id)") { now.shooter = nil }
            now.people.removeAll { gone.contains("people:\($0)") }
            if now != r {
                photos[key] = now
                changed = true
            }
        }
        return changed
    }

    static func encode(_ c: Catalog) throws -> Data {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return try e.encode(c)
    }

    static func decode(_ data: Data) throws -> Catalog {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return try d.decode(Catalog.self, from: data)
    }
}

/// X 아이디 다듬기. @·주소를 떼고 형식(영문·숫자·밑줄 15자)이 아니면 nil.
func normX(_ raw: String) -> String? {
    var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    for head in ["https://", "http://", "www.", "mobile.", "x.com/", "twitter.com/", "@"] where s.lowercased().hasPrefix(head) {
        s = String(s.dropFirst(head.count))
    }
    if let cut = s.firstIndex(where: { $0 == "/" || $0 == "?" }) { s = String(s[..<cut]) }
    let ok = !s.isEmpty && s.count <= 15 && s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }
    return ok ? s : nil
}

/// 링크의 도메인으로 채널을 알아본다
func channelOf(_ url: String) -> String {
    var u = url.lowercased()
    if let r = u.range(of: "://") { u = String(u[r.upperBound...]) }
    let host = String(u.prefix { !"/?#:".contains($0) })
    // 주소 전체에서 글자를 찾으면 dropbox.com 이 x.com 으로 잡힌다 — 도메인끼리 견준다
    func on(_ domains: String...) -> Bool { domains.contains { host == $0 || host.hasSuffix("." + $0) } }
    if on("instagram.com") { return "instagram" }
    if on("threads.net", "threads.com") { return "threads" }
    if on("x.com", "twitter.com", "fxtwitter.com", "vxtwitter.com", "fixupx.com") { return "x" }
    if on("blog.naver.com", "tistory.com", "brunch.co.kr", "velog.io") { return "blog" }
    if on("linkedin.com") { return "linkedin" }
    if on("bsky.app") { return "bsky" }
    return "etc"
}

func channelName(_ ch: String) -> String {
    switch ch {
    case "instagram": return "인스타그램"
    case "x": return "X"
    case "blog": return "블로그"
    case "linkedin": return "링크드인"
    case "threads": return "스레드"
    case "bsky": return "블루스카이"
    default: return "기타"
    }
}

/// "#" + 공백·문장부호를 뺀 글
func hashtagify(_ text: String) -> String {
    let drop = Set("·・.,'\"“”‘’!?()[]{}/\\|:;~-–— \t\n#")
    let body = String(text.filter { !drop.contains($0) })
    return body.isEmpty ? "" : "#" + body
}

@MainActor
final class CatalogStore: ObservableObject {
    @Published private(set) var catalog = Catalog() {
        didSet { revision &+= 1 }
    }
    /// 기록이 바뀔 때마다 오르는 번호. updatedAt 은 초 단위라 1초 안에 두 번 바뀐 것을 못 가린다.
    private(set) var revision = 0
    /// 마지막으로 내보낸 뒤에 바뀐 것이 있다
    @Published private(set) var dirty = UserDefaults.standard.bool(forKey: "fff.dirty")
    /// 읽기에 실패한 파일이 있었다 — 덮어쓰기 전에 옆에 보관해 둔다
    @Published private(set) var loadError: String?

    private let url: URL
    /// 프로필·로고 사진 폴더 (CatalogImages)
    private let imageDir: URL
    /// 지금 디스크에 있는 사진 — 바뀐 것만 다시 쓰려고 기억해 둔다
    private var written: [String: Data] = [:]
    private var saveTask: Task<Void, Never>?

    init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        url = dir.appendingPathComponent("catalog.json")
        imageDir = dir.appendingPathComponent("images", isDirectory: true)
        try? FileManager.default.createDirectory(at: imageDir, withIntermediateDirectories: true)
        written = CatalogImages.readAll(imageDir)
        var inline = false
        if let data = try? Data(contentsOf: url) {
            do {
                catalog = try Catalog.decode(data)
                // 예전 기록 파일은 사진이 안에 들어 있다 — 읽은 그대로 두고, 이번에 폴더로 옮긴다
                inline = !CatalogImages.collect(catalog).isEmpty
                CatalogImages.fill(&catalog, from: written)
                catalog.dropGone()
            } catch {
                // 깨진 파일을 빈 기록으로 조용히 덮어쓰면 복구할 길이 없어진다
                let keep = dir.appendingPathComponent("catalog-broken-\(Int(Date().timeIntervalSince1970)).json")
                try? data.write(to: keep)
                loadError = "기록 파일을 읽지 못해 따로 보관했어요 (\(keep.lastPathComponent)). 설정 › 자동 백업에서 되돌릴 수 있어요."
            }
        }
        Accent.apply(catalog.opts)
        if inline { saveNow() }
    }

    // MARK: 고치기

    /// 기록을 고친다. 사진 기록은 update 를 쓴다(장마다 고친 시각을 남겨야 한다).
    func edit(_ change: (inout Catalog) -> Void) {
        change(&catalog)
        Accent.apply(catalog.opts)
        touch()
    }

    func record(_ key: String) -> PhotoRecord { catalog.photos[key] ?? PhotoRecord() }

    // MARK: 되돌리기

    /// 일괄 지정·행사 삭제처럼 한 번에 여러 장이 바뀌는 일 직전에 기록을 통째로 찍어 둔다.
    /// 두 단계까지만 — 토스트가 떠 있는 몇 초 안에 "잘못 눌렀다" 를 되돌리는 용도다.
    /// 다른 기록 파일을 합치면(가져오기) 찍어 둔 것으로 돌아가면 안 되므로 버린다.
    private var undoStack: [Catalog] = []
    var canUndo: Bool { !undoStack.isEmpty }

    func checkpoint() {
        undoStack.append(catalog)
        if undoStack.count > 2 { undoStack.removeFirst() }
    }

    @discardableResult
    func undo() -> Bool {
        guard var back = undoStack.popLast() else { return false }
        // 되돌린 사진은 지금 고친 것으로 친다 — 그래야 다른 기록 파일과 합칠 때 잘못 누른 쪽이 이기지 않는다
        let now = Date.nowSec
        for (key, r) in catalog.photos where back.photos[key] != r {
            var old = back.photos[key] ?? PhotoRecord()
            old.updatedAt = now
            back.photos[key] = old
        }
        catalog = back
        Accent.apply(catalog.opts)
        touch()
        return true
    }

    func update(_ keys: [String], _ change: (inout PhotoRecord) -> Void) {
        guard !keys.isEmpty else { return }
        for key in keys {
            var r = record(key)
            change(&r)
            r.updatedAt = .nowSec
            catalog.photos[key] = r
        }
        touch()
    }

    /// 링크에서 받은 사진과 링크 → 사진사 짝을 기억한다
    func remember(imported: [String: String], links: [String], shooter: String?) {
        guard !imported.isEmpty || (shooter != nil && !links.isEmpty) else { return }
        catalog.imported = (catalog.imported ?? [:]).merging(imported) { _, new in new }
        if let shooter {
            var map = catalog.linkShooters ?? [:]
            for link in links { map[link] = shooter }
            catalog.linkShooters = map
        }
        touch()
    }

    func updateEvent(_ id: String, _ change: (inout EventRecord) -> Void) {
        guard let i = catalog.events.firstIndex(where: { $0.id == id }) else { return }
        change(&catalog.events[i])
        catalog.events[i].updatedAt = .nowSec
        touch()
    }

    func updateSuit(_ id: String, _ change: (inout Suit) -> Void) {
        guard let i = catalog.suits.firstIndex(where: { $0.id == id }) else { return }
        change(&catalog.suits[i])
        touch()
    }

    /// 지운 표시를 남긴다 — 다른 기록 파일과 합칠 때 되살아나지 않게
    func markDeleted(_ kind: String, _ key: String) {
        let mark = "\(kind):\(key)"
        if !catalog.deleted.contains(mark) { catalog.deleted.append(mark) }
    }

    /// 행사를 지운다. 사진은 지우지 않고 행사만 뗀다 — 지금 앨범에 없는 사진의 기록까지.
    func deleteEvent(_ id: String) {
        update(catalog.photos.filter { $0.value.event == id }.map(\.key)) { $0.event = nil }
        edit { $0.events.removeAll { $0.id == id } }
        markDeleted("events", id)
    }

    // MARK: 찾기

    func event(_ id: String?) -> EventRecord? { id.flatMap { id in catalog.events.first { $0.id == id } } }
    func shooter(_ id: String?) -> Shooter? { id.flatMap { id in catalog.shooters.first { $0.id == id } } }
    func person(_ id: String?) -> Person? { id.flatMap { id in catalog.people.first { $0.id == id } } }
    func suit(_ id: String?) -> Suit? { id.flatMap { id in catalog.suits.first { $0.id == id } } }
    func tagColor(_ name: String, care: Bool = false) -> String {
        (care ? catalog.careTags : catalog.eventTags).first { $0.name == name }?.color ?? "gray"
    }

    var activeSuits: [Suit] { catalog.suits.filter { $0.retiredAt == nil } }

    /// 그 퍼슈트를 데려간 행사 수 — 착용 횟수는 저장하지 않고 센다
    func wears(_ suitId: String) -> [EventRecord] { catalog.events.filter { $0.suits.contains(suitId) } }

    // MARK: 만들기

    /// "사진사 미상" — 알아봤지만 모르는 상태. 미지정과 다르다.
    func unknownShooter() -> String {
        if let s = catalog.shooters.first(where: { $0.unknown }) { return s.id }
        let s = Shooter(id: "s-unknown", name: "사진사 미상", unknown: true)
        edit { $0.shooters.append(s) }
        return s.id
    }

    @discardableResult
    func addShooter(_ name: String, x: String? = nil) -> String? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        if let same = catalog.shooters.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) { return same.id }
        let s = Shooter(name: name, x: x.flatMap(normX))
        edit { $0.shooters.append(s) }
        return s.id
    }

    @discardableResult
    func addPerson(_ name: String, role: String? = nil, x: String? = nil) -> String? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        if let same = catalog.people.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) { return same.id }
        let p = Person(name: name, role: role, x: x.flatMap(normX))
        edit { $0.people.append(p) }
        return p.id
    }

    func addEvent(_ e: EventRecord) {
        var e = e
        // 쓰는 퍼슈트가 하나뿐이면 물어볼 것이 없다
        if e.suits.isEmpty, activeSuits.count == 1 { e.suits = [activeSuits[0].id] }
        edit { $0.events.append(e) }
    }

    // MARK: 복사 글

    /// 해시태그 줄 + 빈 줄 + 크레딧 줄. 빈 쪽은 뺀다.
    func copyText(shooter: String?, eventName: String?) -> String {
        let o = catalog.opts
        var tags: [String] = []
        if o.eventTag, let eventName { tags.append(hashtagify(eventName)) }
        tags += o.tags
        return [tags.filter { !$0.isEmpty }.joined(separator: " "), credit(shooter)].compactMap { $0 }.filter { !$0.isEmpty }
            .joined(separator: "\n\n")
    }

    /// "📷 #아이디" — X 아이디가 있는 사진사만
    func credit(_ shooterId: String?) -> String? {
        guard let x = shooter(shooterId)?.x else { return nil }
        return "\(catalog.opts.emoji) \(catalog.opts.prefix)\(x)"
    }

    // MARK: 저장

    /// 사진의 키가 바뀌었을 때(로컬 ID → 클라우드 ID) 기록을 따라 옮긴다
    func rekey(_ pairs: [(from: String, to: String)]) {
        // 되돌리기용으로 찍어 둔 기록도 같이 옮긴다 — 안 그러면 되돌렸을 때 옛 키로 돌아가 기록이 사라져 보인다
        for i in undoStack.indices { Self.rekey(&undoStack[i], pairs) }
        var next = catalog
        guard Self.rekey(&next, pairs) else { return }
        catalog = next
        touch()
    }

    @discardableResult
    private static func rekey(_ c: inout Catalog, _ pairs: [(from: String, to: String)]) -> Bool {
        var changed = false
        for (from, to) in pairs {
            guard let old = c.photos[from] else { continue }
            if let existing = c.photos[to], existing.updatedAt >= old.updatedAt {
                c.photos[from] = nil
            } else {
                c.photos[to] = old
                c.photos[from] = nil
            }
            changed = true
        }
        // 링크에서 받은 사진 기억도 같은 키로 옮긴다
        if var imported = c.imported {
            let moves = Dictionary(pairs.map { ($0.from, $0.to) }, uniquingKeysWith: { a, _ in a })
            for (k, v) in imported { if let to = moves[v] { imported[k] = to; changed = true } }
            c.imported = imported
        }
        return changed
    }

    /// 내보내 둔 기록 파일을 지금 기록과 합친다
    func importNative(_ other: Catalog) {
        undoStack = []
        edit { $0 = Catalog.merge($0, other) }
    }

    /// 자동 백업 사본으로 통째로 되돌린다
    func restore(_ old: Catalog) {
        undoStack = []
        catalog = old
        catalog.dropGone()
        loadError = nil
        Accent.apply(catalog.opts)
        touch()
        saveNow()
    }

    /// 합친 결과로 통째로 바꾼다
    func replace(with merged: Catalog) {
        guard merged != catalog else { return }
        undoStack = []
        catalog = merged
        Accent.apply(catalog.opts)
        scheduleSave()
    }

    /// 기록을 내보냈다 — "바뀐 게 있어요" 표시를 끄고 내보낸 때를 남긴다(모아보기의 백업 띠가 본다)
    func markSynced() {
        dirty = false
        UserDefaults.standard.set(false, forKey: "fff.dirty")
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "fff.exportedAt")
    }

    private func touch() {
        catalog.updatedAt = .nowSec
        if !dirty {
            dirty = true
            UserDefaults.standard.set(true, forKey: "fff.dirty")
        }
        scheduleSave()
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            if !Task.isCancelled { self?.saveNow() }
        }
    }

    /// 사진을 먼저 폴더에 쓰고, 그다음 사진을 뺀 기록 파일을 쓴다.
    /// 사진 한 장이라도 못 쓰면 이번에는 예전처럼 사진을 기록 파일 안에 넣어 둔다 — 사진을 잃지 않게.
    func saveNow() {
        saveTask?.cancel()
        let images = CatalogImages.collect(catalog)
        var ok = true
        for (name, data) in images where written[name] != data {
            if (try? data.write(to: imageDir.appendingPathComponent(name), options: .atomic)) != nil {
                written[name] = data
            } else {
                ok = false
            }
        }
        // 지운 사람·행사의 사진 파일은 치운다. 기록 파일을 못 읽은 채라면 아무것도 지우지 않는다.
        if ok, loadError == nil {
            for name in written.keys where images[name] == nil {
                try? FileManager.default.removeItem(at: imageDir.appendingPathComponent(name))
                written[name] = nil
            }
        }
        guard let data = try? Catalog.encode(ok ? CatalogImages.stripped(catalog) : catalog) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

/// 프로필·로고 사진은 기록 파일 밖 images 폴더에 한 장씩 둔다.
/// 기록 파일(catalog.json)은 글자만 남아서, 태그 하나 고칠 때마다 사진까지 다시 쓰지 않는다.
/// 앱 안의 기록(메모리)과 내보내기 파일에는 예전처럼 사진이 함께 들어 있다.
enum CatalogImages {
    private static func safe(_ id: String) -> String {
        String(id.map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") ? $0 : "_" })
    }

    static func name(_ kind: String, _ id: String) -> String { "\(kind)-\(safe(id)).jpg" }

    /// 파일 이름 → 사진
    static func collect(_ c: Catalog) -> [String: Data] {
        var out: [String: Data] = [:]
        if let d = c.me.avatar { out["me.jpg"] = d }
        for x in c.shooters { if let d = x.avatar { out[name("shooter", x.id)] = d } }
        for x in c.people { if let d = x.avatar { out[name("person", x.id)] = d } }
        for x in c.suits { if let d = x.avatar { out[name("suit", x.id)] = d } }
        for x in c.events { if let d = x.logo { out[name("event", x.id)] = d } }
        return out
    }

    /// 사진을 뺀 기록 — 기록 파일에 쓰는 모양
    static func stripped(_ c: Catalog) -> Catalog {
        var c = c
        c.me.avatar = nil
        for i in c.shooters.indices { c.shooters[i].avatar = nil }
        for i in c.people.indices { c.people[i].avatar = nil }
        for i in c.suits.indices { c.suits[i].avatar = nil }
        for i in c.events.indices { c.events[i].logo = nil }
        return c
    }

    /// 폴더의 사진을 기록에 채운다. 기록 안에 이미 사진이 있으면 그쪽을 둔다(예전 파일이 더 정확하다).
    static func fill(_ c: inout Catalog, from files: [String: Data]) {
        guard !files.isEmpty else { return }
        if c.me.avatar == nil { c.me.avatar = files["me.jpg"] }
        for i in c.shooters.indices where c.shooters[i].avatar == nil { c.shooters[i].avatar = files[name("shooter", c.shooters[i].id)] }
        for i in c.people.indices where c.people[i].avatar == nil { c.people[i].avatar = files[name("person", c.people[i].id)] }
        for i in c.suits.indices where c.suits[i].avatar == nil { c.suits[i].avatar = files[name("suit", c.suits[i].id)] }
        for i in c.events.indices where c.events[i].logo == nil { c.events[i].logo = files[name("event", c.events[i].id)] }
    }

    static func readAll(_ dir: URL) -> [String: Data] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        var out: [String: Data] = [:]
        for n in names where n.hasSuffix(".jpg") {
            if let d = try? Data(contentsOf: dir.appendingPathComponent(n)) { out[n] = d }
        }
        return out
    }
}
