import Photos
import SwiftUI

private struct GridSection: Identifiable {
    let id: String
    let title: String?
    let assets: [PHAsset]

    /// 찍은 날마다 나눈 덩어리 — 바둑판 위에 날짜를 달려고. 놓인 순서는 그대로 둔다.
    var days: [DayChunk] {
        var out: [DayChunk] = []
        var day: Date??
        var bucket: [PHAsset] = []
        func flush() {
            guard !bucket.isEmpty else { return }
            let title = day.flatMap { $0.map(DateTracker.text) } ?? "날짜 모름"
            out.append(DayChunk(id: "\(id)#\(out.count)", title: title, assets: bucket))
            bucket = []
        }
        for a in assets {
            let d = a.creationDate.map { Calendar.current.startOfDay(for: $0) }
            if day == nil || day! != d {
                flush()
                day = .some(d)
            }
            bucket.append(a)
        }
        flush()
        return out
    }
}

private struct DayChunk: Identifiable {
    let id: String
    let title: String
    let assets: [PHAsset]
}

/// 사진 격자. 사진 탭이자, 모아보기에서 행사·사진사·퍼슈트를 눌렀을 때의 화면이다.
/// 선택 모드에서는 아래 패널로 사진사·퍼슈트를 여러 장에 한 번에 붙인다.
struct PhotosView: View {
    var isTab = false

    @EnvironmentObject private var library: PhotoLibrary
    @EnvironmentObject private var store: CatalogStore
    @EnvironmentObject private var meta: MetaStore
    /// 파일명·카메라·캡션·태그·행사·사진사 이름에서 찾는 말. 사진이 많을 때만 검색칸이 뜬다.
    @State private var query = ""
    /// 모아보기에서 들어온 화면 안에서만 고르는 묶기. 사진 탭에는 영향이 없다 (탭은 늘 행사별).
    @State private var innerGroup = "none"
    private var group: String { isTab ? "event" : innerGroup }
    @State private var filter: PhotoFilter
    @State private var selecting: Bool
    @State private var selected: Set<String> = []
    @State private var tagging = false
    @State private var logging = false
    @State private var linking = false
    @State private var editingShooter: String?
    /// 맨 위에 보이는 사진 날짜 — 화면 전체가 아니라 날짜 알약·스크러버만 다시 그리게 따로 둔다
    @State private var dates = DateTracker()

    init(filter: PhotoFilter, isTab: Bool = false) {
        self.isTab = isTab
        _filter = State(initialValue: filter)
        _selecting = State(initialValue: filter.selecting)
    }

    private func record(_ a: PHAsset) -> PhotoRecord { store.record(library.key(for: a)) }

    private var title: String {
        if isTab { return "사진" }
        if let e = store.event(filter.event) { return e.name }
        if let s = store.shooter(filter.shooter) { return s.name }
        if let p = store.person(filter.person) { return p.name }
        if let t = filter.tag { return "#\(t)" }
        if filter.only != nil { return "방금 넣은 사진" }
        if filter.planned { return "업로드 후보" }
        if filter.unset { return "정리할 사진" }
        if filter.noEvent { return "행사 미지정" }
        if filter.noShooter { return "사진사 미지정" }
        if filter.unused { return "안 쓴 사진" }
        return "사진"
    }

    /// 검색칸을 띄울 만큼 사진이 많은가 (한 화면을 넘으면)
    private var searchOn: Bool { library.all.count >= 60 || !query.isEmpty }

    private func matches(_ a: PHAsset, _ r: PhotoRecord, _ q: String) -> Bool {
        let id = a.localIdentifier
        let fields: [String?] = [meta.names[id], meta.camera(id), meta.metas[id]?.lens, r.caption,
                                 store.event(r.event)?.name, store.shooter(r.shooter)?.name]
            + r.tags.map { Optional($0) }
            + r.people.map { store.person($0)?.name }
        return fields.contains { $0?.localizedStandardContains(q) ?? false }
    }

