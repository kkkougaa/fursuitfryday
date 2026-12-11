import CoreText
import SwiftUI
import UniformTypeIdentifiers

/// 결산 카드 글꼴 — 아이폰 기본 / 프리텐다드(앱에 들어 있음) / 내가 넣은 글꼴 파일.
/// 고른 값과 내 글꼴 파일은 이 기기에만 둔다 (기록 파일에는 넣지 않는다).
enum RecapFont {
    enum Choice: String, CaseIterable {
        case system, pretendard, custom
    }

    /// 앱에 넣은 프리텐다드 가변 글꼴 (SIL OFL — 같은 폴더의 라이선스 파일)
    static let pretendard = "PretendardVariable-Regular"
    private static let customKey = "fff.recap.font.custom"
    private static var registered = false

    static var customName: String? { UserDefaults.standard.string(forKey: customKey) }

    private static var folder: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("fonts")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// 카드를 그리기 전에 한 번. 앱에 든 글꼴과 전에 넣은 내 글꼴을 이 앱 안에서만 쓰게 등록한다.
    static func prepare() {
        guard !registered else { return }
        registered = true
        if let url = Bundle.main.url(forResource: "PretendardVariable", withExtension: "ttf") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        if let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            for f in files { CTFontManagerRegisterFontsForURL(f as CFURL, .process, nil) }
        }
    }

    /// 파일 앱에서 고른 글꼴(.ttf · .otf)을 들여와 등록하고, 그 글꼴 이름을 돌려준다
    static func importFont(_ picked: URL) throws -> String {
        prepare()
        let scoped = picked.startAccessingSecurityScopedResource()
        defer { if scoped { picked.stopAccessingSecurityScopedResource() } }
        guard let descs = CTFontManagerCreateFontDescriptorsFromURL(picked as CFURL) as? [CTFontDescriptor],
              let first = descs.first,
              let name = CTFontDescriptorCopyAttribute(first, kCTFontNameAttribute) as? String else {
            throw CocoaError(.fileReadCorruptFile)
        }
        // 전에 넣은 글꼴은 치운다 — 하나만 둔다
        if let old = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            for f in old {
                CTFontManagerUnregisterFontsForURL(f as CFURL, .process, nil)
                try? FileManager.default.removeItem(at: f)
            }
        }
        let dest = folder.appendingPathComponent(picked.lastPathComponent)
        try FileManager.default.copyItem(at: picked, to: dest)
        CTFontManagerRegisterFontsForURL(dest as CFURL, .process, nil)
        UserDefaults.standard.set(name, forKey: customKey)
        return name
    }

    static let types: [UTType] = [.font, UTType(filenameExtension: "ttf"), UTType(filenameExtension: "otf")].compactMap { $0 }

    /// 고른 글꼴로 크기·굵기를 맞춘 Font. 가변 글꼴이면 굵기 축(wght)을 직접 돌린다.
    static func font(_ size: CGFloat, _ weight: Font.Weight, _ choice: Choice) -> Font {
        let name: String?
        switch choice {
        case .system: name = nil
        case .pretendard: name = pretendard
        case .custom: name = customName
        }
        guard let name else { return .system(size: size, weight: weight) }
        let wght: Int
        switch weight {
        case .medium: wght = 500
        case .semibold: wght = 600
        case .bold: wght = 700
        case .heavy, .black: wght = 800
        case .light, .thin, .ultraLight: wght = 300
        default: wght = 400
        }
        let attrs: [CFString: Any] = [
            kCTFontNameAttribute: name,
            kCTFontVariationAttribute: [0x7767_6874: wght] as [Int: Int],
        ]
        let desc = CTFontDescriptorCreateWithAttributes(attrs as CFDictionary)
        return Font(CTFontCreateWithFontDescriptor(desc, size, nil))
    }
}
