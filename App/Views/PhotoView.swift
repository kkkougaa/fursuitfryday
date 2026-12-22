import AVKit
import Photos
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 사진 한 장 — 상태, 분류, 사용 이력, 크레딧, 퍼슈트, 태그, 촬영 정보. 아래에 후보 담기와 사용하기.
struct PhotoView: View {
    /// 지금 보고 있는 사진. 앞뒤로 넘기면 바뀐다.
    @State private var localId: String
    /// 그리드에서 열었을 때 그 화면에 놓인 순서. 있으면 좌우로 밀어 앞뒤 사진으로 넘긴다.
    /// 여는 순간의 목록을 그대로 쥔다 — 미지정만 보다가 하나를 지정해도 "다음" 이 한 장을 건너뛰지 않게.
    let seq: [String]?

    init(localId: String, seq: [String]? = nil) {
        _localId = State(initialValue: localId)
        self.seq = seq.flatMap { $0.count > 1 && $0.contains(localId) ? $0 : nil }
    }

    @EnvironmentObject private var library: PhotoLibrary
    @EnvironmentObject private var store: CatalogStore
    @Environment(\.openURL) private var openURL
    @State private var using = false
    @State private var tagging = false
    @State private var addingEvent = false
    @State private var addingShooter = false
    @State private var editingShooter: String?
    @State private var addingPerson = false
    @State private var removing: Usage?
    @State private var suggested: [String] = []
    /// 이 사진과 닮은 순서 — 퍼슈트 고르는 목록을 이 순서로 세운다
    @State private var ranked: [String] = []
    @State private var meta: PhotoMeta?
    /// 촬영 정보를 읽어 봤는지 (없을 수도 있다)
    @State private var metaRead = false
    /// 정보 시트를 끝까지 올렸는지. 처음엔 날짜만 보이게 아래에 걸쳐 둔다.
    @State private var infoUp = false
    /// 화면에 들어오면 시트가 아래에서 올라온다
    @State private var appeared = false

    var body: some View {
        if let asset = library.byId[localId] {
            content(asset)
        } else {
            // 사진 앱에서 지웠거나 폴더 밖으로 옮긴 경우. 기록은 지우지 않는다.
            EmptyNote(text: "이 사진은 사진첩 폴더에서 사라졌어요.")
        }
    }