    private var shown: [PHAsset] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let kept = library.all.filter { a in
            if let only = filter.only, !only.contains(a.localIdentifier) { return false }
            let r = record(a)
            if filter.unset, !r.isUnfiled { return false }
            if filter.noEvent, r.event != nil { return false }
            if filter.noShooter, r.shooter != nil { return false }
            if let e = filter.event, r.event != e { return false }
            if filter.unused, r.isUsed { return false }
            if filter.planned, !r.isPlanned { return false }
            if let s = filter.shooter, r.shooter != s { return false }
            if let p = filter.person, !r.people.contains(p) { return false }
            if let t = filter.tag, !r.tags.contains(t) { return false }
            if !q.isEmpty, !matches(a, r, q) { return false }
            return true
        }
        if filter.planned {
            // 대기열은 담은 순서대로
            return kept.sorted { (record($0).plannedAt ?? .distantFuture) < (record($1).plannedAt ?? .distantFuture) }
        }
        return kept.sorted { ($0.creationDate ?? .distantPast) > ($1.creationDate ?? .distantPast) }
    }

    private func sections(_ shown: [PHAsset]) -> [GridSection] {
        let flat = [GridSection(id: "all", title: nil, assets: shown)]
        if filter.planned { return flat }
        switch group {
        case "event" where filter.event == nil && !filter.noEvent:
            let by = Dictionary(grouping: shown) { record($0).event ?? "" }
            var out = store.catalog.events.sorted { ($0.date ?? "") > ($1.date ?? "") }
                .compactMap { e in by[e.id].map { GridSection(id: e.id, title: e.name, assets: $0) } }
            if let none = by[""] { out.append(GridSection(id: "none", title: "행사 미지정", assets: none)) }
            return out
        case "shooter" where filter.shooter == nil && !filter.noShooter:
            let by = Dictionary(grouping: shown) { record($0).shooter ?? "" }
            var out = store.catalog.shooters.compactMap { s in by[s.id].map { GridSection(id: s.id, title: s.name, assets: $0) } }
            if let none = by[""] { out.append(GridSection(id: "none", title: "사진사 미지정", assets: none)) }
            return out
        case "person" where filter.person == nil:
            var out = store.catalog.people.compactMap { p -> GridSection? in
                let mine = shown.filter { record($0).people.contains(p.id) }
                return mine.isEmpty ? nil : GridSection(id: p.id, title: p.name, assets: mine)
            }
            let none = shown.filter { record($0).people.isEmpty }
            if !none.isEmpty { out.append(GridSection(id: "none", title: "퍼슈트 미지정", assets: none)) }
            return out
        default:
            return flat
        }
    }

    var body: some View {
        let shown = self.shown
        let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: selecting ? 4 : 3)
        let order = Dictionary(uniqueKeysWithValues: shown.enumerated().map { ($0.element.localIdentifier, $0.offset + 1) })
        let secs = sections(shown)
        // 화면에 놓인 순서 — 묶어 보면 날짜순과 달라서 따로 센다. 퍼슈트별은 한 장이 여러 묶음에 들어갈 수 있다.
        let laid = secs.flatMap(\.assets)
        let pos = Dictionary(laid.enumerated().map { ($0.element.localIdentifier, $0.offset) }, uniquingKeysWith: { a, _ in a })
        // 상세에서 좌우로 넘길 순서 — 화면에 놓인 그대로 (한 장이 여러 묶음에 있으면 처음 것만)
        var seen = Set<String>()
        let seq = laid.map(\.localIdentifier).filter { seen.insert($0).inserted }

        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                chips
                Text("\(shown.count)장").font(.system(size: 13)).foregroundStyle(Tone.g600).padding(.horizontal, 20)

                ForEach(secs) { section in
                    if let title = section.title {
                        HStack(alignment: .firstTextBaseline) {
                            Text(title).font(.system(size: 15, weight: .bold)).foregroundStyle(Tone.g900)
                                .hiddenInScreenshots(group == "event" && filter.event == nil && (store.event(section.id)?.isClosed ?? false))
                            Spacer()
                            Text("\(section.assets.count)장").font(.system(size: 13)).foregroundStyle(Tone.g600)
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 6)
                        .contentShape(Rectangle())
                        // 사진사별로 묶었을 때 머리글을 꾹 누르면 그 사진사 정보를 고친다
                        .shooterMenu(group == "shooter" && filter.shooter == nil ? store.shooter(section.id) : nil,
                                     editing: $editingShooter)
                    }
                    // 업로드 후보 대기열은 담은 순서라 날짜로 나누지 않는다
                    ForEach(filter.planned ? [DayChunk(id: section.id, title: "", assets: section.assets)] : section.days) { chunk in
                        if !filter.planned {
                            // 묶음 머리글이 없으면(날짜순) 날짜가 곧 머리글
                            Text(chunk.title)
                                .font(.system(size: section.title == nil ? 15 : 13, weight: section.title == nil ? .bold : .semibold))
                                .foregroundStyle(section.title == nil ? Tone.g900 : Tone.g600)
                                .padding(.horizontal, 20)
                                .padding(.top, section.title == nil ? 8 : 0)
                        }
                        LazyVGrid(columns: columns, spacing: 2) {
                            ForEach(chunk.assets, id: \.localIdentifier) { a in
                                cell(a, queue: filter.planned ? order[a.localIdentifier] : nil, seq: seq)
                                    .id(a.localIdentifier)
                                    .onAppear { dates.appear(pos[a.localIdentifier] ?? 0, a.creationDate) }
                                    .onDisappear { dates.disappear(pos[a.localIdentifier] ?? 0) }
                            }
                        }
                    }
                }

                if shown.isEmpty {
                    VStack(spacing: 10) {
                        Text(library.all.isEmpty ? "폴더에 사진이 없어요" : "조건에 맞는 사진이 없어요")
                            .font(.system(size: 15)).foregroundStyle(Tone.g600)
                        if filter.isActive, isTab {
                            Button("필터 초기화") { filter = PhotoFilter() }
                                .font(.system(size: 15, weight: .bold)).foregroundStyle(Tone.blueText)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 60)
                }
            }
            .padding(.bottom, 24)
        }
        // 구글 포토처럼 맨 위 사진의 날짜를 떠 있는 알약으로
        .overlay(alignment: .top) {
            if !selecting, !shown.isEmpty, !filter.planned {
                DatePill(tracker: dates).padding(.top, 8)
            }
        }
        // 사진이 많으면 오른쪽 끝을 끌어 빨리 넘긴다
        .overlay(alignment: .trailing) {
            if !selecting, laid.count > 60 {
                Scrubber(tracker: dates, ids: laid.map(\.localIdentifier), dates: laid.map(\.creationDate)) { id in
                    proxy.scrollTo(id, anchor: .top)
                }
                .padding(.vertical, 56)
            }
        }
        }
        .background(Tone.bg)
        .modifier(SearchIf(on: searchOn, text: $query))
        .onChange(of: query.isEmpty) { _, empty in
            // 파일 이름은 처음 찾을 때 한 번 훑어 둔다 (사진을 열지 않아서 빠르다)
            if !empty { meta.indexNames(library.all.map(\.localIdentifier)) }
        }
        .navigationTitle(title)
        .toolbarTitleDisplayMode(isTab ? .inlineLarge : .inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if selecting {
                    Button("전체 선택") { selected = Set(shown.map(\.localIdentifier)) }
                } else if !isTab {
                    Menu {
                        Picker("묶기", selection: $innerGroup) {
                            Text("묶지 않기").tag("none")
                            if filter.event == nil { Text("행사별").tag("event") }
                            if filter.shooter == nil { Text("사진사별").tag("shooter") }
                            if filter.person == nil { Text("퍼슈트별").tag("person") }
                        }
                    } label: {
                        // 지금 무엇으로 묶여 있는지 글자로 보여준다
                        HStack(spacing: 3) {
                            Text(["event": "행사별", "shooter": "사진사별", "person": "퍼슈트별"][innerGroup] ?? "묶지 않음")
                            Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .bold))
                        }
                        .font(.system(size: 15, weight: .semibold))
                    }
                    .accessibilityLabel("묶어 보기")
                }
                if isTab, !selecting {
                    Button { linking = true } label: { Image(systemName: "link.badge.plus") }
                        .accessibilityLabel("링크에서 가져오기")
                }
                Button(selecting ? "취소" : "선택") {
                    selecting.toggle()
                    selected = []
                }
                .fontWeight(.bold)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if selecting, !selected.isEmpty {
                TagPanel(count: selected.count, newEvent: newEvent) { eventId, shooterId, personIds in
                    apply(eventId, shooterId, personIds)
                } menu: {
                    moreMenu
                }
                .transition(.move(edge: .bottom))
            }
        }
        .animation(.snappy(duration: 0.25), value: selected.isEmpty)
        .onAppear {
            if let only = filter.only, selecting, selected.isEmpty { selected = Set(only) }
        }
        // 아래 선택 패널이 떠 있으면 + 버튼과 탭 막대 흐림을 잠깐 치운다
        .onChange(of: selecting && !selected.isEmpty) { _, panel in Chrome.shared.hideAdd = panel }
        .onDisappear { Chrome.shared.hideAdd = false }
        // 방금 넣은 사진은 앨범에 늦게 잡힐 수 있어서, 들어오는 대로 골라 둔다
        .onChange(of: library.all.count) { _, _ in
            if let only = filter.only, selecting {
                selected.formUnion(only.filter { library.byId[$0] != nil })
            }
        }
        .sheet(isPresented: $tagging) {
            TagApplySheet(keys: selectedKeys).presentationDetents([.medium])
        }
        .fullScreenCover(isPresented: $linking) { LinkImportView() }
        .shooterEditor($editingShooter)
        .sheet(isPresented: $logging) {
            UsageSheet(keys: selectedKeys) {
                selected = []
                selecting = false
            }
            .presentationDetents([.medium])
        }
    }

    /// 고른 사진의 키를 화면에 놓인 순서대로. selected 는 순서가 없는 집합이라 줄을 세울 때는 이걸 쓴다.
    private var selectedKeysInOrder: [String] {
        var left = selected
        let laid = sections(shown).flatMap(\.assets).map(\.localIdentifier).filter { left.remove($0) != nil }
        return (laid + left.sorted()).compactMap { library.byId[$0] }.map { library.key(for: $0) }
    }

    private var selectedKeys: [String] { selected.compactMap { library.byId[$0] }.map { library.key(for: $0) } }

    // MARK: 거르기

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // 미지정은 메뉴에서 바로 고른다. 예전에는 다른 화면에서 들어왔을 때만 보였고
                // 웹 버전은 누를 때마다 다음 조건으로 돌아서, 지나치면 한 바퀴를 다시 돌아야 했다.
                menuChip(unsetTitle, on: unsetOn) {
                    unsetOption("하나라도 미지정", "questionmark.square.dashed", unset: true) { $0.isUnfiled }
                    unsetOption("행사 미지정", "calendar.badge.exclamationmark", event: true) { $0.event == nil }
                    unsetOption("사진사 미지정", "camera.badge.ellipsis", shooter: true) { $0.shooter == nil }
                    unsetOption("둘 다 미지정", "square.dashed", event: true, shooter: true) { $0.event == nil && $0.shooter == nil }
                    if unsetOn {
                        Button("필터 해제", role: .destructive) { setUnset() }
                    }
                }
                Chip(title: "미사용만", on: filter.unused) { filter.unused.toggle() }
                if filter.planned { Chip(title: "업로드 후보 ✕", on: true) { filter.planned = false } }
                menuChip(store.event(filter.event)?.name ?? "행사", on: filter.event != nil) {
                    ForEach(store.catalog.events.sorted { ($0.date ?? "") > ($1.date ?? "") }) { e in
                        Button { filter.event = e.id } label: {
                            Text(e.isClosed ? "🔒 \(e.name)" : e.name)
                            if let d = e.date { Text(Day.dotted(d)) }
                            MenuIcon.image(e.logo, round: false)
                        }
                    }
                    if filter.event != nil { Button("필터 해제", role: .destructive) { filter.event = nil } }
                }
                menuChip(store.shooter(filter.shooter)?.name ?? "사진사", on: filter.shooter != nil) {
                    ForEach(store.catalog.shooters) { s in
                        Button { filter.shooter = s.id } label: {
                            Text(s.name)
                            if let x = s.x { Text("@" + x) }
                            MenuIcon.image(s.avatar)
                        }
                    }
                    if filter.shooter != nil { Button("필터 해제", role: .destructive) { filter.shooter = nil } }
                }
                menuChip(store.person(filter.person)?.name ?? "퍼슈트", on: filter.person != nil) {
                    ForEach(store.catalog.people.sorted { $0.name < $1.name }) { p in
                        Button { filter.person = p.id } label: {
                            Text(p.name)
                            if let x = p.x { Text("@" + x) }
                            MenuIcon.image(p.avatar)
                        }
                    }
                    if filter.person != nil { Button("필터 해제", role: .destructive) { filter.person = nil } }
                }
                if let tag = filter.tag {
                    Chip(title: "#\(tag) ✕", on: true) { filter.tag = nil }
                }
            }
            .padding(.horizontal, 20)
        }
        .sensoryFeedback(.selection, trigger: filter)
    }

    private var unsetOn: Bool { filter.unset || filter.noEvent || filter.noShooter }

    private var unsetTitle: String {
        if filter.unset { return "하나라도 미지정" }
        if filter.noEvent, filter.noShooter { return "둘 다 미지정" }
        if filter.noEvent { return "행사 미지정" }
        if filter.noShooter { return "사진사 미지정" }
        return "미분류"
    }

    private func setUnset(unset: Bool = false, event: Bool = false, shooter: Bool = false) {
        filter.unset = unset
        filter.noEvent = event
        filter.noShooter = shooter
    }

    /// 미지정 메뉴 한 줄 — 몇 장인지 같이 보여 준다
    private func unsetOption(_ title: String, _ symbol: String, unset: Bool = false, event: Bool = false, shooter: Bool = false,
                             count test: (PhotoRecord) -> Bool) -> some View {
        let n = library.all.reduce(0) { $0 + (test(record($1)) ? 1 : 0) }
        let on = filter.unset == unset && filter.noEvent == event && filter.noShooter == shooter
        return Button { setUnset(unset: unset, event: event, shooter: shooter) } label: {
            Label(on ? "✓ \(title)" : title, systemImage: symbol)
            Text("\(n)장")
        }
    }

    private func menuChip<C: View>(_ title: String, on: Bool, @ViewBuilder _ content: () -> C) -> some View {
        Menu(content: content) {
            HStack(spacing: 4) {
                Text(title).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
            }
            .font(.system(size: 15, weight: on ? .bold : .medium))
            .foregroundStyle(on ? Tone.bg : Tone.g800)
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(on ? Tone.g900 : Tone.fill, in: Capsule())
        }
    }

    // MARK: 칸

    @ViewBuilder
    private func cell(_ a: PHAsset, queue: Int?, seq: [String]) -> some View {
        let id = a.localIdentifier
        let on = selected.contains(id)
        let r = record(a)
        let tile = Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay { Thumb(asset: a) }
            .clipped()
            .contentShape(Rectangle())

        if selecting {
            Button {
                if on { selected.remove(id) } else { selected.insert(id) }
            } label: {
                tile
                    .overlay { if on { Rectangle().strokeBorder(Tone.blue, lineWidth: 3) } }
                    .overlay(alignment: .topTrailing) { SelectMark(on: on).padding(6) }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(on ? "사진 선택됨" : "사진 선택")
        } else {
            NavigationLink(value: Route.photoIn(id, seq)) {
                tile
                    .overlay(alignment: .bottomTrailing) { StatusBadge(record: r).padding(6) }
                    .overlay(alignment: .topLeading) {
                        if let queue {
                            Text("\(queue)")
                                .font(.system(size: 12, weight: .heavy)).foregroundStyle(.white)
                                .frame(minWidth: 22, minHeight: 22)
                                .background(Color.black.opacity(0.55), in: Capsule())
                                .padding(6)
                        } else if r.isUnfiled {
                            Circle().fill(Tone.amber).frame(width: 10, height: 10)
                                .overlay(Circle().stroke(.white, lineWidth: 2))
                                .padding(8)
                                .accessibilityLabel("미분류")
                        }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("사진 열기")
        }
    }

    // MARK: 여러 장에 적용

    /// 고른 사진 가운데 가장 이른 날짜로 새 행사를 만든다
    private func newEvent(_ name: String) -> String {
        var e = EventRecord(name: String(name.prefix(60)))
        e.date = selected.compactMap { library.byId[$0]?.creationDate }.min().map(Day.string)
        store.addEvent(e)
        return e.id
    }

    private func apply(_ eventId: String?, _ shooterId: String?, _ personIds: Set<String>) {
        let keys = selectedKeys
        store.checkpoint()
        store.update(keys) { r in
            if let eventId { r.event = eventId }
            if let shooterId { r.shooter = shooterId }
            for p in personIds where !r.people.contains(p) { r.people.append(p) }
        }
        let names = ([store.event(eventId)?.name, store.shooter(shooterId)?.name] + personIds.map { store.person($0)?.name }).compactMap { $0 }
        undoToast("\(keys.count)장 · \(names.isEmpty ? "바뀐 것 없음" : names.joined(separator: ", "))", store)
        selected = []
    }

    @ViewBuilder
    private var moreMenu: some View {
        let keys = selectedKeys
        let allPlanned = !keys.isEmpty && keys.allSatisfy { store.record($0).isPlanned }
        if allPlanned {
            Button("후보에서 빼기", systemImage: "bookmark.slash") {
                store.checkpoint()
                store.update(keys) { $0.plannedAt = nil }
                undoToast("후보에서 뺐어요 · \(keys.count)장", store)
                selected = []
            }
            Button("대기열 맨 앞으로", systemImage: "arrow.up.to.line") {
                store.checkpoint()
                let first = store.catalog.photos.values.compactMap(\.plannedAt).min() ?? Date()
                for (i, key) in selectedKeysInOrder.enumerated() {
                    store.update([key]) { $0.plannedAt = first.addingTimeInterval(Double(i - keys.count)) }
                }
                undoToast("\(keys.count)장을 맨 앞으로 옮겼어요", store)
                selected = []
            }
        } else {
            Button("업로드 후보로 담기", systemImage: "bookmark") {
                // 고른 순서가 아니라 화면 순서대로 줄을 세운다
                store.checkpoint()
                let now = Date.nowSec
                for (i, key) in selectedKeysInOrder.enumerated() where store.record(key).plannedAt == nil {
                    store.update([key]) { $0.plannedAt = now.addingTimeInterval(Double(i)) }
                }
                undoToast("업로드 후보에 담았어요 · \(keys.count)장", store)
                selected = []
            }
        }
        Button("태그 적용", systemImage: "tag") { tagging = true }
        Button("사용 기록", systemImage: "checkmark.circle") { logging = true }
        Divider()
        Button("사진사 미상으로 표시", systemImage: "questionmark.circle") {
            store.checkpoint()
            let id = store.unknownShooter()
            store.update(keys) { $0.shooter = id }
            undoToast("\(keys.count)장 · 사진사 미상", store)
            selected = []
        }
        Button("행사 지정 해제", systemImage: "calendar.badge.minus", role: .destructive) {
            store.checkpoint()
            store.update(keys) { $0.event = nil }
            undoToast("\(keys.count)장 · 해제", store)
            selected = []
        }
        Button("사진사 지정 해제", systemImage: "person.slash", role: .destructive) {
            store.checkpoint()
            store.update(keys) { $0.shooter = nil }
            undoToast("\(keys.count)장 · 해제", store)
            selected = []
        }
        Button("퍼슈트 지정 해제", systemImage: "pawprint", role: .destructive) {
            store.checkpoint()
            store.update(keys) { $0.people = [] }
            undoToast("\(keys.count)장 · 해제", store)
            selected = []
        }
    }
}

/// 지금 맨 위에 보이는 칸과 그 사진의 날짜. 칸이 나타나고 사라질 때마다 바뀐다.
final class DateTracker: ObservableObject {
    private var visible: [Int: Date] = [:]
    @Published private(set) var top = 0
    @Published private(set) var label: String?
    /// 스크러버를 끄는 동안 보여 줄 날짜
    @Published var dragging: String?

    func appear(_ pos: Int, _ date: Date?) {
        visible[pos] = date ?? .distantPast
        refresh()
    }

    func disappear(_ pos: Int) {
        visible[pos] = nil
        refresh()
    }

    private func refresh() {
        guard let first = visible.keys.min() else { return }
        if first != top { top = first }
        // 맨 위(첫 줄)에서는 알약을 숨긴다 — 걸러보기 칩과 겹치지 않게
        let text: String? = first == 0 ? nil : visible[first].flatMap { $0 == .distantPast ? nil : DateTracker.text($0) }
        if text != label { label = text }
    }

    private static let thisYear: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.dateFormat = "M월 d일 EEEE"
        return f
    }()

    private static let otherYear: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.dateFormat = "yyyy년 M월 d일 EEEE"
        return f
    }()

    static func text(_ d: Date) -> String {
        Calendar.current.isDate(d, equalTo: Date(), toGranularity: .year) ? thisYear.string(from: d) : otherYear.string(from: d)
    }
}

