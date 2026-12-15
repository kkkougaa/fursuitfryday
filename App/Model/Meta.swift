import CoreLocation
import ImageIO
import Photos
import SwiftUI
import UIKit

// 테마 색, 촬영 정보(EXIF) 읽기, 프로필 사진 받기, 촬영 장소 이름

/// 사진의 위치를 동네 이름으로 바꾼다(애플 지오코더). 행사 제안 카드에 "어디서 찍었는지"를 보여주려고 쓴다.
@MainActor
final class PlaceNames: ObservableObject {
    static let shared = PlaceNames()
    @Published private(set) var names: [String: String] = [:]
    private var asked: Set<String> = []

    /// 이미 알면 바로 주고, 모르면 뒤에서 알아본 뒤 화면을 다시 그리게 한다
    func name(_ location: CLLocation?) -> String? {
        guard let location else { return nil }
        let key = String(format: "%.2f,%.2f", location.coordinate.latitude, location.coordinate.longitude)
        if let known = names[key] { return known.isEmpty ? nil : known }
        if asked.insert(key).inserted {
            Task {
                let mark = try? await CLGeocoder().reverseGeocodeLocation(location).first
                names[key] = [mark?.locality, mark?.subLocality ?? mark?.name].compactMap { $0 }.joined(separator: " ")
            }
        }
        return nil
    }
}

/// 앱 전체 강조색. 색 하나에서 누름·면·글자색을 만들어 낸다(웹 버전의 accentVars 와 같은 방식).
enum Accent {
    static let presets: [(key: String, name: String, hex: UInt32)] = [
        ("blue", "파랑", 0x3182F6), ("teal", "청록", 0x109595), ("green", "초록", 0x02A262), ("purple", "보라", 0x7B5CE5),
        ("pink", "분홍", 0xD6409F), ("red", "빨강", 0xF04452), ("amber", "호박", 0xED6700), ("ink", "먹색", 0x333D4B),
    ]

    private(set) static var hex: UInt32 = 0x3182F6

    static func apply(_ opts: Opts) {
        if opts.accent == "custom", let custom = parse(opts.accentHex) {
            hex = custom
        } else {
            hex = presets.first { $0.key == opts.accent }?.hex ?? 0x3182F6
        }
    }

    static func name(_ opts: Opts) -> String {
        opts.accent == "custom" ? opts.accentHex.uppercased() : (presets.first { $0.key == opts.accent }?.name ?? "파랑")
    }

    /// "#RGB" 또는 "#RRGGBB"
    static func parse(_ text: String) -> UInt32? {
        var s = text.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
        guard s.count == 6 else { return nil }
        return UInt32(s, radix: 16)
    }

    private static func hsl(_ hex: UInt32) -> (h: Double, s: Double, l: Double) {
        let r = Double((hex >> 16) & 0xFF) / 255, g = Double((hex >> 8) & 0xFF) / 255, b = Double(hex & 0xFF) / 255
        let mx = max(r, g, b), mn = min(r, g, b), l = (mx + mn) / 2
        guard mx != mn else { return (0, 0, l) }
        let d = mx - mn
        let s = l > 0.5 ? d / (2 - mx - mn) : d / (mx + mn)
        var h: Double
        if mx == r { h = (g - b) / d + (g < b ? 6 : 0) } else if mx == g { h = (b - r) / d + 2 } else { h = (r - g) / d + 4 }
        h /= 6
        return (h, s, l)
    }

    private static func rgb(_ h: Double, _ s: Double, _ l: Double) -> UInt32 {
        func channel(_ p: Double, _ q: Double, _ t0: Double) -> Double {
            var t = t0
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            if t < 1 / 6 { return p + (q - p) * 6 * t }
            if t < 1 / 2 { return q }
            if t < 2 / 3 { return p + (q - p) * (2 / 3 - t) * 6 }
            return p
        }
        let q = l < 0.5 ? l * (1 + s) : l + s - l * s, p = 2 * l - q
        let r = s == 0 ? l : channel(p, q, h + 1 / 3), g = s == 0 ? l : channel(p, q, h), b = s == 0 ? l : channel(p, q, h - 1 / 3)
        return (UInt32((r * 255).rounded()) << 16) | (UInt32((g * 255).rounded()) << 8) | UInt32((b * 255).rounded())
    }

