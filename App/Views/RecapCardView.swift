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
    @State private var cropping = false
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
                VStack(alignment: .leading, spacing: 8) {
                    Text("‘올해의 한 장’ 글자 자리").font(.system(size: 13, weight: .bold)).foregroundStyle(Tone.g700)
                    FlowLayout(spacing: 8) {
                        ForEach(RecapLabelPos.allCases, id: \.self) { p in
                            Chip(title: p.title, on: (RecapLabelPos(rawValue: recap.heroLabel ?? "") ?? .bottomLeading) == p) {
                                store.updateRecap(year) { $0.heroLabel = p == .bottomLeading ? nil : p.rawValue }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Toggle(isOn: Binding(get: { recap.credits ?? true }, set: { v in store.updateRecap(year) { $0.credits = v } })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("찍어 준 사람 적기").font(.system(size: 15, weight: .bold)).foregroundStyle(Tone.g900)
                        Text("사진 오른쪽 아래에 아이디로 작게 들어가요").font(.system(size: 12)).foregroundStyle(Tone.g600)
                    }
                }
                .tint(Tone.blue)
                Button { cropping = true } label: {
                    HStack {
                        Image(systemName: "crop").font(.system(size: 15, weight: .semibold))
                        Text("사진 위치 · 크롭 맞추기").font(.system(size: 15, weight: .bold))
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(Tone.g400)
                    }
                    .foregroundStyle(Tone.g900)
                    .padding(.horizontal, 14).frame(height: 50)
                    .background(Tone.fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(loading)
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
        .sheet(isPresented: $cropping) {
            RecapCropList(year: year, layout: layout, hero: heroPick, tiles: tilePicks)
                .presentationDetents([.large])
                .interactiveDismissDisabled()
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
        if let s = hero?.1, s.hidden {
            // 가린 달의 사진을 올해의 한 장으로 골랐다 — 행사 이름은 여기서도 가린다
            caption = "\(s.month)월"
        } else if let s = hero?.1, s.kind != .empty {
            caption = "\(s.month)월 · \(s.title)"
        } else if let a = hero?.0 {
            // 달마다 고른 사진이 아닌 걸 올해의 한 장으로 골랐을 때 — 찍은 달과 행사 (클로즈드면 이름 없이)
            let m = a.creationDate.map { Calendar.western.component(.month, from: $0) }
            let e = store.event(store.record(library.key(for: a)).event)
            let name = (e?.isClosed ?? true) ? nil : e?.name
            caption = [m.map { "\($0)월" }, name].compactMap { $0 }.joined(separator: " · ")
            if caption?.isEmpty == true { caption = nil }
        }
        let showCredits = recap.credits ?? true
        var credits: [Int: String] = [:]
        if showCredits {
            for slot in slots where !slot.hidden { if let a = slot.asset, let n = credit(a) { credits[slot.month] = n } }
        }
        return RecapCard(year: year, name: name, handle: handle, hero: heroImage, heroCaption: caption,
                         slots: slots, tiles: tiles, logo: recap.logo ?? false, dark: recap.dark ?? false, stats: stats,
                         hiddenStats: Set(recap.hiddenStats ?? []), font: fontChoice, layout: layout, heroMonth: hero?.1?.month,
                         crops: recap.crops ?? [:], heroId: hero?.0.localIdentifier,
                         tileIds: Dictionary(uniqueKeysWithValues: slots.compactMap { s in s.asset.map { (s.month, $0.localIdentifier) } }),
                         credits: credits, heroCredit: showCredits ? hero.flatMap { credit($0.0) } : nil,
                         labelPos: RecapLabelPos(rawValue: recap.heroLabel ?? "") ?? .bottomLeading)
    }

    /// 사진을 찍어 준 사람 — 아이디(@x)가 있으면 아이디, 없으면 이름 (모르는 사람이면 없음)
    private func credit(_ asset: PHAsset) -> String? {
        guard let s = store.shooter(store.record(library.key(for: asset)).shooter), !s.unknown else { return nil }
        let x = (s.x ?? "").trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "@"))
        if !x.isEmpty { return "@" + x }
        let n = s.name.trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? nil : n
    }

    /// 위치 맞추기에 넘길 사진들
    private var heroPick: RecapCropList.Pick? {
        let slots = RecapPlan.slots(store, library, year: year)
        guard let a = RecapPlan.hero(store, library, year: year, slots: slots)?.0, let img = heroImage else { return nil }
        return .init(key: RecapCrop.key(hero: true, a.localIdentifier), title: "올해의 한 장", image: img)
    }

    private var tilePicks: [RecapCropList.Pick] {
        RecapPlan.slots(store, library, year: year).compactMap { s in
            guard !s.hidden, let a = s.asset, let img = tiles[s.month] else { return nil }
            return .init(key: RecapCrop.key(hero: false, a.localIdentifier), title: "\(s.month)월", image: img)
        }
    }

    private func loadImages() async {
        loading = true
        let slots = RecapPlan.slots(store, library, year: year)
        let hero = RecapPlan.hero(store, library, year: year, slots: slots)
        if let a = hero?.0 { heroImage = await Self.image(a, px: 2000) }
        for s in slots where !s.hidden {
            if let a = s.asset { tiles[s.month] = await Self.image(a, px: 1000) }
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
            // 사진 전체를 받아 둔다 (긴 변 px). 자르는 건 카드에서 칸마다 맞춘 크롭으로.
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: px, height: px),
                                                  contentMode: .aspectFit, options: o) { image, _ in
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
    static let tileW: CGFloat = 222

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
    var crops: [String: RecapCrop] = [:]
    var heroId: String?
    var tileIds: [Int: String] = [:]
    /// 달 → 찍어 준 사람
    var credits: [Int: String] = [:]
    var heroCredit: String?
    var labelPos: RecapLabelPos = .bottomLeading

    /// 모양마다 칸 크기 — 위치 맞추기 화면도 같은 비율을 쓴다
    static func heroSize(_ layout: RecapLayout) -> CGSize? {
        switch layout {
        case .basic: CGSize(width: 936, height: 390)
        case .center: CGSize(width: 936, height: 330)
        case .photos: nil
        case .cover: CGSize(width: 1080, height: 560)
        }
    }

    static func tileSize(_ layout: RecapLayout) -> CGSize {
        switch layout {
        case .basic: CGSize(width: tileW, height: 160)
        case .center: CGSize(width: tileW, height: 180)
        case .photos: CGSize(width: tileW, height: 300)
        case .cover: CGSize(width: tileW, height: 170)
        }
    }

    private var heroCrop: RecapCrop? { heroId.flatMap { crops[RecapCrop.key(hero: true, $0)] } }
    private func tileCrop(_ month: Int) -> RecapCrop? { tileIds[month].flatMap { crops[RecapCrop.key(hero: false, $0)] } }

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
            heroBox(Self.heroSize(.basic)!)
            HStack(alignment: .bottom) {
                Text(String(year)).font(f(120, .bold)).tracking(-6).frame(height: 104, alignment: .bottom)
                Spacer()
                nameBlock(.trailing).padding(.bottom, 6)
            }
            LazyVGrid(columns: columns, alignment: .leading, spacing: 22) {
                ForEach(slots) { s in
                    VStack(alignment: .leading, spacing: 10) {
                        tile(s, Self.tileSize(.basic))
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
                Text(String(year)).font(f(112, .bold)).tracking(-5).frame(height: 120)
                HStack(spacing: 6) {
                    Text(name).font(f(19, .bold)).lineLimit(1)
                    if let handle { Text("· @\(handle)").font(f(19)).foregroundStyle(muted).lineLimit(1) }
                }
            }
            .frame(maxWidth: .infinity)
            heroBox(Self.heroSize(.center)!)
            LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
                ForEach(slots) { s in
                    VStack(alignment: .leading, spacing: 10) {
                        tile(s, Self.tileSize(.center)).overlay(alignment: .topLeading) { monthBadge(s) }
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            label(s).layoutPriority(1)
                            Spacer(minLength: 6)
                            tileCredit(s)
                        }
                        .frame(width: Self.tileW, height: 22, alignment: .leading)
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
                    VStack(alignment: .leading, spacing: 10) {
                        Text("올해의 퍼슈트 결산").font(f(16, .medium)).foregroundStyle(muted)
                        Text(String(year)).font(f(92, .bold)).tracking(-4).frame(height: 98, alignment: .bottom)
                    }
                    Spacer()
                    nameBlock(.trailing).padding(.bottom, 2)
                }
                Rectangle().fill(rule).frame(height: 1)
            }
            LazyVGrid(columns: columns, alignment: .leading, spacing: 24) {
                ForEach(slots) { s in
                    VStack(alignment: .leading, spacing: 10) {
                        tile(s, Self.tileSize(.photos)).overlay(alignment: .topLeading) {
                            if isHero(s), labelPos != .hidden {
                                Text("올해의 한 장").font(f(13, .semibold)).foregroundStyle(Color(uiColor: UIColor(hex: 0x111214)))
                                    .padding(.horizontal, 10).frame(height: 28)
                                    .background(Color.white, in: Capsule())
                                    .padding(10)
                            }
                        }
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(s.month)월").font(f(15, .bold))
                            label(s, size: 15, color: muted).layoutPriority(1)
                            Spacer(minLength: 6)
                            tileCredit(s)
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
                if let hero { CroppedImage(image: hero, crop: heroCrop, size: Self.heroSize(.cover)!) }
                LinearGradient(stops: [.init(color: bg.opacity(0), location: 0.45),
                                       .init(color: bg.opacity(0.9), location: 0.85),
                                       .init(color: bg, location: 1)],
                               startPoint: .top, endPoint: .bottom)
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 16) {
                        if labelPos == .bottomLeading { coverCaption }
                        // 숫자 윗부분이 위 글자와 겹치지 않게 글자 크기만큼 높이를 준다
                        Text(String(year)).font(f(124, .bold)).tracking(-6).frame(height: 132, alignment: .bottom)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 14) {
                        if labelPos == .bottomTrailing { coverCaption }
                        nameBlock(.trailing)
                    }
                    .padding(.bottom, 6)
                }
                .padding(.horizontal, Self.side)
                .padding(.bottom, 26)
            }
            .frame(width: Self.size.width, height: 560)
            .overlay(alignment: labelPos.alignment) {
                if labelPos == .topLeading || labelPos == .topTrailing {
                    heroPill.padding(.top, 40).padding(.horizontal, Self.side)
                }
            }
            .clipped()
            .overlay(alignment: .bottomTrailing) { heroCreditBelow(trailing: Self.side) }
            LazyVGrid(columns: columns, alignment: .leading, spacing: 22) {
                ForEach(slots) { s in
                    VStack(alignment: .leading, spacing: 10) {
                        tile(s, Self.tileSize(.cover))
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

    /// "올해의 한 장 | 11월 · 행사" 알약
    @ViewBuilder
    private var heroPill: some View {
        if let heroCaption {
            HStack(spacing: 10) {
                Text("올해의 한 장").font(f(14, .semibold)).foregroundStyle(ink)
                Rectangle().fill(rule).frame(width: 1, height: 14)
                Text(heroCaption).font(f(14)).foregroundStyle(muted).lineLimit(1)
            }
            .padding(.horizontal, 18)
            .frame(height: 44)
            .background(bg, in: Capsule())
        }
    }

    @ViewBuilder
    private var coverCaption: some View {
        if let heroCaption {
            Text("올해의 한 장 · \(heroCaption)").font(f(17, .medium)).foregroundStyle(ink.opacity(0.72)).lineLimit(1)
        }
    }

    private func nameBlock(_ align: HorizontalAlignment) -> some View {
        VStack(alignment: align, spacing: 4) {
            Text(name).font(f(28, .bold)).tracking(-0.5).lineLimit(1)
            if let handle { Text("@\(handle)").font(f(16)).foregroundStyle(muted).lineLimit(1) }
        }
    }

    private func heroBox(_ size: CGSize) -> some View {
        ZStack {
            tileFill
            if let hero { CroppedImage(image: hero, crop: heroCrop, size: size) }
        }
        .frame(width: size.width, height: size.height)
        .overlay(alignment: labelPos.alignment) {
            if labelPos != .hidden { heroPill.padding(24) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(alignment: .bottomTrailing) { heroCreditBelow(trailing: 0) }
    }

    /// 찍어 준 사람 — 사진 오른쪽 아래 바깥에 작고 흐리게
    private func credit(_ text: String, size: CGFloat) -> some View {
        Text(text).font(f(size)).foregroundStyle(faint).lineLimit(1).truncationMode(.tail)
    }

    @ViewBuilder
    private func tileCredit(_ s: RecapSlot) -> some View {
        if let n = credits[s.month], tiles[s.month] != nil { credit(n, size: 12) }
    }

    /// 큰 사진 아래 오른쪽 바깥에 붙인다 (자리를 차지하지 않게 겹쳐 그린다)
    private func heroCreditBelow(trailing: CGFloat) -> some View {
        Group {
            if let heroCredit {
                credit(heroCredit, size: 14)
                    .alignmentGuide(.bottom) { $0[.top] - 8 }
                    .padding(.trailing, trailing)
            }
        }
    }

    @ViewBuilder
    private func tile(_ s: RecapSlot, _ size: CGSize) -> some View {
        ZStack {
            if s.kind == .empty {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(rule, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
            } else if s.hidden {
                tileFill
                Image(systemName: "lock").font(.system(size: 22, weight: .light)).foregroundStyle(muted)
            } else if let img = tiles[s.month] {
                tileFill
                CroppedImage(image: img, crop: tileCrop(s.month), size: size)
            } else {
                tileFill
            }
        }
        .frame(width: size.width, height: size.height)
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
            HStack(spacing: 6) {
                Text("\(s.month)월").font(f(13, .semibold)).foregroundStyle(muted)
                Spacer(minLength: 6)
                tileCredit(s)
            }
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

/// 크롭을 적용해 칸에 채운 사진
struct CroppedImage: View {
    let image: UIImage
    var crop: RecapCrop?
    let size: CGSize

    var body: some View {
        let r = (crop ?? RecapCrop()).place(image.size, in: size)
        Image(uiImage: image)
            .resizable()
            .frame(width: r.width, height: r.height)
            .offset(x: r.minX, y: r.minY)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped()
    }
}

/// 사진 위치 · 크롭 맞추기 — 고를 사진 목록
struct RecapCropList: View {
    struct Pick: Identifiable {
        let key: String
        let title: String
        let image: UIImage
        var id: String { key }
    }

    let year: Int
    let layout: RecapLayout
    let hero: Pick?
    let tiles: [Pick]

    @EnvironmentObject private var store: CatalogStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("칸을 눌러 사진을 끌어서 옮기고, 두 손가락으로 벌려 키워요.")
                        .font(.system(size: 14)).foregroundStyle(Tone.g600)
                    if let hero, let size = RecapCard.heroSize(layout) {
                        link(hero, size: size)
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 12) {
                        ForEach(tiles) { p in link(p, size: RecapCard.tileSize(layout)) }
                    }
                    if tiles.isEmpty && hero == nil {
                        Text("맞출 사진이 아직 없어요").font(.system(size: 14)).foregroundStyle(Tone.g600)
                    }
                }
                .padding(20)
            }
            .background(Tone.bg)
            .navigationTitle("사진 위치 · 크롭")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("완료") { dismiss() } } }
        }
    }

    private func link(_ p: Pick, size: CGSize) -> some View {
        NavigationLink {
            RecapCropEditor(year: year, pick: p, size: size)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                GeometryReader { geo in
                    let w = geo.size.width
                    let crop = store.catalog.recaps?[String(year)]?.crops?[p.key]
                    CroppedImage(image: p.image, crop: crop, size: CGSize(width: w, height: w * size.height / size.width))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .aspectRatio(size.width / size.height, contentMode: .fit)
                HStack(spacing: 4) {
                    Text(p.title).font(.system(size: 13, weight: .bold)).foregroundStyle(Tone.g700)
                    if store.catalog.recaps?[String(year)]?.crops?[p.key] != nil {
                        Image(systemName: "crop").font(.system(size: 10, weight: .bold)).foregroundStyle(Tone.blue)
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }
}

/// 한 장 맞추기 — 카드 칸과 같은 비율의 틀 안에서 끌고 벌린다
struct RecapCropEditor: View {
    let year: Int
    let pick: RecapCropList.Pick
    let size: CGSize

    @EnvironmentObject private var store: CatalogStore
    @Environment(\.dismiss) private var dismiss
    @State private var crop = RecapCrop()
    @State private var dragStart: RecapCrop?
    @State private var pinchStart: RecapCrop?
    @State private var ready = false

    var body: some View {
        VStack(spacing: 18) {
            GeometryReader { geo in
                let frame = fit(geo.size)
                CroppedImage(image: pick.image, crop: crop, size: frame)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.7), lineWidth: 1) }
                    .contentShape(Rectangle())
                    .gesture(drag(frame).simultaneously(with: pinch(frame)))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.horizontal, 20)
            Text("끌어서 위치 · 두 손가락으로 크기").font(.system(size: 13)).foregroundStyle(Tone.g600)
            HStack(spacing: 8) {
                Button("원래대로") { withAnimation(.snappy) { crop = RecapCrop() } }.buttonStyle(FillButtonStyle())
                Button("저장") { save() }.buttonStyle(PrimaryButtonStyle())
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        }
        .padding(.top, 12)
        .background(Tone.bg)
        .navigationTitle(pick.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !ready else { return }
            ready = true
            crop = store.catalog.recaps?[String(year)]?.crops?[pick.key] ?? RecapCrop()
        }
    }

    /// 화면 안에 들어가는 가장 큰 같은 비율 틀
    private func fit(_ box: CGSize) -> CGSize {
        let ratio = size.width / size.height
        let w = min(box.width, box.height * ratio)
        return CGSize(width: w, height: w / ratio)
    }

    private func drag(_ frame: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { v in
                if dragStart == nil { dragStart = crop }
                guard let base = dragStart else { return }
                var c = crop
                let r = c.place(pick.image.size, in: frame)
                c.x = base.x - v.translation.width / r.width
                c.y = base.y - v.translation.height / r.height
                crop = c.clamped(pick.image.size, in: frame)
            }
            .onEnded { _ in dragStart = nil }
    }

    private func pinch(_ frame: CGSize) -> some Gesture {
        MagnifyGesture()
            .onChanged { v in
                if pinchStart == nil { pinchStart = crop }
                guard let base = pinchStart else { return }
                var c = crop
                c.zoom = base.zoom * v.magnification
                crop = c.clamped(pick.image.size, in: frame)
            }
            .onEnded { _ in pinchStart = nil }
    }

    private func save() {
        let c = crop
        store.updateRecap(year) { r in
            var all = r.crops ?? [:]
            all[pick.key] = (c == RecapCrop()) ? nil : c
            r.crops = all.isEmpty ? nil : all
        }
        dismiss()
    }
}
