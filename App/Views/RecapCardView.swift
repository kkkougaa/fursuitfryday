import Photos
import SwiftUI

/// 결산 카드 미리보기 + 사진으로 저장 / 공유. 카드는 1080×1350 한 장으로 그린다.
struct RecapCardView: View {
    let year: Int

    @EnvironmentObject private var library: PhotoLibrary
    @EnvironmentObject private var store: CatalogStore
    @State private var tiles: [Int: UIImage] = [:]
    @State private var heroImage: UIImage?
    @State private var loading = true
    @State private var busy = false
    @State private var pickingFont = false
    @AppStorage("fff.recap.font") private var fontRaw = RecapFont.Choice.system.rawValue

    private var fontChoice: RecapFont.Choice {
        let c = RecapFont.Choice(rawValue: fontRaw) ?? .system
        return c == .custom && RecapFont.customName == nil ? .system : c
    }

    private var recap: Recap { store.catalog.recaps?[String(year)] ?? Recap() }

    var body: some View {
        let card = makeCard()
        ScrollView {
            VStack(spacing: 16) {
                GeometryReader { geo in
                    let w = geo.size.width
                    card
                        .frame(width: RecapCard.size.width, height: RecapCard.size.height)
                        .scaleEffect(w / RecapCard.size.width, anchor: .topLeading)
                        .frame(width: w, height: w * RecapCard.size.height / RecapCard.size.width, alignment: .topLeading)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay {
                            if loading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
                        }
                }
                .aspectRatio(RecapCard.size.width / RecapCard.size.height, contentMode: .fit)
                .shadow(color: .black.opacity(0.12), radius: 16, y: 6)

                HStack(spacing: 8) {
                    Segmented(items: [SegItem(value: false, title: "행사 이름"), SegItem(value: true, title: "로고")],
                              selection: Binding(get: { recap.logo ?? false }, set: { v in store.updateRecap(year) { $0.logo = v } }))
                    Segmented(items: [SegItem(value: false, title: "밝게"), SegItem(value: true, title: "어둡게")],
                              selection: Binding(get: { recap.dark ?? false }, set: { v in store.updateRecap(year) { $0.dark = v } }))
                }
                Text("로고가 없는 행사는 이름으로 들어가요. 로고는 일정 › 행사에서 넣을 수 있어요.")
                    .font(.system(size: 12)).foregroundStyle(Tone.g600)
                    .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 8) {
                    Text("글꼴").font(.system(size: 13, weight: .bold)).foregroundStyle(Tone.g700)
                    Segmented(items: [SegItem(value: RecapFont.Choice.system, title: "기본"),
                                      SegItem(value: RecapFont.Choice.pretendard, title: "프리텐다드"),
                                      SegItem(value: RecapFont.Choice.custom, title: RecapFont.customName == nil ? "내 글꼴 넣기" : "내 글꼴")],
                              selection: Binding(get: { fontChoice }, set: { c in
                                  if c == .custom, RecapFont.customName == nil { pickingFont = true } else { fontRaw = c.rawValue }
                              }))
                    if fontChoice == .custom, let n = RecapFont.customName {
                        HStack {
                            Text(n).font(.system(size: 13)).foregroundStyle(Tone.g600).lineLimit(1)
                            Spacer()
                            Button("다른 파일로 바꾸기") { pickingFont = true }.font(.system(size: 13, weight: .bold))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 8) {
                    Text("아래 숫자").font(.system(size: 13, weight: .bold)).foregroundStyle(Tone.g700)
                    HStack(spacing: 8) {
                        statChip("events", "다녀온 행사")
                        statChip("photos", "받은 사진")
                        statChip("posted", "올린 사진")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    Button("사진으로 저장") { save(card) }.buttonStyle(FillButtonStyle()).disabled(busy || loading)
                    Button("공유하기") { share(card) }.buttonStyle(PrimaryButtonStyle()).disabled(busy || loading)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .background(Tone.bg)
        .navigationTitle("\(String(year)) 결산 카드")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: year) {
            RecapFont.prepare()
            await loadImages()
        }
        .fileImporter(isPresented: $pickingFont, allowedContentTypes: RecapFont.types) { result in
            guard case .success(let url) = result else { return }
            do {
                let name = try RecapFont.importFont(url)
                fontRaw = RecapFont.Choice.custom.rawValue
                toast("\(name) 글꼴을 넣었어요")
            } catch {
                toast("글꼴 파일을 읽지 못했어요 (.ttf · .otf)")
            }
        }
    }

    private func statChip(_ key: String, _ title: String) -> some View {
        let hidden = (recap.hiddenStats ?? []).contains(key)
        return Chip(title: title, on: !hidden) {
            store.updateRecap(year) { r in
                var set = Set(r.hiddenStats ?? [])
                if set.contains(key) { set.remove(key) } else { set.insert(key) }
                r.hiddenStats = set.isEmpty ? nil : Array(set).sorted()
            }
        }
    }

    private func makeCard() -> RecapCard {
        let slots = RecapPlan.slots(store, library, year: year)
        let hero = RecapPlan.hero(store, library, year: year, slots: slots)
        let me = store.catalog.me
        let suits = store.activeSuits
        let name = suits.count == 1 ? suits[0].name : (me.nick.isEmpty ? "#FursuitFryday" : me.nick)
        let handle = (suits.count == 1 ? suits[0].x : nil) ?? me.x
        let stats = RecapPlan.stats(store, library, year: year)
        var caption: String?
        if let s = hero?.1, s.kind != .empty {
            caption = "\(s.month)월 · \(s.title)"
        }
        return RecapCard(year: year, name: name, handle: handle, hero: heroImage, heroCaption: caption,
                         slots: slots, tiles: tiles, logo: recap.logo ?? false, dark: recap.dark ?? false, stats: stats,
                         hiddenStats: Set(recap.hiddenStats ?? []), font: fontChoice)
    }

    private func loadImages() async {
        loading = true
        let slots = RecapPlan.slots(store, library, year: year)
        let hero = RecapPlan.hero(store, library, year: year, slots: slots)
        if let a = hero?.0 { heroImage = await Self.image(a, px: 1100) }
        for s in slots where !s.hidden {
            if let a = s.asset { tiles[s.month] = await Self.image(a, px: 400) }
        }
        loading = false
    }

    /// 한 번만 돌아오는 고화질 요청 (iCloud 에만 있으면 내려받는다)
    static func image(_ asset: PHAsset, px: CGFloat) async -> UIImage? {
        await withCheckedContinuation { (c: CheckedContinuation<UIImage?, Never>) in
            let o = PHImageRequestOptions()
            o.deliveryMode = .highQualityFormat
            o.resizeMode = .exact
            o.isNetworkAccessAllowed = true
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: px, height: px),
                                                  contentMode: .aspectFill, options: o) { image, _ in
                c.resume(returning: image)
            }
        }
    }

    private func render(_ card: RecapCard) -> UIImage? {
        let r = ImageRenderer(content: card.frame(width: RecapCard.size.width, height: RecapCard.size.height))
        r.scale = 1
        r.proposedSize = ProposedViewSize(RecapCard.size)
        return r.uiImage
    }

    private func save(_ card: RecapCard) {
        guard let image = render(card) else { toast("카드를 그리지 못했어요"); return }
        busy = true
        PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAsset(from: image)
        } completionHandler: { ok, _ in
            Task { @MainActor in
                busy = false
                toast(ok ? "사진첩에 저장했어요" : "저장하지 못했어요")
            }
        }
    }

    private func share(_ card: RecapCard) {
        guard let image = render(card) else { toast("카드를 그리지 못했어요"); return }
        Share.present([image]) { _ in }
    }
}

/// 올리기용 결산 카드 (1080×1350). 캔버스 시안과 같은 구성:
/// 머리줄 → 올해의 한 장 → 2026 + 이름 → 12달 (6×2) → 숫자 세 개.
struct RecapCard: View {
    static let size = CGSize(width: 1080, height: 1350)

