import Photos
import PhotosUI
import SwiftUI

/// 화면 여기저기서 바꾸는 겉모습 상태
@MainActor
final class Chrome: ObservableObject {
    static let shared = Chrome()
    /// 아래에 선택 패널이 떠 있는 동안 + 버튼과 탭 막대 흐림을 숨긴다
    @Published var hideAdd = false
    /// + 버튼이 펼쳐졌는지
    @Published var addOpen = false
    @Published var picking = false
    @Published var linking = false
    @Published var adding = false
}

/// + 버튼이 여는 화면들(사진 고르기·링크·방금 넣은 사진). 탭 전체(TabView)에 한 번 붙인다.
/// 버튼 자체는 탭 안쪽에 붙인다(tabChrome) — TabView 위에 덮은 뷰는 눌림이 뒤로 새기 때문.
struct AddButton: ViewModifier {
    @EnvironmentObject private var library: PhotoLibrary
    @ObservedObject private var chrome = Chrome.shared
    @State private var items: [PhotosPickerItem] = []
    @State private var added: AddedPhotos?

    struct AddedPhotos: Identifiable {
        let id = UUID()
        let ids: [String]
    }

    func body(content: Content) -> some View {
        content
            .photosPicker(isPresented: $chrome.picking, selection: $items, matching: .any(of: [.images, .videos]),
                          preferredItemEncoding: .current, photoLibrary: .shared())
            .onChange(of: items) { _, picked in
                guard !picked.isEmpty else { return }
                items = []
                put(picked)
            }
            .fullScreenCover(isPresented: $chrome.linking) { LinkImportView() }
            .sheet(item: $added) { batch in
                NavigationStack {
                    PhotosView(filter: PhotoFilter(selecting: true, only: batch.ids))
                        .routes()
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                Button("닫기") { added = nil }
                            }
                        }
                }
            }
    }

    /// 고른 사진을 내 앨범에 넣고, 이어서 행사·사진사를 고르는 화면을 연다
    private func put(_ picked: [PhotosPickerItem]) {
        let ids = picked.compactMap(\.itemIdentifier)
        guard !ids.isEmpty else {
            toast("사진을 넣으려면 사진 접근을 ‘전체 접근’으로 바꿔 주세요")
            return
        }
        chrome.adding = true
        Task {
            do {
                let done = try await library.addToAlbum(ids)
                library.reload()
                if done.isEmpty {
                    toast("앨범에 넣지 못했어요")
                } else {
                    toast("\(done.count)장을 \"\(library.sourceTitle)\" 앨범에 넣었어요")
                    added = AddedPhotos(ids: done)
                }
            } catch {
                toast((error as? PhotoLibrary.AlbumError)?.text ?? "앨범에 넣지 못했어요")
            }
            chrome.adding = false
        }
    }
}

extension View {
    /// 탭 하나의 안쪽에 붙는 것들: 탭 막대 뒤 흐림, + 버튼과 펼쳤을 때의 어두운 막
    func tabChrome() -> some View { modifier(TabChrome()) }
}

private struct TabChrome: ViewModifier {
    @ObservedObject private var chrome = Chrome.shared

    func body(content: Content) -> some View {
        content
            .overlay { haze }
            .overlay {
                if chrome.addOpen {
                    Color.black.opacity(0.28)
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture { chrome.addOpen = false }
                        .transition(.opacity)
                }
            }
            // 탭 안쪽의 아래 여백은 탭 막대 위까지라, 여기 붙이면 막대 바로 위에 뜬다
            .overlay(alignment: .bottomTrailing) {
                if !chrome.hideAdd { fab.transition(.scale.combined(with: .opacity)) }
            }
            .animation(.spring(duration: 0.35, bounce: 0.3), value: chrome.addOpen)
            .animation(.snappy(duration: 0.2), value: chrome.hideAdd)
    }

    private var fab: some View {
        VStack(alignment: .trailing, spacing: 14) {
            if chrome.addOpen {
                action("링크에서 추가", "link", delay: 0.05) {
                    chrome.addOpen = false
                    chrome.linking = true
                }
                action("개별 사진 추가", "photo.on.rectangle.angled", delay: 0) {
                    chrome.addOpen = false
                    chrome.picking = true
                }
            }
            Button {
                chrome.addOpen.toggle()
            } label: {
                ZStack {
                    if chrome.adding {
                        ProgressView().tint(Tone.onBlue)
                    } else {
                        Image(systemName: "plus")
                            .font(.system(size: 22, weight: .bold))
                            .rotationEffect(.degrees(chrome.addOpen ? 45 : 0))
                    }
                }
                .foregroundStyle(Tone.onBlue)
                .frame(width: 56, height: 56)
                .background(Tone.blue, in: Circle())
                .contentShape(Circle())
                .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
            }
            .buttonStyle(.plain)
            .disabled(chrome.adding)
            .sensoryFeedback(.impact(weight: .light), trigger: chrome.addOpen)
            .accessibilityLabel(chrome.addOpen ? "닫기" : "사진 추가")
        }
        .padding(.trailing, 18)
        .padding(.bottom, 14)
    }

    private func action(_ title: String, _ icon: String, delay: Double, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 10) {
                Text(title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Tone.g900)
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .background(Tone.card, in: Capsule())
                    .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Tone.onBlue)
                    .frame(width: 48, height: 48)
                    .background(Tone.blue, in: Circle())
                    .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
            }
            .padding(.trailing, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .transition(.asymmetric(
            insertion: .scale(scale: 0.3, anchor: .bottomTrailing).combined(with: .opacity)
                .combined(with: .offset(y: 30)).animation(.spring(duration: 0.4, bounce: 0.35).delay(delay)),
            removal: .scale(scale: 0.5, anchor: .bottomTrailing).combined(with: .opacity)))
    }

    /// 탭 막대 뒤를 한 겹 더 흐리게. 글래스 막대 뒤로 지나가는 사진이 덜 비친다.
    @ViewBuilder
    private var haze: some View {
        if !chrome.hideAdd {
            GeometryReader { g in
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    Rectangle()
                        .fill(.regularMaterial)
                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.35),
                                                     .init(color: .black, location: 1)],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(height: g.safeAreaInsets.bottom + 26)
                }
            }
            .ignoresSafeArea(edges: .bottom)
            .allowsHitTesting(false)
        }
    }
}