    private static func luminance(_ hex: UInt32) -> Double {
        func lin(_ v: UInt32) -> Double {
            let c = Double(v) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * lin((hex >> 16) & 0xFF) + 0.7152 * lin((hex >> 8) & 0xFF) + 0.0722 * lin(hex & 0xFF)
    }

    /// 흰 글자를 받칠 수 있는 색인가 (대비 2.4 이상)
    static func holdsWhite(_ hex: UInt32) -> Bool { 1.05 / (luminance(hex) + 0.05) >= 2.4 }

    private static var darkMain: UInt32 {
        let c = hsl(hex)
        return rgb(c.h, c.s, min(max(c.l + 0.1, 0.62), 0.74))
    }

    static var main: Color { Color(light: hex, dark: darkMain) }

    /// 옅은 면 위에 쓰는 글자색 — 본색보다 한 단 어둡게
    static var text: Color {
        let c = hsl(hex)
        return Color(light: rgb(c.h, c.s, min(c.l, 0.43)), dark: darkMain)
    }

    static var fill: Color {
        let c = hsl(hex)
        return Color(light: rgb(c.h, min(c.s, 0.92), 0.96), dark: rgb(c.h, min(c.s, 0.34), 0.16))
    }

    static var onMain: Color {
        Color(light: holdsWhite(hex) ? 0xFFFFFF : 0x101318, dark: holdsWhite(darkMain) ? 0xFFFFFF : 0x101318)
    }
}

struct PhotoMeta: Codable, Hashable {
    var camera: String?
    var lens: String?
    var exposure: String?
    var iso: Int?
    /// 사진에 적힌 촬영 시각 (EXIF DateTimeOriginal, 시간대 없음) — "2026-05-22 16:11"
    /// 사진첩의 날짜(creationDate)는 저장·가져온 시각일 때가 많아서 이것과 다르다.
    var shot: String?
    /// 촬영 시각까지 찾아봤는지. 그 전에 읽어 둔 기록은 nil 이라 한 번 다시 읽는다.
    var dated: Bool?

    /// 촬영 날짜만 — "2026-05-22"
    var shotDay: String? { shot.map { String($0.prefix(10)) } }
    /// 촬영 시각만 — "16:11"
    var shotTime: String? { shot.flatMap { $0.count >= 16 ? String($0.suffix(5)) : nil } }
}

private final class DataBox: @unchecked Sendable {
    var data: Data?
}

/// 촬영 정보. 사진첩이 카메라 모델을 바로 주지 않아서 원본 머리말을 읽어 이 기기에 적어 둔다.
/// 카메라 → 사진사 제안이 이걸 쓴다.
@MainActor
final class MetaStore: ObservableObject {
    static let shared = MetaStore()

    /// 로컬 ID → 촬영 정보. 읽어 봤지만 없던 사진은 빈 값으로 남겨 다시 읽지 않는다.
    @Published private(set) var metas: [String: PhotoMeta] = [:]
    private let url: URL
    private var sweeping = false

    private init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        url = dir.appendingPathComponent("photo-meta.json")
        if let data = try? Data(contentsOf: url), let saved = try? JSONDecoder().decode([String: PhotoMeta].self, from: data) {
            metas = saved
        }
    }

    func camera(_ localId: String) -> String? { metas[localId]?.camera }

    /// 로컬 ID → 원본 파일 이름. 사진사별 파일명 규칙이 쓴다.
    @Published private(set) var names: [String: String] = [:]
    private var naming = false
    private var namesURL: URL { url.deletingLastPathComponent().appendingPathComponent("photo-names.json") }

    /// 파일 이름은 사진을 열지 않고 알 수 있어서 전부 훑는다
    func indexNames(_ localIds: [String]) {
        if names.isEmpty, let data = try? Data(contentsOf: namesURL),
           let saved = try? JSONDecoder().decode([String: String].self, from: data) {
            names = saved
        }
        guard !naming else { return }
        let todo = localIds.filter { names[$0] == nil }
        guard !todo.isEmpty else { return }
        naming = true
        Task.detached(priority: .utility) { [weak self] in
            var found: [String: String] = [:]
            var start = 0
            while start < todo.count {
                let chunk = Array(todo[start..<min(start + 500, todo.count)])
                start += 500
                PHAsset.fetchAssets(withLocalIdentifiers: chunk, options: nil).enumerateObjects { asset, _, _ in
                    if let name = PHAssetResource.assetResources(for: asset).first?.originalFilename {
                        found[asset.localIdentifier] = name
                    }
                }
            }
            let result = found
            await self?.mergeNames(result)
        }
    }

    private func mergeNames(_ found: [String: String]) {
        naming = false
        guard !found.isEmpty else { return }
        names.merge(found) { _, new in new }
        if let data = try? JSONEncoder().encode(names) { try? data.write(to: namesURL, options: .atomic) }
    }