    let year: Int
    let name: String
    let handle: String?
    let hero: UIImage?
    let heroCaption: String?
    let slots: [RecapSlot]
    let tiles: [Int: UIImage]
    let logo: Bool
    let dark: Bool
    let stats: RecapPlan.Stats
    var hiddenStats: Set<String> = []
    var font: RecapFont.Choice = .system

    private func f(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { RecapFont.font(size, weight, font) }

    private var bg: Color { dark ? Color(uiColor: UIColor(hex: 0x0F1012)) : Color(uiColor: UIColor(hex: 0xFAFAF8)) }
    private var ink: Color { dark ? Color(uiColor: UIColor(hex: 0xF3F3F1)) : Color(uiColor: UIColor(hex: 0x111214)) }
    private var muted: Color { dark ? Color(uiColor: UIColor(hex: 0x8D9097)) : Color(uiColor: UIColor(hex: 0x6B6E74)) }
    private var rule: Color { dark ? Color(uiColor: UIColor(hex: 0x26282D)) : Color(uiColor: UIColor(hex: 0xE4E2DD)) }
    private var tileFill: Color { dark ? Color(uiColor: UIColor(hex: 0x24272C)) : Color(uiColor: UIColor(hex: 0xE6E6E3)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 32) {
            ZStack(alignment: .bottomLeading) {
                tileFill
                if let hero {
                    Image(uiImage: hero).resizable().scaledToFill()
                }
                if let heroCaption {
                    HStack(spacing: 10) {
                        Text("올해의 한 장").font(f(14, .semibold)).foregroundStyle(ink)
                        Rectangle().fill(rule).frame(width: 1, height: 14)
                        Text(heroCaption).font(f(14)).foregroundStyle(muted).lineLimit(1)
                    }
                    .padding(.horizontal, 18)
                    .frame(height: 44)
                    .background(bg, in: Capsule())
                    .padding(24)
                }
            }
            .frame(width: 936, height: 404)
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))

            HStack(alignment: .bottom) {
                Text(String(year)).font(f(120, .bold)).tracking(-6).frame(height: 104, alignment: .bottom)
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text(name).font(f(30, .bold)).tracking(-0.5).lineLimit(1)
                    if let handle { Text("@\(handle)").font(f(16)).foregroundStyle(muted) }
                }
                .padding(.bottom, 6)
            }

