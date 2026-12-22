import Foundation

/// 자동 백업 — 하루에 한 번, 앱을 처음 열 때의 기록을 폰 안에 사본으로 남긴다. 최근 7개만 둔다.
///
/// - 프로필·로고 사진까지 든 온전한 파일이라(내보내기와 같은 모양) 하나만 있어도 되돌릴 수 있다.
/// - 바뀐 게 없는 날은 남기지 않는다 — 같은 사본이 쌓여 옛 기록을 밀어내지 않게.
/// - 앱을 지우면 같이 사라진다. 그래서 파일로 내보내기를 대신하지는 않는다.
enum AutoBackup {
    struct Copy: Identifiable, Hashable {
        let url: URL
        /// "YYYY-MM-DD". 되돌리기 직전에 남긴 사본이면 nil.
        let day: String?
        let bytes: Int
        var id: String { url.lastPathComponent }
    }

    static let keep = 7
    private static let beforeName = "before-restore.json"
    private static let dayKey = "fff.autoBackup.day"

    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("backups", isDirectory: true)
    }

    /// 오늘 몫을 아직 안 했으면 한다. 앱이 앞으로 올 때마다 불러도 된다.
    @MainActor
    static func runIfDue(_ store: CatalogStore) {
        let today = Day.today
        // 기록 파일을 못 읽어 빈 채로 켜졌을 때는 남기지 않는다
        guard store.loadError == nil, UserDefaults.standard.string(forKey: dayKey) != today else { return }
        let catalog = store.catalog
        Task.detached(priority: .utility) {
            if write(catalog, day: today, in: folder) { UserDefaults.standard.set(today, forKey: dayKey) }
        }
    }

    /// 그날의 사본을 남기고 오래된 것을 치운다. 오늘 할 일이 끝났으면(바뀐 게 없는 것도 포함) true.
    static func write(_ catalog: Catalog, day: String, in dir: URL) -> Bool {
        let empty = catalog.photos.isEmpty && catalog.events.isEmpty && catalog.shooters.isEmpty
            && catalog.people.isEmpty && catalog.suits.isEmpty && catalog.todos.isEmpty && catalog.packing.isEmpty
        guard !empty else { return false }
        let days = list(in: dir).filter { $0.day != nil }
        if days.contains(where: { $0.day == day }) { return true }
        guard let data = try? Catalog.encode(catalog) else { return false }
        if let last = days.first, (try? Data(contentsOf: last.url)) == data { return true }
        guard save(data, "catalog-\(day).json", in: dir) else { return false }
        for old in list(in: dir).filter({ $0.day != nil }).dropFirst(keep) { try? FileManager.default.removeItem(at: old.url) }
        return true
    }

    /// 되돌리기 직전의 기록 하나 — 잘못 되돌렸을 때 다시 돌아올 자리
    static func writeBeforeRestore(_ catalog: Catalog, in dir: URL) -> Bool {
        guard let data = try? Catalog.encode(catalog) else { return false }
        return save(data, beforeName, in: dir)
    }

    /// 되돌리기 직전 사본이 맨 앞, 그다음 최근 날짜부터
    static func list(in dir: URL) -> [Copy] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        return names.compactMap { name -> Copy? in
            var day: String?
            if name != beforeName {
                guard name.hasPrefix("catalog-"), name.hasSuffix(".json") else { return nil }
                let d = String(name.dropFirst(8).dropLast(5))
                guard d.count == 10, Day.utc(d) != nil else { return nil }
                day = d
            }
            let url = dir.appendingPathComponent(name)
            let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber
            return Copy(url: url, day: day, bytes: size?.intValue ?? 0)
        }
        .sorted { ($0.day ?? "9999") > ($1.day ?? "9999") }
    }

    static func read(_ copy: Copy) -> Catalog? {
        (try? Data(contentsOf: copy.url)).flatMap { try? Catalog.decode($0) }
    }

    private static func save(_ data: Data, _ name: String, in dir: URL) -> Bool {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        #if os(iOS)
        // 원래 기록이 이미 아이폰 백업에 들어간다 — 사본까지 넣어 iCloud 용량을 쓰지 않는다
        var folder = dir
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        #endif
        return (try? data.write(to: dir.appendingPathComponent(name), options: .atomic)) != nil
    }
}