/// 사진 위에 떠 있는 흰 날짜 알약
struct DatePill: View {
    @ObservedObject var tracker: DateTracker

    var body: some View {
        ZStack {
            if let text = tracker.dragging ?? tracker.label {
                Text(text)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Tone.g900)
                    .padding(.horizontal, 14)
                    .frame(height: 34)
                    .background(Tone.card, in: Capsule())
                    .shadow(color: .black.opacity(0.14), radius: 8, y: 2)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .animation(.easeOut(duration: 0.18), value: tracker.dragging ?? tracker.label)
        .allowsHitTesting(false)
    }
}

/// 오른쪽 끝의 손잡이 — 끌면 그 자리 사진으로 바로 넘어간다
struct Scrubber: View {
    @ObservedObject var tracker: DateTracker
    let ids: [String]
    let dates: [Date?]
    let jump: (String) -> Void
    @State private var drag: CGFloat?
    @State private var last = -1

    var body: some View {
        GeometryReader { geo in
            let handle: CGFloat = 48
            let track = max(1, geo.size.height - handle)
            let auto = ids.count > 1 ? CGFloat(tracker.top) / CGFloat(ids.count - 1) : 0
            let frac = min(max(0, drag ?? auto), 1)
            Capsule()
                .fill(Tone.g900.opacity(drag == nil ? 0.3 : 0.65))
                .frame(width: drag == nil ? 5 : 7, height: handle)
                .frame(width: 32, height: handle)
                .contentShape(Rectangle())
                .offset(y: frac * track)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .named("scrubber"))
                        .onChanged { v in
                            let f = min(max(0, (v.location.y - handle / 2) / track), 1)
                            drag = f
                            let i = Int((f * CGFloat(ids.count - 1)).rounded())
                            guard i != last, ids.indices.contains(i) else { return }
                            last = i
                            jump(ids[i])
                            tracker.dragging = dates[i].map(DateTracker.text)
                        }
                        .onEnded { _ in
                            drag = nil
                            last = -1
                            tracker.dragging = nil
                        }
                )
        }
        .coordinateSpace(.named("scrubber"))
        .frame(width: 32)
        .sensoryFeedback(.selection, trigger: last)
        .accessibilityHidden(true)
    }
}

