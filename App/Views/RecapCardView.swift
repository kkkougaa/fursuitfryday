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
    private var layout: RecapLayout { RecapLayout(rawValue: recap.layout ?? "") ?? .basic }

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
                VStack(alignment: .leading, spacing: 8) {
                    Text("카드 모양").font(.system(size: 13, weight: .bold)).foregroundStyle(Tone.g700)
                    Segmented(items: RecapLayout.allCases.map { SegItem(value: $0, title: $0.title) },
                              selection: Binding(get: { layout }, set: { v in store.updateRecap(year) { $0.layout = v.rawValue } }))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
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
                         hiddenStats: Set(recap.hiddenStats ?? []), font: fontChoice, layout: layout, heroMonth: hero?.1?.month)
    }

    private func loadImages() async {
        loading = true
        let slots = RecapPlan.slots(store, library, year: year)
        let hero = RecapPlan.hero(store, library, year: year, slots: slots)
        if let a = hero?.0 { heroImage = await Self.image(a, px: 1200) }
        for s in slots where !s.hidden {
            if let a = s.asset { tiles[s.month] = await Self.image(a, px: 640) }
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

/// 올리기용 결산 카드 (1080×1350). 모양 네 가지, 모두 12달을 4장씩 3줄로.
struct RecapCard: View {
    static let size = CGSize(width: 1080, height: 1350)
    /// 가로 여백 72 · 칸 222 × 4 + 사이 16 × 3 = 936
    private static let side: CGFloat = 72
    private static let tileW: CGFloat = 222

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
    var layout: RecapLayout = .basic
    /// 올해의 한 장이 나온 달 (사진 크게 모양에서 표시)
    var heroMonth: Int?

    private func f(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { RecapFont.font(size, weight, font) }

    private var bgUI: UIColor { dark ? UIColor(hex: 0x0F1012) : UIColor(hex: 0xFAFAF8) }
    private var bg: Color { Color(uiColor: bgUI) }
    private var ink: Color { dark ? Color(uiColor: UIColor(hex: 0xF3F3F1)) : Color(uiColor: UIColor(hex: 0x111214)) }
    private var muted: Color { dark ? Color(uiColor: UIColor(hex: 0x8D9097)) : Color(uiColor: UIColor(hex: 0x6B6E74)) }
    private var faint: Color { dark ? Color(uiColor: UIColor(hex: 0x6E7178)) : Color(uiColor: UIColor(hex: 0x7A7D83)) }
    private var rule: Color { dark ? Color(uiColor: UIColor(hex: 0x2A2D33)) : Color(uiColor: UIColor(hex: 0xE4E2DD)) }
    private var tileFill: Color { dark ? Color(uiColor: UIColor(hex: 0x24272C)) : Color(uiColor: UIColor(hex: 0xE6E6E3)) }

    private var columns: [GridItem] { Array(repeating: GridItem(.fixed(Self.tileW), spacing: 16), count: 4) }

    var body: some View {
        Group {
            switch layout {
            case .basic: basic
            case .center: center
            case .photos: photos
            case .cover: cover
            }
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
        .foregroundStyle(ink)
        .background(bg)
        .environment(\.colorScheme, dark ? .dark : .light)
    }

    // MARK: 모양 네 가지

    /// 기본 — 올해의 한 장 → 연도와 이름 → 12달
    private var basic: some View {
        VStack(alignment: .leading, spacing: 28) {
            heroBox(height: 390)
            HStack(alignment: .bottom) {
                Text(String(year)).font(f(120, .bold)).tracking(-6).frame(height: 104, alignment: .bottom)
                Spacer()
                nameBlock(.trailing).padding(.bottom, 6)
            }
            LazyVGrid(columns: columns, alignment: .leading, spacing: 22) {
                ForEach(slots) { s in
                    VStack(alignment: .leading, spacing: 10) {
                        tile(s, height: 160)
                        twoLine(s)
                    }
                }
            }
        }
        .padding(.top, 64)
        .padding(.horizontal, Self.side)
    }

    /// 가운데 — 연도와 이름을 가운데 → 올해의 한 장 → 12달 (달은 사진 위에)
    private var center: some View {
        VStack(spacing: 30) {
            VStack(spacing: 6) {
                Text("#FursuitFryday").font(f(16, .semibold)).foregroundStyle(muted)
                Text(String(year)).font(f(112, .bold)).tracking(-5).frame(height: 100)
                HStack(spacing: 6) {
                    Text(name).font(f(19, .bold)).lineLimit(1)
                    if let handle { Text("· @\(handle)").font(f(19)).foregroundStyle(muted).lineLimit(1) }
                }
            }
            .frame(maxWidth: .infinity)
            heroBox(height: 330)
            LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
                ForEach(slots) { s in
                    VStack(alignment: .leading, spacing: 10) {
                        tile(s, height: 180).overlay(alignment: .topLeading) { monthBadge(s) }
                        label(s).frame(width: Self.tileW, height: 22, alignment: .leading)
                    }
                }
            }
        }
        .padding(.top, 60)
        .padding(.horizontal, Self.side)
    }

    /// 사진 크게 — 올해의 한 장 자리 없이 달 사진을 세로로 크게. 올해의 한 장은 그 달에 표시만.
    private var photos: some View {
        VStack(alignment: .leading, spacing: 34) {
            VStack(spacing: 28) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("올해의 퍼슈트 결산").font(f(16, .medium)).foregroundStyle(muted)
                        Text(String(year)).font(f(92, .bold)).tracking(-4).frame(height: 80, alignment: .bottom)
                    }
                    Spacer()
                    nameBlock(.trailing).padding(.bottom, 2)
                }
                Rectangle().fill(rule).frame(height: 1)
            }
            LazyVGrid(columns: columns, alignment: .leading, spacing: 24) {
                ForEach(slots) { s in
                    VStack(alignment: .leading, spacing: 10) {
                        tile(s, height: 300).overlay(alignment: .topLeading) {
                            if isHero(s) {
                                Text("올해의 한 장").font(f(13, .semibold)).foregroundStyle(Color(uiColor: UIColor(hex: 0x111214)))
                                    .padding(.horizontal, 10).frame(height: 28)
                                    .background(Color.white, in: Capsule())
                                    .padding(10)
                            }
                        }
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(s.month)월").font(f(15, .bold))
                            label(s, size: 15, color: muted)
                        }
                        .frame(width: Self.tileW, height: 22, alignment: .leading)
                    }
                }
            }
        }
        .padding(.top, 68)
        .padding(.horizontal, Self.side)
    }

    /// 꽉 차게 — 올해의 한 장이 카드 위를 가장자리까지 채우고, 그 위에 연도와 이름
    private var cover: some View {
        VStack(spacing: 36) {
            ZStack(alignment: .bottom) {
                tileFill
                if let hero { Image(uiImage: hero).resizable().scaledToFill() }
                LinearGradient(stops: [.init(color: bg.opacity(0), location: 0.45),
                                       .init(color: bg.opacity(0.9), location: 0.85),
                                       .init(color: bg, location: 1)],
                               startPoint: .top, endPoint: .bottom)
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        if let heroCaption {
                            Text("올해의 한 장 · \(heroCaption)").font(f(16, .medium)).foregroundStyle(muted).lineLimit(1)
                        }
                        Text(String(year)).font(f(124, .bold)).tracking(-6).frame(height: 106, alignment: .bottom)
                    }
                    Spacer()
                    nameBlock(.trailing).padding(.bottom, 6)
                }
                .padding(.horizontal, Self.side)
                .padding(.bottom, 26)
            }
            .frame(width: Self.size.width, height: 560)
            .clipped()
            LazyVGrid(columns: columns, alignment: .leading, spacing: 22) {
                ForEach(slots) { s in
                    VStack(alignment: .leading, spacing: 10) {
                        tile(s, height: 170)
                        twoLine(s)
                    }
                }
            }
            .padding(.horizontal, Self.side)
        }
    }

    // MARK: 조각

    private func isHero(_ s: RecapSlot) -> Bool {
        hero != nil && !s.hidden && s.kind != .empty && s.month == heroMonth
    }

    private func nameBlock(_ align: HorizontalAlignment) -> some View {
        VStack(alignment: align, spacing: 4) {
            Text(name).font(f(28, .bold)).tracking(-0.5).lineLimit(1)
            if let handle { Text("@\(handle)").font(f(16)).foregroundStyle(muted).lineLimit(1) }
        }
    }

    private func heroBox(height: CGFloat) -> some View {
        ZStack(alignment: .bottomLeading) {
            tileFill
            if let hero { Image(uiImage: hero).resizable().scaledToFill() }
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
        .frame(width: 936, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    @ViewBuilder
    private func tile(_ s: RecapSlot, height: CGFloat) -> some View {
        ZStack {
            if s.kind == .empty {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(rule, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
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
        .frame(width: Self.tileW, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func monthBadge(_ s: RecapSlot) -> some View {
        Text("\(s.month)월").font(f(13, .bold)).foregroundStyle(.white)
            .padding(.horizontal, 9).frame(height: 26)
            .background(Color.black.opacity(0.5), in: Capsule())
            .padding(10)
    }

    private func twoLine(_ s: RecapSlot) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("\(s.month)월").font(f(13, .semibold)).foregroundStyle(muted)
            label(s)
        }
        .frame(width: Self.tileW, height: 40, alignment: .topLeading)
    }

    @ViewBuilder
    private func label(_ s: RecapSlot, size: CGFloat = 16, color: Color? = nil) -> some View {
        if s.kind == .empty {
            Text("쉬어 간 달").font(f(size, .medium)).foregroundStyle(faint)
        } else if s.hidden {
            Text("비공개").font(f(size, .medium)).foregroundStyle(faint)
        } else if logo, let data = s.event?.logo, let img = UIImage(data: data) {
            Image(uiImage: img).resizable().scaledToFit().frame(maxWidth: 90, maxHeight: 20, alignment: .leading)
        } else {
            Text(s.title).font(f(size, .medium)).foregroundStyle(color ?? ink).lineLimit(1)
        }
    }
}
