import SwiftUI
import UIKit

/// 사진사 링크를 복사해 두고 앱을 켜면 위에 "사진 가져올까요?" 띠를 띄운다.
///
/// - 클립보드 내용을 몰래 읽지 않는다. "주소가 있는 것 같다"만 묻고(이건 붙여넣기 허락 창이 안 뜬다),
///   실제 주소는 형이 시스템 붙여넣기 버튼을 눌렀을 때만 받는다.
/// - 한 번 닫은 복사 내용에는 다시 띄우지 않는다 (클립보드 변경 번호로 기억).
/// - 사용하기에서 사진을 복사(공유)해 두었으면, 돌아왔을 때의 주소는 사진사 링크가 아니라
///   방금 올린 게시물 링크일 가능성이 크다. 그때는 "이 사진에 링크 기록하기" 로 띄운다 (PendingPost).
struct ClipboardBanner: ViewModifier {
    @Environment(\.scenePhase) private var phase
    @EnvironmentObject private var store: CatalogStore
    @State private var shown = false
    /// 띠가 게시물 링크 기록용인가
    @State private var posting = false
    @State private var importing: String?
    @AppStorage("fff.clip.dismissed") private var dismissedCount = -1

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .top, spacing: 0) {
                if shown { banner.transition(.move(edge: .top).combined(with: .opacity)) }
            }
            .animation(.snappy(duration: 0.25), value: shown)
            .onAppear { check() }
            .onChange(of: phase) { _, now in if now == .active { check() } }
            .onReceive(NotificationCenter.default.publisher(for: UIPasteboard.changedNotification)) { _ in check() }
            .fullScreenCover(item: Binding(get: { importing.map(Pending.init) }, set: { importing = $0?.link })) { p in
                LinkImportView(initialLink: p.link)
            }
    }

    private struct Pending: Identifiable {
        let link: String
        var id: String { link }
    }

    private var banner: some View {
        HStack(spacing: 12) {
            Image(systemName: posting ? "checkmark.circle" : "link.badge.plus")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(posting ? Color.green : Tone.blue)
            VStack(alignment: .leading, spacing: 1) {
                Text(posting ? "방금 올린 게시물 링크인가요?" : "복사한 링크가 있어요")
                    .font(.system(size: 15, weight: .bold)).foregroundStyle(Tone.g900)
                Text(posting ? "붙여넣으면 복사했던 사진에 기록할게요" : "사진사 링크라면 바로 사진을 가져올게요")
                    .font(.system(size: 12)).foregroundStyle(Tone.g600)
            }
            Spacer(minLength: 4)
            // 시스템 붙여넣기 버튼 — 눌렀을 때만 주소를 받고, 허락 창도 뜨지 않는다
            PasteButton(payloadType: String.self) { texts in
                guard let text = texts.first else { return }
                Task { @MainActor in take(text) }
            }
            .labelStyle(.titleOnly)
            .buttonBorderShape(.capsule)
            .tint(Tone.blue)
            Button {
                dismissedCount = UIPasteboard.general.changeCount
                shown = false
            } label: {
                Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Tone.g600)
                    .frame(width: 32, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("닫기")
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.vertical, 6)
        .background(Tone.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        .padding(.horizontal, 12)
        .padding(.top, 4)
    }

    private func check() {
        let board = UIPasteboard.general
        guard board.changeCount != dismissedCount, board.hasStrings || board.hasURLs else {
            shown = false
            return
        }
        board.detectPatterns(for: [.probableWebURL]) { result in
            let found = (try? result.get())?.contains(.probableWebURL) ?? false
            Task { @MainActor in
                posting = PendingPost.current(store) != nil
                shown = found && importing == nil
            }
        }
    }

    private func take(_ text: String) {
        dismissedCount = UIPasteboard.general.changeCount
        shown = false
        let url = LinkSources.firstURL(in: text)
        // 사진사 공유 링크가 아니면 방금 올린 게시물 링크로 기록한다
        if posting, let url, !LinkSources.looksSupported(url) {
            if PendingPost.record(url.absoluteString, store: store) {
                let ch = channelOf(url.absoluteString)
                toast(ch == "etc" ? "✓ 게시물 링크를 기록했어요" : "✓ \(channelName(ch)) 링크를 기록했어요")
            }
            return
        }
        guard let url, LinkSources.looksSupported(url) else {
            toast("구글 드라이브·네이버 마이박스·아마존 사진 링크만 가져올 수 있어요")
            return
        }
        importing = url.absoluteString
    }
}

extension LinkSources {
    /// 주소 모양만 보고 가져올 수 있을 법한지 (실제로 읽어 보는 건 가져오기 화면이 한다)
    static func looksSupported(_ url: URL) -> Bool {
        let host = url.host?.lowercased() ?? ""
        return host == "naver.me" || host.hasSuffix(".naver.me") || host.hasSuffix("mybox.naver.com")
            || host == "drive.google.com" || host == "docs.google.com"
            || (host.contains("amazon.") && url.path.contains("/share/"))
    }
}