/// 사진 위 상태 표시 — 업로드 후보는 책갈피(우선), 쓴 사진은 초록 체크
struct StatusBadge: View {
    let record: PhotoRecord

    var body: some View {
        if record.isPlanned {
            mark("bookmark.fill", Tone.amber).accessibilityLabel("업로드 후보")
        } else if record.isUsed {
            mark("checkmark", Tone.green).accessibilityLabel("사용함")
        }
    }

    private func mark(_ symbol: String, _ color: Color) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 11, weight: .heavy))
            .foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(color, in: Circle())
            .overlay(Circle().stroke(.white, lineWidth: 2))
    }
}

struct SelectMark: View {
    let on: Bool

    var body: some View {
        ZStack {
            Circle().fill(on ? Tone.blue : Color.black.opacity(0.12))
            Circle().strokeBorder(.white, lineWidth: on ? 0 : 2)
            if on {
                Image(systemName: "checkmark").font(.system(size: 12, weight: .heavy)).foregroundStyle(Tone.onBlue)
            }
        }
        .frame(width: 24, height: 24)
    }
}

/// 선택한 사진들에 행사·사진사·퍼슈트를 붙이는 아래 패널. 왼쪽 점 세 개에 나머지 동작이 들어 있다.
struct TagPanel<MenuItems: View>: View {
    let count: Int
    /// 이름을 받아 새 행사를 만들고 그 ID 를 돌려준다
    let newEvent: (String) -> String
    let apply: (String?, String?, Set<String>) -> Void
    @ViewBuilder var menu: () -> MenuItems

