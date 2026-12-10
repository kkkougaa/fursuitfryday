import SwiftUI

/// 링크에서 가져오기 — 링크 붙여넣기 → 골라서 → 앨범에 저장 + 사진사·행사 기록.
/// 사진 탭 오른쪽 위와 설정 두 곳에서 연다. 받는 것은 링크 문자열 하나뿐이라, 나중에 공유 시트로 들어와도 이 화면을 쓴다.
struct LinkImportView: View {
    var initialLink = ""

    @EnvironmentObject private var library: PhotoLibrary
    @EnvironmentObject private var store: CatalogStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @StateObject private var importer = LinkImporter()
    @State private var link = ""
    @State private var addingShooter = false
    @State private var big: RemoteItem?

    var body: some View {
        NavigationStack {
            Group {
                switch importer.phase {
                case .idle, .failed: entry
                case .reading: ProgressView("링크 읽는 중…").frame(maxWidth: .infinity, maxHeight: .infinity)
                case .choosing, .saving, .finished: chooser
                }
            }
            .background(Tone.bg)
            .navigationTitle("링크에서 가져오기")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("닫기") {
                        importer.cancel()
                        dismiss()
                    }
                }
            }
        }
        // 전체 화면으로 뜨므로 바닥 화면의 알림이 가려진다 — 여기에도 붙인다
        .modifier(ToastHost())
        .interactiveDismissDisabled(isSaving)
        .onAppear {
            if link.isEmpty, !initialLink.isEmpty {
                link = initialLink
                importer.open(initialLink, store: store)
            }
        }
        .onDisappear { importer.cancel() }
        .namePrompt("새 사진사", placeholder: "이름 또는 @아이디", isPresented: $addingShooter) { name in
            if let id = store.addShooter(name, x: name.hasPrefix("@") ? name : nil) { importer.shooterId = id }
        }
        .sheet(item: $big) { item in
            BigPreview(image: importer.thumbs[item.id], name: item.name).presentationDetents([.large])
        }
    }

    private var isSaving: Bool { if case .saving = importer.phase { return true } else { return false } }

    // MARK: 입력

    private var entry: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("사진사에게 받은 공유 링크를 붙여넣어 주세요.\n구글 드라이브 · 네이버 마이박스 · 아마존 사진")
                    .font(.system(size: 14)).foregroundStyle(Tone.g600)
                TextField("https://…", text: $link, axis: .vertical)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .font(.system(size: 15))
                    .padding(14)
                    .background(Tone.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                HStack(spacing: 10) {
                    // 몰래 클립보드를 읽으면 iOS 가 매번 허락을 묻는다 — 붙여넣기 버튼은 묻지 않는다
                    PasteButton(payloadType: String.self) { strings in
                        guard let text = strings.first else { return }
                        link = text
                        importer.open(text, store: store)
                    }
                    .buttonBorderShape(.roundedRectangle(radius: 16))
                    .labelStyle(.titleAndIcon)
                    Button("불러오기") { importer.open(link, store: store) }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if case .failed(let why) = importer.phase {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(why).font(.system(size: 14, weight: .semibold)).foregroundStyle(Tone.amberText)
                        if let url = LinkSources.firstURL(in: link), url.scheme?.hasPrefix("http") == true {
                            Button("브라우저에서 열기") { openURL(url) }.buttonStyle(FillButtonStyle())
                            Text("브라우저에서 받아 파일 앱에 저장했다면, 설정 › 파일에서 사진 가져오기로 넣을 수 있어요.")
                                .font(.system(size: 13)).foregroundStyle(Tone.g600)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Tone.amberFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            .padding(20)
        }
    }

    // MARK: 고르기

    private var chooser: some View {
        let listing = importer.listing
        let total = importer.items.count
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(listing?.title ?? "").font(.system(size: 20, weight: .bold)).foregroundStyle(Tone.g900)
                    Text("\(total)장 · \(listing?.providerName ?? "")" + (listing?.ownerName.map { " · \($0) 님이 공유" } ?? ""))
                        .font(.system(size: 13)).foregroundStyle(Tone.g600)
                }
                pickers
                if !importer.named.isEmpty {
                    section("📁 내 이름이 적힌 폴더", count: importer.named.count, ids: importer.named) {
                        Button("이것만 고르기") { importer.pickNamed() }.font(.system(size: 14, weight: .bold))
                    }
                }
                if importer.noExemplars {
                    Text("내 퍼슈트를 몇 장 태그해 두면, 여기서 내 퍼슈트 사진을 먼저 보여 줄게요. 지금은 닮은 순으로 세웠어요.")
                        .font(.system(size: 13)).foregroundStyle(Tone.g600)
                } else if !importer.mine.isEmpty {
                    section("✨ 내 퍼슈트로 보여요", count: importer.mine.count, ids: importer.mine) {
                        Button("이것만 고르기") { importer.pickMine() }.font(.system(size: 14, weight: .bold))
                    }
                }
                section(importer.mine.isEmpty && importer.named.isEmpty ? "사진" : "나머지", count: importer.rest.count, ids: importer.rest) {
                    if importer.analyzed < total {
                        Text("분석 중 \(importer.analyzed) / \(total)").font(.system(size: 12)).foregroundStyle(Tone.g600)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
    }

    private var pickers: some View {
        let shooters = store.catalog.shooters.filter { !$0.unknown }
        let events = store.catalog.events.sorted { ($0.date ?? "") > ($1.date ?? "") }
        return VStack(spacing: 8) {
            pickRow("사진사", value: store.shooter(importer.shooterId)?.name) {
                Button {
                    addingShooter = true
                } label: { Label(importer.listing?.ownerName.map { "새 사진사 (\($0))" } ?? "새 사진사", systemImage: "plus") }
                Button("정하지 않기") { importer.shooterId = nil }
                ForEach(shooters) { s in Button(s.name) { importer.shooterId = s.id } }
            }
            pickRow("행사", value: store.event(importer.eventId)?.name) {
                Button("정하지 않기") { importer.eventId = nil }
                ForEach(events) { e in Button(e.name) { importer.eventId = e.id } }
            }
        }
        .disabled(isSaving)
    }

    private func pickRow<Items: View>(_ title: String, value: String?, @ViewBuilder items: () -> Items) -> some View {
        Menu(content: items) {
            HStack {
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Tone.g700)
                Spacer()
                Text(value ?? "고르기").font(.system(size: 15, weight: .bold)).foregroundStyle(value == nil ? Tone.g600 : Tone.blue)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .bold)).foregroundStyle(Tone.g600)
            }
            .padding(.horizontal, 14)
            .frame(height: 48)
            .background(Tone.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private func section<Trailing: View>(_ title: String, count: Int, ids: [String], @ViewBuilder trailing: () -> Trailing) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(title) · \(count)장").font(.system(size: 15, weight: .bold)).foregroundStyle(Tone.g900)
                Spacer()
                trailing()
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 3), spacing: 3) {
                ForEach(ids, id: \.self) { id in cell(id) }
            }
            .padding(.horizontal, -8)
        }
    }

    private func cell(_ id: String) -> some View {
        let on = importer.picked.contains(id)
        let done = importer.already.contains(id)
        let item = importer.item(id)
        return Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image = importer.thumbs[id] {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Tone.fill
                }
            }
            .clipped()
            .opacity(done && !on ? 0.4 : 1)
            .overlay(alignment: .topTrailing) { SelectMark(on: on).padding(6) }
            .overlay(alignment: .bottomLeading) {
                HStack(spacing: 4) {
                    if done { Pill(text: "받음", color: "gray") }
                    if item?.isVideo == true { Image(systemName: "video.fill").font(.system(size: 11)).foregroundStyle(.white) }
                }
                .padding(6)
            }
            .contentShape(Rectangle())
            .onTapGesture { if !isSaving { importer.toggle(id) } }
            .onLongPressGesture { big = item }
            .accessibilityLabel(item?.name ?? "")
            .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: 아래 막대

    @ViewBuilder
    private var bottomBar: some View {
        VStack(spacing: 10) {
            switch importer.phase {
            case .saving(let done, let total):
                ProgressView(value: Double(done), total: Double(max(total, 1)))
                Text("\(done) / \(total)장 · 다 받을 때까지 앱을 열어 두세요").font(.system(size: 13)).foregroundStyle(Tone.g600)
                Button("그만 받기") { importer.cancel() }.buttonStyle(FillButtonStyle())
            case .finished(let saved, let failed):
                Text("\(saved)장을 \"\(library.sourceTitle)\" 앨범에 넣었어요" + (store.shooter(importer.shooterId).map { " · 사진사 \($0.name)" } ?? "")
                     + (failed > 0 ? " · \(failed)장은 받지 못했어요" : ""))
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(Tone.g800).multilineTextAlignment(.center)
                HStack(spacing: 10) {
                    if failed > 0 {
                        Button("다시 시도") { importer.save(library: library, store: store) }.buttonStyle(FillButtonStyle())
                    }
                    Button("더 고르기") { importer.phase = .choosing }.buttonStyle(FillButtonStyle())
                    Button("완료") { dismiss() }.buttonStyle(PrimaryButtonStyle())
                }
            default:
                HStack(spacing: 12) {
                    Toggle("전부 받기", isOn: Binding(get: { importer.allPicked }, set: { importer.allPicked = $0 }))
                        .font(.system(size: 15, weight: .semibold))
                        .tint(Tone.green)
                        .fixedSize()
                    Button(saveTitle) { importer.save(library: library, store: store) }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(importer.picked.isEmpty)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
    }

    private var saveTitle: String {
        let n = importer.picked.count
        guard n > 0 else { return "사진을 골라 주세요" }
        return "\(n)장 저장" + (importer.pickedBytes.map { " · 약 \(LinkImporter.size($0))" } ?? "")
    }
}

/// 길게 눌러 크게 보기 (미리보기 화질)
private struct BigPreview: View {
    let image: UIImage?
    let name: String

    var body: some View {
        VStack(spacing: 12) {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                ProgressView()
            }
            Text(name).font(.system(size: 13)).foregroundStyle(Tone.g600)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Tone.bg)
        .presentationDragIndicator(.visible)
    }
}
