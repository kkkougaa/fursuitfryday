import Photos
import SwiftUI

/// 연말 결산 — 달마다 행사와 대표 사진을 고르고, 한 장짜리 카드로 만든다.
struct RecapView: View {
    @EnvironmentObject private var library: PhotoLibrary
    @EnvironmentObject private var store: CatalogStore
    @State private var year = Calendar.current.component(.year, from: Date())
    @State private var editing: MonthRef?
    @State private var pickingHero = false
    @State private var showingCard = false

    struct MonthRef: Identifiable {
        let value: Int
        var id: Int { value }
    }

    var body: some View {
        let slots = RecapPlan.slots(store, library, year: year)
        let stats = RecapPlan.stats(store, library, year: year)
        let hero = RecapPlan.hero(store, library, year: year, slots: slots)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(RecapPlan.years(library), id: \.self) { y in
                            Chip(title: String(y), on: y == year) { year = y }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(String(year)) 퍼슈트 결산").font(.system(size: 26, weight: .heavy)).foregroundStyle(Tone.g900)
                    Text("달마다 행사와 대표 사진을 하나씩 골라요. 행사가 있는 달은 사진이 제일 많은 행사로 미리 채워 뒀어요.")
                        .font(.system(size: 14)).foregroundStyle(Tone.g700)
                }
                HStack(spacing: 8) {
                    stat("\(stats.events)", "다녀온 행사")
                    stat("\(stats.photos)", "받은 사진")
                    stat("\(stats.posted)", "올린 사진")
                }

                Button { pickingHero = true } label: {
                    HStack(spacing: 14) {
                        Group {
                            if let a = hero?.0 {
                                Thumb(asset: a, side: 64)
                            } else {
                                Tone.fill
                            }
                        }
                        .frame(width: 64, height: 64)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("올해의 한 장").font(.system(size: 16, weight: .bold)).foregroundStyle(Tone.g900)
                            Text(hero == nil ? "고를 사진이 아직 없어요" : "카드 맨 위에 크게 들어가요 · 눌러서 바꾸기")
                                .font(.system(size: 13)).foregroundStyle(Tone.g600)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(Tone.g400)
                    }
                    .padding(12)
                    .background(Tone.fill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                SectionHead("달마다", count: "\(slots.filter { $0.kind != .empty }.count)/12")
                VStack(spacing: 0) {
                    ForEach(slots) { slot in
                        Button { editing = MonthRef(value: slot.month) } label: { row(slot) }
                            .buttonStyle(.plain)
                    }
                }

                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "lock.fill").font(.system(size: 14, weight: .bold)).foregroundStyle(Tone.amberText)
                    Text("클로즈드 행사는 자동으로 고르지 않아요. 직접 고르면 카드에서는 이름과 사진을 가려요.")
                        .font(.system(size: 13)).foregroundStyle(Tone.amberText)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Tone.amberFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                Button("카드 만들기") { showingCard = true }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(slots.allSatisfy { $0.kind == .empty })
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .background(Tone.bg)
        .navigationTitle("연말 결산")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { m in
            RecapMonthSheet(year: year, month: m.value).presentationDetents([.large])
        }
        .sheet(isPresented: $pickingHero) {
            RecapHeroSheet(year: year, slots: slots).presentationDetents([.medium, .large])
        }
        .navigationDestination(isPresented: $showingCard) { RecapCardView(year: year) }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.system(size: 20, weight: .heavy)).foregroundStyle(Tone.g900)
            Text(label).font(.system(size: 12)).foregroundStyle(Tone.g700)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Tone.fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    @ViewBuilder
    private func row(_ slot: RecapSlot) -> some View {
        HStack(spacing: 14) {
            Text("\(slot.month)월").font(.system(size: 15, weight: .bold))
                .foregroundStyle(slot.kind == .empty ? Tone.g600 : Tone.g900)
                .frame(width: 40, alignment: .leading)
            Group {
                if let a = slot.asset {
                    Thumb(asset: a, side: 56)
                } else if slot.kind == .empty {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Tone.g400, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                        .overlay { Image(systemName: "plus").font(.system(size: 16, weight: .bold)).foregroundStyle(Tone.g600) }
                } else {
                    Tone.fill
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if slot.hidden { Image(systemName: "lock.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(Tone.g600) }
                    Text(slot.kind == .empty ? "행사가 없어요" : slot.title)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(slot.kind == .empty ? Tone.g700 : Tone.g900)
                        .lineLimit(1)
                        .hiddenInScreenshots(slot.event?.isClosed ?? false)
                    if slot.kind != .empty { badge(slot.auto) }
                }
                Text(slot.kind == .event ? "사진 \(slot.photoCount)장" : slot.kind == .manual ? "행사 없이 추가" : "눌러서 이 달의 한 장을 직접 추가")
                    .font(.system(size: 13)).foregroundStyle(Tone.g600).lineLimit(1)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(Tone.g400)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    private func badge(_ auto: Bool) -> some View {
        Text(auto ? "자동" : "직접")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(auto ? Tone.blueText : Tone.amberText)
            .padding(.horizontal, 7)
            .frame(height: 20)
            .background(auto ? Tone.blueFill : Tone.amberFill, in: Capsule())
    }
}

/// 한 달 고르기
struct RecapMonthSheet: View {
    let year: Int
    let month: Int

    @EnvironmentObject private var library: PhotoLibrary
    @EnvironmentObject private var store: CatalogStore
    @Environment(\.dismiss) private var dismiss
    @State private var eventId: String?
    @State private var manual = false
    @State private var title = ""
    @State private var photo: String?
    @State private var hideName = false
    @State private var scope = 0

    private struct Item: Identifiable {
        let asset: PHAsset
        let label: String?
        var id: String { (label ?? "") + "|" + asset.localIdentifier }
    }
    @State private var ready = false

    var body: some View {
        let events = RecapPlan.events(store, library, year: year, month: month)
        let cands = candidates(events)
        SheetBody(title: "\(month)월", lead: "이 달을 대표할 행사와 사진 한 장") {
            Text("행사").font(.system(size: 13, weight: .bold)).foregroundStyle(Tone.g700)
            FlowLayout(spacing: 8) {
                ForEach(events.indices, id: \.self) { i in
                    let e = events[i].0
                    let photos = events[i].1
                    Chip(title: "\(e.isClosed ? "[클로즈드] " : "")\(e.name) · \(photos.count)장", on: !manual && eventId == e.id) {
                        manual = false
                        eventId = e.id
                        hideName = e.isClosed
                        if let p = photo, !photos.contains(where: { $0.localIdentifier == p }) { photo = nil }
                        scope = 0
                    }
                }
                Chip(title: "+ 직접 쓰기", on: manual) {
                    manual = true
                    eventId = nil
                    if scope == 0 { scope = 2 }
                }
            }
            if events.isEmpty, !manual {
                Text("이 달에 날짜가 잡힌 행사가 없어요. 직접 써서 추가할 수 있어요.").font(.system(size: 13)).foregroundStyle(Tone.g600)
            }
            if manual {
                Field(label: "제목", text: $title, placeholder: "예: 처음으로 산책한 날")
            }

            HStack {
                Text("대표 사진").font(.system(size: 13, weight: .bold)).foregroundStyle(Tone.g700)
                Spacer()
            }
            Segmented(items: scopes, selection: $scope)
            if cands.isEmpty {
                Text("고를 사진이 없어요").font(.system(size: 13)).foregroundStyle(Tone.g600)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
                    ForEach(Array(cands.prefix(300)), id: \.localIdentifier) { a in
                        Button { photo = a.localIdentifier } label: {
                            Color.clear
                                .aspectRatio(1, contentMode: .fit)
                                .overlay { Thumb(asset: a, side: 120) }
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay {
                                    if photo == a.localIdentifier {
                                        RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Tone.blue, lineWidth: 3)
                                    }
                                }
                                .overlay(alignment: .topTrailing) { SelectMark(on: photo == a.localIdentifier).frame(width: 24, height: 24).padding(6) }
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text(photo == nil ? "고르지 않으면 올린 사진 중 첫 장이 들어가요" : "올린 사진이 앞에 와요")
                    .font(.system(size: 12)).foregroundStyle(Tone.g600)
            }

            Toggle(isOn: $hideName) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("카드에서 가리기").font(.system(size: 15, weight: .bold)).foregroundStyle(Tone.g900)
                    Text("클로즈드 행사라면 켜 두세요. 이름과 사진 대신 자물쇠가 들어가요.").font(.system(size: 12)).foregroundStyle(Tone.g600)
                }
            }
            .tint(Tone.blue)

            HStack(spacing: 8) {
                Button("이 달 비우기") { save(skip: true) }.buttonStyle(FillButtonStyle())
                Button("\(month)월로 정하기") { save(skip: false) }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(manual ? title.trimmingCharacters(in: .whitespaces).isEmpty : eventId == nil)
            }
            if store.catalog.recaps?[String(year)]?.months[String(month)] != nil {
                Button("자동으로 되돌리기") {
                    store.updateRecap(year) { $0.months[String(month)] = nil }
                    dismiss()
                }
                .font(.system(size: 15, weight: .bold)).foregroundStyle(Tone.g600)
                .frame(maxWidth: .infinity).frame(height: 44)
            }
        }
        .onAppear(perform: load)
    }

    private var scopes: [SegItem<Int>] {
        var items = [SegItem(value: 1, title: "올린 것만"), SegItem(value: 2, title: "\(month)월 전체")]
        if !manual { items.insert(SegItem(value: 0, title: "이 행사"), at: 0) }
        return items
    }

    private func candidates(_ events: [(EventRecord, [PHAsset])]) -> [PHAsset] {
        let list: [PHAsset]
        switch scope {
        case 0: list = events.first { $0.0.id == eventId }?.1 ?? []
        case 1: list = RecapPlan.assets(library, year: year, month: month).filter { store.record(library.key(for: $0)).isUsed }
        default: list = RecapPlan.assets(library, year: year, month: month)
        }
        let used = list.filter { store.record(library.key(for: $0)).isUsed }
        let rest = list.filter { !store.record(library.key(for: $0)).isUsed }
        return used + rest
    }

    private func load() {
        guard !ready else { return }
        ready = true
        let slot = RecapPlan.slots(store, library, year: year)[month - 1]
        let saved = store.catalog.recaps?[String(year)]?.months[String(month)]
        switch slot.kind {
        case .event: eventId = slot.event?.id
        case .manual: manual = true; title = slot.title; scope = 2
        case .empty:
            eventId = RecapPlan.events(store, library, year: year, month: month).first?.0.id
            if eventId == nil { manual = true; scope = 2 }
        }
        photo = saved?.photo
        hideName = slot.hidden
    }

    private func save(skip: Bool) {
        let t = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(30))
        store.updateRecap(year) { r in
            r.months[String(month)] = skip
                ? RecapMonth(skip: true)
                : RecapMonth(event: manual ? nil : eventId, title: manual ? t : nil, photo: photo, hideName: hideName)
        }
        dismiss()
    }
}

/// 올해의 한 장 고르기 — 달마다 고른 사진, 올린 사진, 또는 그 해 사진 전부에서
struct RecapHeroSheet: View {
    let year: Int
    let slots: [RecapSlot]

    @EnvironmentObject private var library: PhotoLibrary
    @EnvironmentObject private var store: CatalogStore
    @Environment(\.dismiss) private var dismiss
    @State private var scope = 0

    var body: some View {
        let current = store.catalog.recaps?[String(year)]?.hero
        SheetBody(title: "올해의 한 장", lead: "카드 맨 위에 크게 들어갈 사진을 골라요") {
            Segmented(items: [SegItem(value: 0, title: "달마다 고른 것"), SegItem(value: 1, title: "올린 사진"), SegItem(value: 2, title: "올해 전체")],
                      selection: $scope)
            let list = candidates
            if list.isEmpty {
                Text(scope == 0 ? "먼저 달마다 사진을 골라 주세요" : "고를 사진이 없어요").font(.system(size: 14)).foregroundStyle(Tone.g600)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: scope == 0 ? 12 : 6) {
                ForEach(Array(list.prefix(600))) { item in
                    let a = item.asset
                    Button {
                        store.updateRecap(year) { $0.hero = a.localIdentifier }
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Color.clear
                                .aspectRatio(1, contentMode: .fit)
                                .overlay { Thumb(asset: a, side: 140) }
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay {
                                    if current == a.localIdentifier {
                                        RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Tone.blue, lineWidth: 3)
                                    }
                                }
                            if let label = item.label {
                                Text(label).font(.system(size: 13, weight: .bold)).foregroundStyle(Tone.g700)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            if current != nil {
                Button("자동으로 두기") {
                    store.updateRecap(year) { $0.hero = nil }
                    dismiss()
                }
                .font(.system(size: 15, weight: .bold)).foregroundStyle(Tone.g600)
                .frame(maxWidth: .infinity).frame(height: 44)
            }
        }
        .onAppear {
            // 지금 올해의 한 장이 달마다 고른 사진이 아니면 처음부터 전체를 보여 준다
            if let id = store.catalog.recaps?[String(year)]?.hero,
               !slots.contains(where: { $0.asset?.localIdentifier == id }) { scope = 2 }
        }
    }

    /// (사진, 아래 적을 글) — 최근 사진이 앞에
    private var candidates: [Item] {
        switch scope {
        case 0:
            return slots.compactMap { s in
                guard !s.hidden, let a = s.asset else { return nil }
                return Item(asset: a, label: "\(s.month)월")
            }
        default:
            var list = RecapPlan.assets(library, year: year)
            if scope == 1 { list = list.filter { store.record(library.key(for: $0)).isUsed } }
            return list.sorted { ($0.creationDate ?? .distantPast) > ($1.creationDate ?? .distantPast) }.map { Item(asset: $0, label: nil) }
        }
    }
}