    @EnvironmentObject private var store: CatalogStore
    @State private var event: String?
    @State private var addingEvent = false
    @State private var shooter: String?
    @State private var people: Set<String> = []
    @State private var addingShooter = false
    @State private var addingPerson = false
    /// 줄마다 검색어. nil 이면 검색칸이 닫혀 있다.
    /// 행사·사진사가 많아지면 가로로 끝까지 밀어 찾기가 버거워서 넣었다.
    @State private var eventQ: String?
    @State private var shooterQ: String?
    @State private var personQ: String?
    @FocusState private var focused: String?

    var body: some View {
        // 고른 것은 검색어와 상관없이 늘 보인다 — 무엇을 골랐는지 놓치지 않게
        let events = store.catalog.events.sorted { ($0.date ?? "") > ($1.date ?? "") }
            .filter { event == $0.id || matches(eventQ, $0.name, nil) }
        let shooters = store.catalog.shooters.filter { !$0.unknown }
            .filter { shooter == $0.id || matches(shooterQ, $0.name, $0.x) }
        let persons = store.catalog.people
            .filter { people.contains($0.id) || matches(personQ, $0.name, $0.x) }

        VStack(alignment: .leading, spacing: 14) {
            row("행사", query: $eventQ, empty: events.isEmpty) {
                // 최근 행사가 앞에 온다
                ForEach(events) { e in
                    Chip(title: e.name, on: event == e.id) {
                        event = event == e.id ? nil : e.id
                        if event != nil { eventQ = nil }
                    }
                }
                AddChip(label: "행사 추가") { addingEvent = true }
            }
            row("사진사", query: $shooterQ, empty: shooters.isEmpty) {
                // 추가 칩을 맨 앞에 — 사진사가 많아지면 끝까지 밀어야 보였다
                AddChip(label: "사진사 추가") { addingShooter = true }
                ForEach(shooters) { s in
                    Chip(title: s.name, on: shooter == s.id) {
                        shooter = shooter == s.id ? nil : s.id
                        if shooter != nil { shooterQ = nil }
                    }
                }
            }
            row("퍼슈트", query: $personQ, empty: persons.isEmpty) {
                // 여럿 고르는 줄이라 골라도 검색칸을 닫지 않는다
                ForEach(persons) { p in
                    Chip(title: p.name, on: people.contains(p.id)) {
                        if people.contains(p.id) { people.remove(p.id) } else { people.insert(p.id) }
                    }
                }
                AddChip(label: "퍼슈트 추가") { addingPerson = true }
            }
            HStack(spacing: 10) {
                Menu(content: menu) {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(Tone.g700)
                        .frame(width: 56, height: 56)
                        .background(Tone.fill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .accessibilityLabel("더보기")
                Button("\(count)장에 적용") {
                    apply(event, shooter, people)
                    event = nil
                    shooter = nil
                    people = []
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(event == nil && shooter == nil && people.isEmpty)
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
        }
        .padding(.top, 20)
        .padding(.bottom, 8)
        // 사진 위에 떠 있는 유리판 — 뒤의 사진이 비쳐야 유리로 보인다
        .liquidGlassCard(cornerRadius: 28)
        .padding(.horizontal, 8)
        .padding(.bottom, 6)
        .sensoryFeedback(.selection, trigger: people)
        .sensoryFeedback(.selection, trigger: shooter)
        .sensoryFeedback(.selection, trigger: event)
        .namePrompt("새 행사", placeholder: "예: 케이퍼리 2026", isPresented: $addingEvent) { name in
            event = newEvent(name)
        }
        .shooterPrompt(isPresented: $addingShooter) { id in
            shooter = id
        }
        .namePrompt("새 퍼슈트", isPresented: $addingPerson) { name in
            if let id = store.addPerson(name) { people.insert(id) }
        }
    }

    /// 검색어가 이름이나 X 아이디에 들어 있는지. 대소문자·앞의 @ 는 가리지 않는다.
    private func matches(_ q: String?, _ name: String, _ x: String?) -> Bool {
        var q = (q ?? "").trimmingCharacters(in: .whitespaces).lowercased()
        if q.hasPrefix("@") { q.removeFirst() }
        if q.isEmpty { return true }
        return name.lowercased().contains(q) || (x?.lowercased().contains(q) ?? false)
    }

    private func row<C: View>(_ title: String, query: Binding<String?>, empty: Bool, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if let q = query.wrappedValue {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Tone.g600)
                    TextField("\(title) 이름 또는 @아이디", text: Binding(get: { q }, set: { query.wrappedValue = $0 }))
                        .font(.system(size: 15))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .focused($focused, equals: title)
                        .onAppear { focused = title }
                    Button {
                        query.wrappedValue = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 17))
                            .foregroundStyle(Tone.g600)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(title) 검색 닫기")
                } else {
                    Text(title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Tone.g700)
                    Spacer(minLength: 0)
                    Button {
                        query.wrappedValue = ""
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Tone.g700)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(title) 검색")
                }
            }
            .frame(height: 32)
            .padding(.horizontal, 20)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    content()
                    if empty, let q = query.wrappedValue, !q.isEmpty {
                        Text("'\(q)' 없음 — + 로 새로 만들 수 있어요")
                            .font(.system(size: 14))
                            .foregroundStyle(Tone.g600)
                            .frame(height: 44)
                    }
                }
                .padding(.horizontal, 20)
            }
        }
    }
}