    /// 아직 안 읽은 사진을 뒤에서 훑는다. iCloud 에만 있는 원본은 내려받지 않고 건너뛴다.
    func sweep(_ localIds: [String]) {
        guard !sweeping else { return }
        let todo = Array(localIds.filter { metas[$0] == nil }.prefix(400))
        guard !todo.isEmpty else { return }
        sweeping = true
        Task.detached(priority: .utility) { [weak self] in
            var batch: [String: PhotoMeta] = [:]
            for id in todo {
                batch[id] = Self.read(id, network: false) ?? PhotoMeta()
                if batch.count >= 40 {
                    let part = batch
                    batch = [:]
                    await self?.merge(part)
                }
            }
            let rest = batch
            await self?.merge(rest, done: true)
        }
    }

    /// 사진 한 장은 필요하면 내려받아서라도 읽는다
    func load(_ localId: String) async -> PhotoMeta? {
        if let m = metas[localId], m != PhotoMeta(), m.dated != nil { return m }
        let m = await Task.detached(priority: .userInitiated) { Self.read(localId, network: true) }.value
        if let m { merge([localId: m]) }
        return m
    }

    private func merge(_ part: [String: PhotoMeta], done: Bool = false) {
        if !part.isEmpty {
            metas.merge(part) { _, new in new }
            if let data = try? JSONEncoder().encode(metas) { try? data.write(to: url, options: .atomic) }
        }
        if done { sweeping = false }
    }

    /// "2026:05:22 16:11:52" → "2026-05-22 16:11". 0000:00:00 같은 빈 값은 nil.
    nonisolated static func exifTime(_ raw: String) -> String? {
        let s = raw.trimmingCharacters(in: .whitespaces)
        let c = Array(s)
        guard c.count >= 16, c[4] == ":", c[7] == ":" else { return nil }
        let day = String(c[0..<10]).replacingOccurrences(of: ":", with: "-")
        guard let year = Int(day.prefix(4)), year > 1900, Day.utc(day) != nil else { return nil }
        return day + " " + String(c[11..<16])
    }

    nonisolated private static func read(_ localId: String, network: Bool) -> PhotoMeta? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [localId], options: nil).firstObject else { return nil }
        let o = PHImageRequestOptions()
        o.isSynchronous = true
        o.isNetworkAccessAllowed = network
        let box = DataBox()
        PHImageManager.default().requestImageDataAndOrientation(for: asset, options: o) { data, _, _, _ in box.data = data }
        guard let data = box.data, let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return nil }
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        var meta = PhotoMeta()
        let make = (tiff[kCGImagePropertyTIFFMake] as? String ?? "").trimmingCharacters(in: .whitespaces)
        let model = (tiff[kCGImagePropertyTIFFModel] as? String ?? "").trimmingCharacters(in: .whitespaces)
        // 모델명이 제조사로 시작하면("Canon EOS R6") 제조사를 한 번 더 붙이지 않는다
        let camera = model.lowercased().hasPrefix(make.lowercased()) ? model : "\(make) \(model)".trimmingCharacters(in: .whitespaces)
        meta.camera = camera.isEmpty ? nil : camera
        meta.lens = exif[kCGImagePropertyExifLensModel] as? String
        var parts: [String] = []
        if let t = exif[kCGImagePropertyExifExposureTime] as? Double, t > 0 {
            parts.append(t >= 1 ? "\(Int(t.rounded()))s" : "1/\(Int((1 / t).rounded()))s")
        }
        if let f = exif[kCGImagePropertyExifFNumber] as? Double { parts.append("f/" + String(format: "%g", f)) }
        meta.exposure = parts.isEmpty ? nil : parts.joined(separator: " · ")
        meta.iso = (exif[kCGImagePropertyExifISOSpeedRatings] as? [Int])?.first
        // 찍은 시각. TIFF 의 DateTime 은 편집·저장한 시각일 수 있어서 쓰지 않는다.
        let raw = (exif[kCGImagePropertyExifDateTimeOriginal] as? String) ?? (exif[kCGImagePropertyExifDateTimeDigitized] as? String)
        meta.shot = raw.flatMap(Self.exifTime)
        meta.dated = true
        return meta
    }
}

enum Avatars {
    /// 가운데를 정사각으로 잘라 줄인 JPEG. 프로필 사진·행사 로고 공용. 원본이 더 작으면 키우지 않는다.
    static func square(_ image: UIImage, side wanted: CGFloat) -> Data? {
        let side = min(wanted, min(image.size.width * image.scale, image.size.height * image.scale).rounded(.down))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let short = min(image.size.width, image.size.height)
        guard short > 0 else { return nil }
        let scale = side / short
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        return renderer.jpegData(withCompressionQuality: 0.9) { _ in
            image.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
        }
    }