    private func content(_ asset: PHAsset) -> some View {
        let key = library.key(for: asset)
        let r = store.record(key)
        let event = store.event(r.event)
        let shooter = store.shooter(r.shooter)

        return GeometryReader { geo in
            let full = geo.size.height
            let peek: CGFloat = 112
            // 펼치면 사진 윗부분이 조금 남게
            let topY = min(150, full * 0.22)
            let lowY = max(topY + 1, full - peek)

            ZStack(alignment: .top) {
                Color.black
                // 사진은 제자리에 있고, 정보 시트만 그 위로 올라온다 (구글 포토 사진 정보처럼)
                Group {
                    if asset.mediaType == .video {
                        VideoBox(asset: asset)
                    } else {
                        Thumb(asset: asset, side: max(geo.size.width, lowY), fit: true)
                    }
                }
                .id(localId)
                .transition(.opacity)
                .frame(width: geo.size.width, height: lowY)
                .clipped()
                .overlay { if !infoUp { pager } }
                .contentShape(Rectangle())
                // 사진을 위로 쓸어 올려도 정보가 열린다. 옆으로 밀면 앞뒤 사진.
                .simultaneousGesture(
                    DragGesture(minimumDistance: 24).onEnded { v in
                        let dx = v.translation.width, dy = v.translation.height
                        if dy < -40, abs(dy) > abs(dx) { setInfo(true) }
                        else if abs(dx) > 60, abs(dx) > abs(dy) * 1.5 { step(dx < 0 ? 1 : -1) }
                    }
                )

                // 끄는 동안에는 이 시트만 다시 그린다 — 화면 전체를 프레임마다 다시 계산하면 버벅인다
                InfoSheetHost(up: $infoUp, appeared: appeared, topY: topY, lowY: lowY, full: full, peek: peek) {
                    infoHeader(r, event)
                } content: {
                    SectionHead("캡션 초안")
                    CaptionField(key: key)

                    SectionHead("분류")
                    VStack(spacing: 0) {
                        eventMenu(key, asset, event)
                        if let event {
                            NavigationLink(value: Route.event(event.id)) { ListRow("일정에서 열기", sub: event.range) }.buttonStyle(.plain)
                        }
                        shooterMenu(key, r, shooter)
                    }
                    .padding(.horizontal, 16)
                    .background(Tone.fill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    SectionHead("SNS 사용 이력", count: r.usages.isEmpty ? nil : "\(r.usages.count)건")
                    if r.usages.isEmpty { EmptyNote(text: "아직 등록된 사용 이력이 없어요") }
                    ForEach(r.usages.sorted { $0.date > $1.date }) { use in useRow(use) }

                    if let shooter, !shooter.unknown {
                        SectionHead("사진사")
                        HStack(spacing: 12) {
                            Avatar(data: shooter.avatar, name: shooter.name)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(shooter.name).font(.system(size: 16, weight: .bold)).foregroundStyle(Tone.g900)
                                Text(shooter.x.map { "@\($0)" } ?? "X 아이디 없음").font(.system(size: 13)).foregroundStyle(Tone.g600)
                            }
                            Spacer()
                            Button("크레딧") {
                                if let text = store.credit(shooter.id) {
                                    UIPasteboard.general.string = text
                                    toast("\(text) 복사했어요")
                                } else {
                                    toast("\(shooter.name) 사진사의 X 아이디가 없어요")
                                }
                            }
                            .font(.system(size: 14, weight: .bold)).foregroundStyle(Tone.blueText)
                            .padding(.horizontal, 14).frame(height: 40)
                            .background(Tone.blueFill, in: Capsule())
                            .buttonStyle(.plain)
                        }
                        .frame(minHeight: 56)
                    }

                    SectionHead("같이 찍은 퍼슈트", count: r.people.isEmpty ? nil : "\(r.people.count)명")
                    people(key, r).padding(.vertical, 6)

                    SectionHead("태그")
                    FlowLayout(spacing: 8) {
                        ForEach(r.tags, id: \.self) { tag in
                            NavigationLink(value: Route.photos(PhotoFilter(tag: tag))) {
                                Text("#\(tag)").font(.system(size: 15, weight: .bold)).foregroundStyle(Tone.g900)
                                    .padding(.horizontal, 14).frame(height: 44).background(Tone.fill, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        AddChip(label: "태그 추가") { tagging = true }
                    }
                    .padding(.vertical, 6)

                    SectionHead("촬영 정보")
                    VStack(spacing: 0) {
                        // 사진에 적힌 촬영 시각이 없으면(또는 행사 날짜와 안 맞으면) 줄을 아예 뺀다
                        if let shot = shotAt(event) { info("촬영시각", Day.dotted(shot.day) + " " + shot.time) }
                        info("카메라", meta?.camera)
                        info("렌즈", meta?.lens)
                        info("노출", [meta?.exposure, meta?.iso.map { "ISO \($0)" }].compactMap { $0 }.joined(separator: " · "))
                        info("해상도", "\(asset.pixelWidth) × \(asset.pixelHeight)")
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .background(Tone.fill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
            }
            .frame(width: geo.size.width, height: full)
            .clipped()
        }
        .background(Tone.bg)
        .toolbarBackground(Color.black, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .sensoryFeedback(.impact(weight: .light), trigger: infoUp)
        .onAppear {
            guard !appeared else { return }
            withAnimation(.spring(duration: 0.5, bounce: 0.12).delay(0.1)) { appeared = true }
        }
        .navigationTitle("사진")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 10) {
                Button {
                    let on = !r.isPlanned
                    store.update([key]) { $0.plannedAt = on ? Date() : nil }
                    toast(on ? "업로드 후보에 담았어요" : "후보에서 뺐어요")
                } label: {
                    Image(systemName: r.isPlanned ? "bookmark.fill" : "bookmark")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(r.isPlanned ? Tone.amber : Tone.g700)
                        .frame(width: 56, height: 56)
                        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .liquidGlassRect(cornerRadius: 18)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(r.isPlanned ? "업로드 후보에서 빼기" : "업로드 후보로 담기")
                .sensoryFeedback(.selection, trigger: r.isPlanned)

                Button("사용하기") { using = true }.buttonStyle(GlassPrimaryButtonStyle())
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .sheet(isPresented: $using) {
            UseSheet(asset: asset, recordKey: key, eventName: event?.name)
                .presentationDetents([.large])
        }
        .sheet(isPresented: $tagging) { TagApplySheet(keys: [key]).presentationDetents([.medium]) }
        .shooterEditor($editingShooter)
        .namePrompt("새 행사", placeholder: "예: 케이퍼리 2026", isPresented: $addingEvent) { name in
            // 찍은 날을 행사 날짜로 잡는다
            var e = EventRecord(name: String(name.prefix(60)))
            e.date = meta?.shotDay ?? asset.creationDate.map(Day.string)
            store.addEvent(e)
            store.update([key]) { $0.event = e.id }
        }
        .shooterPrompt(isPresented: $addingShooter) { id in
            store.update([key]) { $0.shooter = id }
        }
        .namePrompt("새 퍼슈트", isPresented: $addingPerson) { name in
            if let id = store.addPerson(name) { store.update([key]) { if !$0.people.contains(id) { $0.people.append(id) } } }
        }
        .confirm("이 기록을 지울까요?", message: "게시물은 그대로 남고, 이 앱의 기록만 지웁니다.", action: "기록 삭제",
                 isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            if let target = removing {
                store.update([key]) { $0.usages.removeAll { $0.id == target.id } }
                toast("기록을 지웠어요")
            }
            removing = nil
        }
        .onChange(of: localId) { _, _ in
            // 앞 사진의 추천 칩이 남아 있으면 엉뚱한 사진에 붙는다
            suggested = []
            ranked = []
        }
        .task(id: [localId] + r.people) {
            // 퍼슈트를 한 명만 태그한 사진들을 본보기로 삼아, 이 사진과 닮은 퍼슈트를 추천한다
            let singles = library.all.compactMap { a -> (key: String, localId: String, suitId: String)? in
                let k = library.key(for: a)
                let rec = store.record(k)
                return rec.people.count == 1 ? (key: k, localId: a.localIdentifier, suitId: rec.people[0]) : nil
            }
            await SuitMatcher.shared.reindex(singles)
            let ids = await SuitMatcher.shared.suggest(localId: localId, key: key, excluding: r.people)
            // 그새 다른 사진으로 넘어갔으면 버린다
            guard !Task.isCancelled else { return }
            suggested = ids.filter { store.person($0) != nil }
            let order = await SuitMatcher.shared.order(localId: localId)
            guard !Task.isCancelled else { return }
            ranked = order
        }
        .task(id: localId) {
            meta = nil
            metaRead = false
            let loaded = await MetaStore.shared.load(localId)
            // iCloud 원본을 받느라 늦게 온 앞 사진의 정보가 지금 사진을 덮지 않게
            guard !Task.isCancelled else { return }
            meta = loaded
            metaRead = true
        }
    }

    // MARK: 정보 시트

    /// 사진에 적힌 촬영 시각. 사진첩 날짜(creationDate)는 저장·가져온 시각이라 쓰지 않는다.
    /// 행사에 붙은 사진인데 그 행사 날짜(시작~끝)와 다르면 저장한 날짜가 들어간 것으로 보고 없는 걸로 친다.
    private func shotAt(_ event: EventRecord?) -> (day: String, time: String)? {
        guard let day = meta?.shotDay, let time = meta?.shotTime else { return nil }
        if let start = event?.date {
            let end = event?.endDate ?? start
            guard day >= start, day <= max(start, end) else { return nil }
        }
        return (day, time)
    }

    /// 시트 머리에 적을 날짜. 촬영 시각이 있으면 날짜·시각, 없으면 행사 날짜만, 둘 다 없으면 안 적는다.
    private func headerDate(_ event: EventRecord?) -> String? {
        if let shot = shotAt(event) { return "\(DateTracker.text(Day.local(shot.day))) · \(shot.time)" }
        // 촬영 정보를 읽기 전에는 행사 날짜를 먼저 띄웠다가 바뀌지 않게 기다린다
        guard metaRead, let start = event?.date else { return nil }
        if let end = event?.endDate, end != start {
            return "\(DateTracker.text(Day.local(start))) ~ \(Day.short(end))"
        }
        return DateTracker.text(Day.local(start))
    }

    /// 시트 머리 — 접혀 있어도 보이는 날짜·상태
    @ViewBuilder
    private func infoHeader(_ r: PhotoRecord, _ event: EventRecord?) -> some View {
        if let text = headerDate(event) {
            Text(text)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Tone.g900)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.top, 12)
        }
        statePill(r).padding(.top, 8)
    }

    // MARK: 앞뒤 사진

    private var index: Int? { seq?.firstIndex(of: localId) }

    /// 사진첩에서 사라진 사진은 건너뛴다
    private func neighbor(_ d: Int) -> String? {
        guard let seq, let i = index else { return nil }
        var j = i + d
        while j >= 0, j < seq.count {
            if library.byId[seq[j]] != nil { return seq[j] }
            j += d
        }
        return nil
    }

    private func step(_ d: Int) {
        guard let to = neighbor(d) else { return }
        withAnimation(.easeOut(duration: 0.2)) { localId = to }
    }

    /// 사진 위에 얹는 이전/다음과 "3 / 24"
    @ViewBuilder
    private var pager: some View {
        if let seq, let i = index {
            VStack {
                Text("\(i + 1) / \(seq.count)")
                    .font(.system(size: 13, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .background(Color.black.opacity(0.45), in: Capsule())
                    .padding(.top, 10)
                    .accessibilityLabel("\(seq.count)장 중 \(i + 1)번째")
                Spacer()
            }
            .frame(maxWidth: .infinity)
            .overlay(alignment: .leading) { arrow("chevron.left", "이전 사진", -1) }
            .overlay(alignment: .trailing) { arrow("chevron.right", "다음 사진", 1) }
            .sensoryFeedback(.selection, trigger: localId)
        }
    }

    private func arrow(_ symbol: String, _ label: String, _ d: Int) -> some View {
        let can = neighbor(d) != nil
        return Button { step(d) } label: {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Color.black.opacity(0.35), in: Circle())
                .padding(.horizontal, 10)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(can ? 1 : 0)
        .disabled(!can)
        .accessibilityLabel(label)
    }

    private func setInfo(_ up: Bool) {
        withAnimation(.spring(duration: 0.38, bounce: 0.1)) { infoUp = up }
    }

    // MARK: 조각

    private func statePill(_ r: PhotoRecord) -> some View {
        if r.isPlanned { return Pill(text: "업로드 후보", color: "amber") }
        if r.isUsed { return Pill(text: "사용됨 \(r.usages.count)건", color: "green") }
        if r.isUnfiled { return Pill(text: "분류 필요", color: "red") }
        return Pill(text: "미사용", color: "gray")
    }

    private func eventMenu(_ key: String, _ asset: PHAsset, _ event: EventRecord?) -> some View {
        // 찍은 날과 가까운 행사가 위에 온다
        let day = meta?.shotDay ?? asset.creationDate.map(Day.string) ?? Day.today
        let sorted = store.catalog.events.sorted {
            abs($0.date.flatMap { Day.diff($0, day) } ?? 9999) < abs($1.date.flatMap { Day.diff($0, day) } ?? 9999)
        }
        return Menu {
            ForEach(sorted) { e in
                Button {
                    store.update([key]) { $0.event = e.id }
                } label: {
                    if event?.id == e.id { Label(e.name, systemImage: "checkmark") } else { Text(e.name) }
                }
            }
            Divider()
            Button("새 행사 만들기", systemImage: "plus") { addingEvent = true }
            if event != nil {
                Button("지정 해제", systemImage: "xmark", role: .destructive) { store.update([key]) { $0.event = nil } }
            }
        } label: {
            ListRow("행사", value: event?.name ?? "행사 지정하기", tint: event == nil ? Tone.amberText : nil, secret: event?.isClosed ?? false)
        }
    }

    private func shooterMenu(_ key: String, _ r: PhotoRecord, _ shooter: Shooter?) -> some View {
        Menu {
            if let shooter, !shooter.unknown {
                Button(shooter.x == nil ? "\(shooter.name) — X 아이디 추가" : "\(shooter.name) 정보 수정", systemImage: "pencil") {
                    editingShooter = shooter.id
                }
            }
            Button("새 사진사 만들기", systemImage: "plus") { addingShooter = true }
            Divider()
            ForEach(store.catalog.shooters.filter { !$0.unknown }) { s in
                Button {
                    store.update([key]) { $0.shooter = s.id }
                } label: {
                    if r.shooter == s.id { Label(s.name, systemImage: "checkmark") } else { Text(s.name) }
                }
            }
            Divider()
            Button("사진사 미상으로 표시", systemImage: "questionmark.circle") {
                let id = store.unknownShooter()
                store.update([key]) { $0.shooter = id }
            }
            if r.shooter != nil {
                Button("지정 해제", systemImage: "xmark", role: .destructive) { store.update([key]) { $0.shooter = nil } }
            }
        } label: {
            ListRow("사진사", value: shooter?.name ?? "사진사 지정하기", tint: shooter == nil ? Tone.amberText : nil)
        }
    }

    private func people(_ key: String, _ r: PhotoRecord) -> some View {
        FlowLayout(spacing: 8) {
            ForEach(r.people, id: \.self) { id in
                Menu {
                    Button("빼기", systemImage: "minus.circle", role: .destructive) {
                        store.update([key]) { $0.people.removeAll { $0 == id } }
                    }
                } label: {
                    Text(store.person(id)?.name ?? "?")
                        .font(.system(size: 15, weight: .bold)).foregroundStyle(Tone.g900)
                        .padding(.horizontal, 14).frame(height: 44).background(Tone.fill, in: Capsule())
                }
            }
            Menu {
                ForEach(candidates(r)) { p in
                    Button(p.name) { store.update([key]) { $0.people.append(p.id) } }
                }
                Divider()
                Button("새 퍼슈트 만들기", systemImage: "plus") { addingPerson = true }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 16, weight: .semibold)).foregroundStyle(Tone.g700)
                    .frame(width: 44, height: 44).background(Tone.fill, in: Circle())
            }
            .accessibilityLabel("퍼슈트 추가")

            // 추천은 확정이 아니다 — 눌러야 붙는다. ✕ 로 "아니야"를 알려 주면 다음 추천이 그만큼 조심스러워진다.
            ForEach(suggested.filter { !r.people.contains($0) }, id: \.self) { id in
                HStack(spacing: 0) {
                    Button {
                        store.update([key]) { if !$0.people.contains(id) { $0.people.append(id) } }
                    } label: {
                        Label("\(store.person(id)?.name ?? "") 추천", systemImage: "plus")
                            .font(.system(size: 15, weight: .bold)).foregroundStyle(Tone.blueText)
                            .padding(.leading, 14).frame(height: 44)
                    }
                    .buttonStyle(.plain)
                    Button {
                        suggested.removeAll { $0 == id }
                        Task { await SuitMatcher.shared.reject(localId: localId, key: key, suitId: id) }
                    } label: {
                        Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Tone.blueText)
                            .frame(width: 40, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(store.person(id)?.name ?? "") 추천 아니야")
                }
                .background(Tone.blueFill, in: Capsule())
            }
        }
    }

    /// 아직 안 붙은 퍼슈트. 닮은 순으로, 비교할 수 없는 건 이름순으로 뒤에.
    private func candidates(_ r: PhotoRecord) -> [Person] {
        let rank = Dictionary(uniqueKeysWithValues: ranked.enumerated().map { ($0.element, $0.offset) })
        return store.catalog.people.filter { !r.people.contains($0.id) }.sorted { a, b in
            switch (rank[a.id], rank[b.id]) {
            case let (x?, y?): return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.name < b.name
            }
        }
    }

    private func useRow(_ use: Usage) -> some View {
        HStack(spacing: 10) {
            Text(badge(use.ch))
                .font(.system(size: 12, weight: .heavy)).foregroundStyle(.white)
                .frame(width: 40, height: 28)
                .background(Tone.green, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(use.url ?? "링크 없음").font(.system(size: 14, weight: .medium)).foregroundStyle(Tone.g900).lineLimit(1)
                Text("\(Day.dotted(use.date)) 게시").font(.system(size: 12)).foregroundStyle(Tone.g600)
            }
            Spacer(minLength: 4)
            if let text = use.url, let url = URL(string: "https://" + text) {
                IconButton(symbol: "arrow.up.right", label: "게시물 열기", color: Tone.blueText) { openURL(url) }
            }
            IconButton(symbol: "trash", label: "기록 삭제") { removing = use }
        }
        .frame(minHeight: 52)
    }

    private func badge(_ ch: String) -> String {
        switch ch {
        case "instagram": return "IG"
        case "x": return "X"
        case "blog": return "Blog"
        case "linkedin": return "in"
        case "threads": return "@"
        case "bsky": return "Bs"
        case "etc": return "etc"
        default: return "✓"
        }
    }

    @ViewBuilder
    private func info(_ label: String, _ value: String?) -> some View {
        HStack {
            Text(label).font(.system(size: 14)).foregroundStyle(Tone.g600)
            Spacer()
            Text(value.flatMap { $0.isEmpty ? nil : $0 } ?? "없음").font(.system(size: 14, weight: .medium)).foregroundStyle(Tone.g800)
        }
        .frame(minHeight: 36)
    }
}

/// 사용하기 — 공유 시트로 사진과 글을 한 번에 넘기고, 올렸으면 사용 기록을 남긴다
struct UseSheet: View {
    let asset: PHAsset
    let recordKey: String
    let eventName: String?

    @EnvironmentObject private var library: PhotoLibrary
    @EnvironmentObject private var store: CatalogStore
    @Environment(\.dismiss) private var dismiss
    @State private var link = ""
    @State private var busy = false
    @State private var copied = 0
    @State private var saved = 0
    /// 고른 태그는 기기에 기억해 둔다 — 매번 같은 걸 다시 고르지 않게
    @AppStorage("fff.use.tags") private var picked = "#FursuitFriday"
    @AppStorage("fff.use.event") private var withEvent = true
    @AppStorage("fff.use.credit") private var withCredit = true

    /// 고를 수 있는 태그. 금요일 태그는 Friday 다(앱 이름의 Fryday 가 아니다).
    private static let choices = ["#FursuitFriday", "#FursuitEveryday"]

    private var chosen: [String] { Self.choices.filter { picked.components(separatedBy: ",").contains($0) } }
    private var eventTag: String? { eventName.map(hashtagify).flatMap { $0.isEmpty ? nil : $0 } }
    private var credit: String? { store.credit(store.record(recordKey).shooter) }

    /// (적어 뒀으면) 캡션 초안 + 태그 줄 + (켰으면) 맨 마지막 줄에 사진사
    private var caption: String {
        let draft = (store.record(recordKey).caption ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var tags = chosen
        if withEvent, let eventTag { tags.append(eventTag) }
        // 복사 템플릿에 넣어 둔 기본 해시태그도 이어 붙인다
        for t in store.catalog.opts.tags where !tags.contains(t) { tags.append(t) }
        var lines = [tags.joined(separator: " ")]
        if withCredit, let credit { lines.append(credit) }
        let body = lines.filter { !$0.isEmpty }.joined(separator: "\n")
        // 멘트와 태그 사이는 한 줄 띄운다 — 작성기에 붙였을 때 멘트가 본문처럼 보이게
        return [draft, body].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    private func toggle(_ tag: String) {
        var now = chosen
        if now.contains(tag) { now.removeAll { $0 == tag } } else { now.append(tag) }
        picked = now.joined(separator: ",")
    }

    var body: some View {
        SheetBody(title: "사용하기") {
            HStack(alignment: .top, spacing: 14) {
                Thumb(asset: asset, side: 80)
                    .frame(width: 64, height: 80)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                Text(caption.isEmpty ? "복사할 텍스트가 없어요" : caption)
                    .font(.system(size: 15))
                    .foregroundStyle(caption.isEmpty ? Tone.g600 : Tone.g800)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(14)
            .background(Tone.fill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

            CaptionField(key: recordKey)

            FlowLayout(spacing: 8) {
                ForEach(Self.choices, id: \.self) { tag in
                    Chip(title: tag, on: chosen.contains(tag)) { toggle(tag) }
                }
                Chip(title: eventTag ?? "행사 이름", on: withEvent && eventTag != nil) { withEvent.toggle() }
                    .disabled(eventTag == nil)
                    .opacity(eventTag == nil ? 0.45 : 1)
                Chip(title: credit ?? "사진사", on: withCredit && credit != nil) { withCredit.toggle() }
                    .disabled(credit == nil)
                    .opacity(credit == nil ? 0.45 : 1)
            }
            .sensoryFeedback(.selection, trigger: caption)

            Button {
                share()
            } label: {
                if busy { ProgressView().tint(Tone.onBlue) } else { Label("공유하고 기록하기", systemImage: "square.and.arrow.up") }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(busy)

            HStack(spacing: 10) {
                Button(isVideo ? "영상 복사" : "사진 복사") { copyPhoto() }.buttonStyle(FillButtonStyle()).disabled(busy)
                Button("글 복사") {
                    UIPasteboard.general.string = caption
                    copied += 1
                    PendingPost.remember(recordKey, store: store)
                    toast("글을 복사했어요")
                }
                .buttonStyle(FillButtonStyle())
                .disabled(caption.isEmpty)
            }
            .sensoryFeedback(.success, trigger: copied)

            Divider().padding(.vertical, 4)

            // 이미 올렸다면: 링크를 넣고 아래 버튼을 눌러야 저장된다 — 입력만으로는 저장되지 않는다
            Text("이미 올렸어요").font(.system(size: 17, weight: .bold)).foregroundStyle(Tone.g900)
            LinkField(link: $link)

            Button {
                record()
                dismiss()
            } label: {
                Label(hasLink ? "이 링크로 사용 완료" : "링크 없이 사용 완료로 표시", systemImage: "checkmark.circle.fill")
            }
            .buttonStyle(UseDoneStyle(strong: hasLink))
            .disabled(busy)

            Text(hasLink ? "버튼을 눌러야 저장돼요. 누르면 이 사진이 '사용함'이 되고 링크가 이력에 남아요."
                         : "링크는 나중에 사진 정보의 사용 이력에서 넣어도 돼요.")
                .font(.system(size: 13)).foregroundStyle(hasLink ? Tone.amberText : Tone.g600)

            if hasLink {
                Button("저장하지 않고 닫기") { dismiss() }
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Tone.g600)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
            }
        }
        // 링크를 넣어 둔 채로 쓸어내려 닫으면 저장 안 된 줄 모르고 지나간다 — 버튼으로만 닫게
        .interactiveDismissDisabled(hasLink)
        .sensoryFeedback(.success, trigger: saved)
    }

    private var hasLink: Bool { cleanLink(link) != nil }

    private var isVideo: Bool { asset.mediaType == .video }

    private func record() {
        let value = cleanLink(link)
        let use = Usage(ch: value.map(channelOf) ?? "", url: value)
        store.update([recordKey]) { r in
            r.usages.append(use)
            r.plannedAt = nil
        }
        // 기록했으면 돌아와서 링크를 넣으라고 권할 것이 없다 (링크 없이 기록했으면 그 칸을 채우라고 권한다)
        if value == nil { PendingPost.remember(recordKey, fill: use.id) } else { PendingPost.clear() }
        saved += 1
        toast(value == nil ? "✓ 사용함으로 표시했어요" : "✓ 사용함으로 표시하고 링크를 저장했어요")
    }

    private func share() {
        busy = true
        let text = caption
        Task {
            let file = await library.shareFile(asset)
            busy = false
            guard let file else {
                toast(isVideo ? "영상을 가져오지 못했어요 (iCloud 원본)" : "사진을 가져오지 못했어요 (iCloud 원본)")
                return
            }
            let items: [Any] = text.isEmpty ? [file] : [file, text]
            Share.present(items) { posted in
                try? FileManager.default.removeItem(at: file)
                if posted {
                    record()
                    dismiss()
                }
            }
        }
    }

    private func copyPhoto() {
        busy = true
        if isVideo {
            Task {
                // 영상은 파일 그대로 붙여 넣을 수 있게 형식을 달아 복사한다
                let file = await library.videoFile(asset)
                busy = false
                guard let file, let data = try? Data(contentsOf: file) else {
                    toast("영상을 가져오지 못했어요 (iCloud 원본)")
                    return
                }
                try? FileManager.default.removeItem(at: file)
                let type = UTType(filenameExtension: file.pathExtension) ?? .movie
                UIPasteboard.general.setData(data, forPasteboardType: type.identifier)
                copied += 1
                PendingPost.remember(recordKey, store: store)
                toast("영상을 복사했어요")
            }
            return
        }
        Task {
            let image = await library.original(asset)
            busy = false
            if let image {
                UIPasteboard.general.image = image
                copied += 1
                PendingPost.remember(recordKey, store: store)
                toast("사진을 복사했어요")
            } else {
                toast("사진을 가져오지 못했어요 (iCloud 원본)")
            }
        }
    }
}

/// 사진 상세의 아래 정보 시트. 접혀 있으면 머리만, 끌어 올리면 나머지가 펼쳐진다 (구글 포토 사진 정보처럼).
///
/// 끄는 값(drag)을 여기서만 들고 있는다. 예전에는 사진 화면 전체가 들고 있어서, 손가락이 움직일 때마다
/// 행사 목록 정렬·사용 이력·퍼슈트까지 화면 전체를 다시 계산해 버벅였다.
/// 그림자는 배경 모양에만 준다 — 시트 전체에 주면 안의 글자·줄 하나하나에 그림자가 생기고, 끄는 동안 그걸 매번 다시 그린다.
private struct InfoSheetHost<Header: View, Content: View>: View {
    @Binding var up: Bool
    let appeared: Bool
    let topY: CGFloat
    let lowY: CGFloat
    let full: CGFloat
    let peek: CGFloat
    let header: Header
    let content: Content

    /// 손가락으로 끄는 만큼. 놓으면 스프링으로 제자리(접힘/펼침)에 붙는다.
    @GestureState(resetTransaction: Transaction(animation: .spring(duration: 0.38, bounce: 0.1)))
    private var drag: CGFloat = 0

    init(up: Binding<Bool>, appeared: Bool, topY: CGFloat, lowY: CGFloat, full: CGFloat, peek: CGFloat,
         @ViewBuilder header: () -> Header, @ViewBuilder content: () -> Content) {
        _up = up
        self.appeared = appeared
        self.topY = topY
        self.lowY = lowY
        self.full = full
        self.peek = peek
        self.header = header()
        self.content = content()
    }

    var body: some View {
        let rest = appeared ? (up ? topY : lowY) : full
        let y = min(max(rest + drag, topY - 24), full)
        let open = min(max((lowY - y) / (lowY - topY), 0), 1)
        ZStack(alignment: .top) {
            // 올라올수록 사진을 어둡게
            Color.black.opacity(0.5 * open)
                .frame(height: lowY)
                .allowsHitTesting(false)
            sheet.offset(y: y)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var sheet: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Capsule()
                    .fill(Tone.g400.opacity(0.6))
                    .frame(width: 40, height: 5)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 10)
                header
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, minHeight: peek, maxHeight: peek, alignment: .topLeading)
            .contentShape(Rectangle())
            .onTapGesture { set(!up) }
            .gesture(dragGesture)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(up ? "사진 정보 접기" : "사진 정보 펼치기")

            ScrollView {
                VStack(alignment: .leading, spacing: 4) { content }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
            }
            .scrollDisabled(!up)
            .scrollIndicators(.hidden)
        }
        .frame(height: full - topY, alignment: .top)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous)
                .fill(Tone.bg)
                .shadow(color: .black.opacity(0.16), radius: 12, y: -2)
        }
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 4)
            .updating($drag) { v, state, _ in state = v.translation.height }
            .onEnded { v in
                // 손을 놓을 때의 기세까지 보고 가까운 쪽에 붙인다
                let from = up ? topY : lowY
                set(from + v.predictedEndTranslation.height < (topY + lowY) / 2)
            }
    }

    private func set(_ value: Bool) {
        withAnimation(.spring(duration: 0.38, bounce: 0.1)) { up = value }
    }
}

/// 캡션 초안 한 줄. 사진 상세와 사용하기에서 같이 쓴다. 치는 대로 기록에 남는다.
struct CaptionField: View {
    let key: String
    @EnvironmentObject private var store: CatalogStore
    @State private var text = ""

    var body: some View {
        TextField("올릴 때 쓸 멘트를 적어두세요", text: $text, axis: .vertical)
            .font(.system(size: 15))
            .lineLimit(1...4)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(Tone.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .onAppear { text = store.record(key).caption ?? "" }
            .onChange(of: key) { _, k in text = store.record(k).caption ?? "" }
            .onChange(of: text) { _, now in
                let value = now.trimmingCharacters(in: .whitespacesAndNewlines)
                let saved = store.record(key).caption ?? ""
                guard value != saved else { return }
                store.update([key]) { $0.caption = value.isEmpty ? nil : value }
            }
            // 다른 곳(사용하기 시트·되돌리기)에서 바뀐 것도 따라간다
            .onChange(of: store.record(key).caption) { _, saved in
                if text.trimmingCharacters(in: .whitespacesAndNewlines) != (saved ?? "") { text = saved ?? "" }
            }
            .accessibilityLabel("캡션 초안")
    }
}

/// 사용하기에서 복사(또는 공유)한 사진. SNS 앱에서 올리고 "링크 복사" 한 뒤 돌아오면
/// 위의 띠가 이 사진에 링크를 기록하라고 권한다(ClipboardBanner). 앱이 내려가도 이어지게 기기에 둔다.
enum PendingPost {
    private static let keyKey = "fff.pending.key"
    private static let atKey = "fff.pending.at"
    private static let countKey = "fff.pending.count"
    private static let fillKey = "fff.pending.fill"
    /// 복사 직후 앱을 한 번 오가는 것으로는 띄우지 않고, 너무 오래 지났으면 다른 일로 돌아온 것으로 본다
    static let minAge: TimeInterval = 6
    static let maxAge: TimeInterval = 45 * 60

    /// 복사했다 — 지금 사용 이력 개수를 적어 두고, 늘었으면(기록했으면) 더 권하지 않는다
    @MainActor
    static func remember(_ key: String, store: CatalogStore) {
        save(key, count: store.record(key).usages.count, fill: nil)
    }

    /// 링크 없이 사용 기록을 남겼다 — 그 칸을 채우라고 권한다
    static func remember(_ key: String, fill usageId: String) { save(key, count: nil, fill: usageId) }

    private static func save(_ key: String, count: Int?, fill: String?) {
        let d = UserDefaults.standard
        d.set(key, forKey: keyKey)
        d.set(Date().timeIntervalSince1970, forKey: atKey)
        if let count { d.set(count, forKey: countKey) } else { d.removeObject(forKey: countKey) }
        if let fill { d.set(fill, forKey: fillKey) } else { d.removeObject(forKey: fillKey) }
    }

    static func clear() {
        for k in [keyKey, atKey, countKey, fillKey] { UserDefaults.standard.removeObject(forKey: k) }
    }

    /// 지금 권할 사진 기록 키. 없으면 nil.
    @MainActor
    static func current(_ store: CatalogStore) -> String? {
        let d = UserDefaults.standard
        guard let key = d.string(forKey: keyKey) else { return nil }
        let age = Date().timeIntervalSince1970 - d.double(forKey: atKey)
        if age > maxAge { clear(); return nil }
        guard age >= minAge else { return nil }
        let r = store.record(key)
        if let fill = d.string(forKey: fillKey) {
            // 링크 없이 남긴 그 기록이 아직 비어 있을 때만
            guard r.usages.contains(where: { $0.id == fill && $0.url == nil }) else { clear(); return nil }
        } else if r.usages.count > d.integer(forKey: countKey) {
            clear(); return nil
        }
        return key
    }

    /// 붙여넣은 링크를 기록한다
    @MainActor
    static func record(_ link: String, store: CatalogStore) -> Bool {
        guard let key = current(store), let value = cleanLink(link) else { return false }
        let fill = UserDefaults.standard.string(forKey: fillKey)
        store.update([key]) { r in
            if let fill, let i = r.usages.firstIndex(where: { $0.id == fill }) {
                r.usages[i].url = value
                r.usages[i].ch = channelOf(value)
            } else {
                r.usages.append(Usage(ch: channelOf(value), url: value))
            }
            r.plannedAt = nil
        }
        clear()
        return true
    }
}

/// 상세 화면의 영상 — 들어오면 받아서 재생기를 띄우고, 나가면 멈춘다
struct VideoBox: View {
    let asset: PHAsset
    @EnvironmentObject private var library: PhotoLibrary
    @State private var player: AVPlayer?

    var body: some View {
        ZStack {
            if let player {
                VideoPlayer(player: player)
            } else {
                Thumb(asset: asset, side: 430, fit: true)
                ProgressView().tint(.white)
            }
        }
        .background(Color.black)
        .task(id: asset.localIdentifier) {
            player?.pause()
            player = nil
            if let item = await library.playerItem(asset) { player = AVPlayer(playerItem: item) }
        }
        .onDisappear { player?.pause() }
    }
}

/// http(s):// 를 떼고, 비었으면 nil
func cleanLink(_ raw: String) -> String? {
    var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    for head in ["https://", "http://"] where s.lowercased().hasPrefix(head) { s = String(s.dropFirst(head.count)) }
    return s.isEmpty ? nil : s
}

/// 게시물 링크 입력칸. 붙여넣으면 어느 채널인지 알아본다.
struct LinkField: View {
    @Binding var link: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("게시물 링크").font(.system(size: 13, weight: .medium)).foregroundStyle(Tone.g700)
            HStack(spacing: 8) {
                TextField("올린 뒤에 넣어도 돼요", text: $link)
                    .font(.system(size: 15))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                Button("붙여넣기") {
                    if let text = UIPasteboard.general.string { link = text }
                }
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Tone.blueText)
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(Tone.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .buttonStyle(.plain)
            }
            .padding(.leading, 16)
            .padding(.trailing, 8)
            .frame(height: 52)
            .background(Tone.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            if let value = cleanLink(link) {
                let ch = channelOf(value)
                Text(ch == "etc" ? "처음 보는 도메인이에요. 기타로 저장됩니다." : "\(channelName(ch))으로 확인했어요")
                    .font(.system(size: 13)).foregroundStyle(Tone.g600)
            }
        }
    }
}

/// 게시물 기록 — 한 장 또는 여러 장을 한 게시물로
struct UsageSheet: View {
    let keys: [String]
    let done: () -> Void

    @EnvironmentObject private var store: CatalogStore
    @Environment(\.dismiss) private var dismiss
    @State private var link = ""
    @State private var day: String? = Day.today

    var body: some View {
        SheetBody(title: "게시물 기록", lead: keys.count > 1 ? "\(keys.count)장을 한 게시물로 기록해요." : nil) {
            LinkField(link: $link)
            DayField(label: "게시일", day: $day)
            Button("기록 저장") {
                let value = cleanLink(link)
                let hadPlanned = keys.contains { store.record($0).isPlanned }
                store.update(keys) { r in
                    r.usages.append(Usage(ch: value.map(channelOf) ?? "", url: value, date: day ?? Day.today))
                    r.plannedAt = nil
                }
                toast("사용 이력을 저장했어요 · \(keys.count)장" + (hadPlanned ? " · 후보에서 뺐어요" : ""))
                done()
                dismiss()
            }
            .buttonStyle(PrimaryButtonStyle())
        }
    }
}


/// 사용 완료 버튼: 링크가 있으면 초록으로 꽉 차게, 없으면 연한 초록 테두리로
struct UseDoneStyle: ButtonStyle {
    var strong: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(strong ? Color.white : Color.green)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(strong ? Color.green : Color.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}