/// 자유 태그를 붙이고 뗀다. 태그는 설정에서만 만든다 — 오타로 태그가 갈라지지 않게.
struct TagApplySheet: View {
    let keys: [String]
    @EnvironmentObject private var store: CatalogStore

    var body: some View {
        SheetBody(title: "태그 적용") {
            if store.catalog.tags.isEmpty {
                EmptyNote(text: "태그가 없어요. 프로필 › 설정 › 태그 관리에서 만들 수 있어요.")
            } else {
                FlowLayout(spacing: 8) {
                    ForEach(store.catalog.tags, id: \.self) { tag in
                        let have = keys.filter { store.record($0).tags.contains(tag) }.count
                        Chip(title: have > 0 && have < keys.count ? "\(tag) \(have)/\(keys.count)" : tag, on: have == keys.count) {
                            if have == keys.count {
                                store.update(keys) { $0.tags.removeAll { $0 == tag } }
                                toast("\(tag) 태그를 뺐어요 · \(keys.count)장")
                            } else {
                                store.update(keys) { if !$0.tags.contains(tag) { $0.tags.append(tag) } }
                                toast("\(tag) 태그를 적용했어요 · \(keys.count)장")
                            }
                        }
                    }
                }
            }
        }
    }
}

/// 조건이 맞을 때만 검색칸을 단다
private struct SearchIf: ViewModifier {
    let on: Bool
    @Binding var text: String

    func body(content: Content) -> some View {
        if on {
            content.searchable(text: $text, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "파일명·카메라·캡션 검색")
        } else {
            content
        }
    }
}