    enum Failure: Error {
        case notFound, limited, network

        var text: String {
            switch self {
            case .notFound: return "지금은 그 아이디의 프로필 사진을 못 찾았어요"
            case .limited: return "지금은 프로필 사진 서비스가 바빠요. 잠시 뒤 다시 해 보세요"
            case .network: return "프로필 사진을 받아오지 못했어요"
            }
        }
    }

    /// X 프로필 사진을 fxtwitter 에서 받는다. 보내는 것은 X 아이디뿐이다.
    /// 못 받은 것은 앱이 켜질 때 unavatar 무료판으로 하루 몇 개씩 조용히 채운다 (fillMissing).
    static func fetch(x: String, force: Bool = false) async throws -> Data {
        // 한 번 받은 사진은 기기에 둔다 — 같은 아이디를 다시 물어 호출 한도를 쓰지 않게. 30일이 지나면 새로 받는다.
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("avatars")
        // 예전 캐시와 섞이지 않게 이름을 바꿨다 (v2: 200px 로 받아 둔 것 버리기)
        let file = cacheFile(dir, x)
        if !force, let made = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date,
           Date().timeIntervalSince(made) < 30 * 86400, let cached = try? Data(contentsOf: file) {
            return cached
        }
        let fresh = try await download(x: x)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? fresh.write(to: file, options: .atomic)
        return fresh
    }

    /// 저장하는 프로필 사진 한 변 (px). 화면에서 크게 봐도 깨지지 않게 원본 크기 그대로.
    static let side: CGFloat = 400

    private static func cacheFile(_ dir: URL, _ x: String) -> URL {
        dir.appendingPathComponent(x.lowercased() + "-\(Int(side))v2.jpg")
    }

    /// X 프로필 사진 주소의 크기 꼬리(_normal, _200x200 …)를 400px 로 바꾼다.
    /// fxtwitter 는 이미 _200x200 으로 줘서, _normal 만 바꾸면 200px 로 받아 흐릿했다.
    static func bigAvatarURL(_ raw: String) -> URL? {
        let fixed = raw.replacingOccurrences(of: #"_(normal|bigger|mini|reasonably_small|\d+x\d+)(\.[A-Za-z]+)$"#,
                                             with: "_400x400$2", options: .regularExpression)
        return URL(string: fixed)
    }

    /// 저장된 사진의 짧은 변 (px). 못 읽으면 0.
    static func pixelSide(_ data: Data?) -> CGFloat {
        guard let data, let image = UIImage(data: data) else { return 0 }
        return min(image.size.width * image.scale, image.size.height * image.scale)
    }

    private static func download(x: String) async throws -> Data {
        try await fromFxTwitter(x: x)
    }

    private static func fromFxTwitter(x: String) async throws -> Data {
        guard let handle = x.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let api = URL(string: "https://api.fxtwitter.com/\(handle)") else { throw Failure.network }
        var req = URLRequest(url: api)
        // 이름표가 없으면 사람 브라우저로 보고 안내 페이지로 돌려보낸다
        req.setValue("FursuitFryday-iOS", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req) else { throw Failure.network }
        switch (resp as? HTTPURLResponse)?.statusCode {
        case 200: break
        case 404: throw Failure.notFound
        case 429: throw Failure.limited
        default: throw Failure.network
        }
        struct Body: Decodable {
            struct User: Decodable { let avatar_url: String? }
            let user: User?
        }
        // 기본 주소는 작은 크기라 400px 로 바꿔 받는다
        guard let raw = (try? JSONDecoder().decode(Body.self, from: data))?.user?.avatar_url,
              let big = bigAvatarURL(raw),
              let (img, imgResp) = try? await URLSession.shared.data(from: big),
              (imgResp as? HTTPURLResponse)?.statusCode == 200,
              let image = UIImage(data: img), let small = square(image, side: side) else { throw Failure.network }
        return small
    }

    fileprivate static func fromUnavatar(x: String) async throws -> Data {
        var c = URLComponents(string: "https://unavatar.io/x/\(x)")!
        c.queryItems = [URLQueryItem(name: "fallback", value: "false")]
        guard let url = c.url, let (data, resp) = try? await URLSession.shared.data(from: url) else { throw Failure.network }
        switch (resp as? HTTPURLResponse)?.statusCode {
        case 200: break
        case 404: throw Failure.notFound
        case 429: throw Failure.limited
        default: throw Failure.network
        }
        guard let image = UIImage(data: data), let small = square(image, side: side) else { throw Failure.network }
        return small
    }
}