            LazyVGrid(columns: Array(repeating: GridItem(.fixed(146), spacing: 12), count: 6), alignment: .leading, spacing: 22) {
                ForEach(slots) { s in tile(s) }
            }

            Spacer(minLength: 0)

            let shown = [("events", stats.events, "다녀온 행사"), ("photos", stats.photos, "받은 사진"), ("posted", stats.posted, "올린 사진")]
                .filter { !hiddenStats.contains($0.0) }
            if !shown.isEmpty {
                VStack(spacing: 0) {
                    Rectangle().fill(rule).frame(height: 1)
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(shown, id: \.0) { item in
                            number(item.1, item.2).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.top, 28)
                }
            }
        }
        .padding(.top, 68)
        .padding(.horizontal, 72)
        .padding(.bottom, 64)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
        .foregroundStyle(ink)
        .background(bg)
        .environment(\.colorScheme, dark ? .dark : .light)
    }

    @ViewBuilder
    private func tile(_ s: RecapSlot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                if s.kind == .empty {
                    RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(rule, lineWidth: 1.5)
                } else if s.hidden {
                    tileFill
                    Image(systemName: "lock").font(.system(size: 22, weight: .light)).foregroundStyle(muted)
                } else if let img = tiles[s.month] {
                    tileFill
                    Image(uiImage: img).resizable().scaledToFill()
                } else {
                    tileFill
                }
            }
            .frame(width: 146, height: 146)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text("\(s.month)월").font(f(13, .semibold)).foregroundStyle(muted)
                label(s)
            }
            .frame(width: 146, height: 38, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private func label(_ s: RecapSlot) -> some View {
        if s.kind == .empty {
            Text("쉬어 간 달").font(f(14, .medium)).foregroundStyle(muted)
        } else if s.hidden {
            Text("비공개").font(f(14, .medium)).foregroundStyle(muted)
        } else if logo, let data = s.event?.logo, let img = UIImage(data: data) {
            Image(uiImage: img).resizable().scaledToFit().frame(maxWidth: 80, maxHeight: 20, alignment: .leading)
        } else {
            Text(s.title).font(f(14, .medium)).lineLimit(1)
        }
    }

    private func number(_ n: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(n)").font(f(52, .bold)).tracking(-2)
            Text(label).font(f(15)).foregroundStyle(muted)
        }
    }
}