extension Avatars {
    /// 예전에 96px 로 받아 둔 프로필 사진을 한 번만 큰 사진으로 다시 받는다.
    /// 아이디가 있는 것만, 하나씩 천천히. 실패한 건 원래 사진을 그대로 둔다.
    @MainActor
    static func upgradeOld(store: CatalogStore) async {
        let flag = "fff.avatar.hq1"
        guard !UserDefaults.standard.bool(forKey: flag) else { return }
        func small(_ d: Data?) -> Bool {
            guard let d, let img = UIImage(data: d) else { return false }
            return img.size.width * img.scale < 200
        }
        let c = store.catalog
        var handles: [String] = []
        func add(_ x: String?, _ avatar: Data?) {
            if let x, small(avatar), !handles.contains(where: { $0.caseInsensitiveCompare(x) == .orderedSame }) { handles.append(x) }
        }
        for s in c.shooters { add(s.x, s.avatar) }
        for p in c.people { add(p.x, p.avatar) }
        for s in c.suits { add(s.x, s.avatar) }
        add(c.me.x, c.me.avatar)

        for x in handles {
            guard let data = try? await fetch(x: x, force: true) else { continue }
            let same: (String?) -> Bool = { $0?.caseInsensitiveCompare(x) == .orderedSame }
            store.edit { c in
                for i in c.shooters.indices where same(c.shooters[i].x) && small(c.shooters[i].avatar) { c.shooters[i].avatar = data }
                for i in c.people.indices where same(c.people[i].x) && small(c.people[i].avatar) { c.people[i].avatar = data }
                for i in c.suits.indices where same(c.suits[i].x) && small(c.suits[i].avatar) { c.suits[i].avatar = data }
                if same(c.me.x), small(c.me.avatar) { c.me.avatar = data }
            }
            try? await Task.sleep(for: .seconds(1.5))
        }
        UserDefaults.standard.set(true, forKey: flag)
    }

    /// 아이디는 있는데 프로필 사진이 없는 것을 unavatar 무료판으로 채운다.
    /// 무료판은 하루 호출 수가 적어서, 하루 한 번 몇 개만 묻고 바쁘다고 하면 바로 멈춘다.
    @MainActor
    static func fillMissing(store: CatalogStore) async {
        // 이름을 바꿔서, 업데이트 뒤 첫 실행에 흐린 사진을 바로 다시 받게
        let flag = "fff.avatar.fillDay2"
        let today = Day.string(Date())
        guard UserDefaults.standard.string(forKey: flag) != today else { return }
        UserDefaults.standard.set(today, forKey: flag)
        let c = store.catalog
        var handles: [String] = []
        func add(_ x: String?, _ avatar: Data?) {
            // 없는 것, 그리고 예전에 작게 받아 흐린 것
            if let x, avatar == nil || pixelSide(avatar) < side - 1,
               !handles.contains(where: { $0.caseInsensitiveCompare(x) == .orderedSame }) { handles.append(x) }
        }
        for s in c.shooters { add(s.x, s.avatar) }
        for p in c.people { add(p.x, p.avatar) }
        for s in c.suits { add(s.x, s.avatar) }
        add(c.me.x, c.me.avatar)

        for x in handles.prefix(12) {
            let data: Data
            do {
                // fxtwitter 가 400px 를 주고, 안 되면 unavatar 로
                data = try await fromFxTwitter(x: x)
            } catch Failure.limited {
                return
            } catch {
                do { data = try await fromUnavatar(x: x) } catch Failure.limited { return } catch { continue }
            }
            let got = pixelSide(data)
            let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("avatars")
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? data.write(to: cacheFile(dir, x), options: .atomic)
            let same: (String?) -> Bool = { $0?.caseInsensitiveCompare(x) == .orderedSame }
            // 직접 고른 사진은 건드리지 않게, 비었거나 새로 받은 게 더 선명할 때만 바꾼다
            let better: (Data?) -> Bool = { $0 == nil || pixelSide($0) < got }
            store.edit { c in
                for i in c.shooters.indices where same(c.shooters[i].x) && better(c.shooters[i].avatar) { c.shooters[i].avatar = data }
                for i in c.people.indices where same(c.people[i].x) && better(c.people[i].avatar) { c.people[i].avatar = data }
                for i in c.suits.indices where same(c.suits[i].x) && better(c.suits[i].avatar) { c.suits[i].avatar = data }
                if same(c.me.x), better(c.me.avatar) { c.me.avatar = data }
            }
            try? await Task.sleep(for: .seconds(2))
        }
    }
}
