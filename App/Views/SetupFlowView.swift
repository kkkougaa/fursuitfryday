import SwiftUI

/// 처음 앨범을 고른 뒤 이어지는 준비 단계: 불러온 사진 확인 → 내 퍼슈트 등록 → 올린 사진 대조.
/// 다 끝나면 모아보기 위에 짧은 시작 안내를 띄운다.
struct SetupFlowView: View {
    var done: () -> Void

    @EnvironmentObject private var library: PhotoLibrary
    @EnvironmentObject private var store: CatalogStore
    @State private var step = 0

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { i in
                    Capsule()
                        .fill(i <= step ? Tone.blue : Tone.g400.opacity(0.3))
                        .frame(height: 4)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .animation(.easeInOut(duration: 0.25), value: step)

            Group {
                switch step {
                case 0: LoadedStep { step = 1 }
                case 1: SuitStep { step = 2 }
                default: PostedStep(done: done)
                }
            }
            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
            .animation(.snappy(duration: 0.3), value: step)
        }
        .background(Tone.bg)
    }
}

/// 단계 화면 공통 틀: 위에 제목·설명, 가운데 내용, 아래에 버튼
private struct StepFrame<Content: View, Bottom: View>: View {
    let title: String
    let text: String
    @ViewBuilder var content: Content
    @ViewBuilder var bottom: Bottom

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(title)
                            .font(.system(size: 26, weight: .bold))
                            .foregroundStyle(Tone.g900)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(text)
                            .font(.system(size: 16))
                            .lineSpacing(3)
                            .foregroundStyle(Tone.g600)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, 28)
                    content
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            VStack(spacing: 4) { bottom }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
        }
    }
}

// MARK: - 1. 불러온 사진

private struct LoadedStep: View {
    let next: () -> Void
    @EnvironmentObject private var library: PhotoLibrary

    var body: some View {
        StepFrame(title: "\(library.all.count.formatted())장을 불러왔어요!",
                  text: "앞으로 사진 앱에서 \"\(library.sourceTitle)\" 앨범에 넣는 사진은 자동으로 불러와요. 사진은 그대로 두고, 누가 어디서 찍었는지만 앱에 기록해요.") {
            let recent = Array(library.all.sorted { ($0.creationDate ?? .distantPast) > ($1.creationDate ?? .distantPast) }.prefix(12))
            if recent.isEmpty {
                EmptyNote(text: "아직 앨범이 비어 있어요. 나중에 사진을 넣거나, 아래 + 버튼으로 바로 넣을 수 있어요.")
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 4), spacing: 3) {
                    ForEach(recent, id: \.localIdentifier) { a in
                        Color.clear
                            .aspectRatio(1, contentMode: .fit)
                            .overlay { Thumb(asset: a, side: 100) }
                            .clipped()
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        } bottom: {
            Button("다음", action: next).buttonStyle(PrimaryButtonStyle())
        }
    }
}

// MARK: - 2. 내 퍼슈트

private struct SuitStep: View {
    let next: () -> Void
    @EnvironmentObject private var store: CatalogStore
    @State private var name = ""
    @State private var x = ""
    @State private var found: XLookupField.Found?

    var body: some View {
        StepFrame(title: "내 퍼슈트를 등록해요",
                  text: "캐릭터가 여럿이면 하나씩 다 넣어 주세요. X 아이디를 넣으면 프로필 사진도 받아 오고, 사진에 같이 찍힌 퍼슈트로 고를 수 있어요.") {
            ForEach(store.catalog.suits) { s in
                HStack(spacing: 12) {
                    Avatar(data: s.avatar, name: s.name, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.name).font(.system(size: 16, weight: .bold)).foregroundStyle(Tone.g900)
                        Text(s.x.map { "@" + $0 } ?? "X 아이디 없음").font(.system(size: 13)).foregroundStyle(Tone.g600)
                    }
                    Spacer()
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Tone.green)
                }
                .padding(12)
                .background(Tone.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    Text(store.catalog.suits.isEmpty ? "첫 퍼슈트" : "하나 더 추가")
                        .font(.system(size: 15, weight: .bold)).foregroundStyle(Tone.g900)
                    Spacer()
                    if let found {
                        Avatar(data: found.data, name: name, size: 44)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .animation(.spring(duration: 0.35), value: found)
                Field(label: "이름", text: $name, placeholder: "예: 모카")
                XLookupField(text: $x, found: $found)
                Button(store.catalog.suits.isEmpty ? "등록하기" : "추가하기", action: add)
                    .buttonStyle(FillButtonStyle())
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(16)
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Tone.g400.opacity(0.4), lineWidth: 1))
        } bottom: {
            Button(store.catalog.suits.isEmpty ? "나중에 할게요" : "다음") {
                // 입력하다 만 게 있으면 같이 넣는다
                if !name.trimmingCharacters(in: .whitespaces).isEmpty { add() }
                next()
            }
            .buttonStyle(PrimaryButtonStyle())
        }
    }

    private func add() {
        let title = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        guard !title.isEmpty else { return }
        let handle = normX(x)
        if !x.trimmingCharacters(in: .whitespaces).isEmpty, handle == nil {
            toast("X 아이디 형식이 아니에요 (영문·숫자·밑줄 15자)")
            return
        }
        // 사진에 붙는 건 짝이 되는 '퍼슈트(사람)' 항목이다
        var person = Person(name: title)
        person.x = handle
        var suit = Suit(name: title, personId: person.id)
        suit.x = handle
        let photo = (found != nil && found?.handle == handle) ? found?.data : nil
        person.avatar = photo
        suit.avatar = photo
        store.edit { c in
            c.people.append(person)
            c.suits.append(suit)
            // 처음 넣은 아이디는 내 프로필 아이디로도 쓴다 (올린 사진 대조에 쓰인다)
            if c.me.x == nil, let handle { c.me.x = handle }
            if c.me.nick.isEmpty { c.me.nick = title }
        }
        if photo == nil, let handle {
            let suitId = suit.id, personId = person.id
            refreshAvatar(x: handle) { data in
                store.edit { c in
                    if let i = c.suits.firstIndex(where: { $0.id == suitId }) { c.suits[i].avatar = data }
                    if let i = c.people.firstIndex(where: { $0.id == personId }) { c.people[i].avatar = data }
                }
            }
        }
        name = ""
        x = ""
        found = nil
    }
}

// MARK: - 3. 올린 사진 대조

private struct PostedStep: View {
    let done: () -> Void
    @EnvironmentObject private var store: CatalogStore
    @State private var finding = false
    @State private var pick: String?

    private var handles: [String] {
        var out: [String] = []
        for h in [store.catalog.me.x] + store.catalog.suits.map(\.x) {
            if let h, !out.contains(where: { $0.caseInsensitiveCompare(h) == .orderedSame }) { out.append(h) }
        }
        return out
    }

    var body: some View {
        let list = handles
        let chosen = pick ?? list.first
        StepFrame(title: "X 에 올린 사진을\n대조할게요",
                  text: "X 계정에 올린 사진을 앨범 사진과 비교해서, 이미 올린 사진에 \"사용함\" 기록과 게시물 링크를 채워요. 결과는 확인한 다음에 적용돼요.") {
            if list.isEmpty {
                EmptyNote(text: "등록한 X 아이디가 없어요. 대조는 나중에 설정 › 올린 사진 찾기에서 할 수 있어요.")
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("대조할 계정").font(.system(size: 13, weight: .medium)).foregroundStyle(Tone.g700)
                    FlowLayout(spacing: 8) {
                        ForEach(list, id: \.self) { h in
                            Chip(title: "@" + h, on: h == chosen) { pick = h }
                        }
                    }
                }
            }
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "lightbulb.fill").foregroundStyle(Tone.amber)
                Text("SNS 에 올린 사진과 비교할 필요가 없으면 건너뛰어도 돼요. 언제든 설정 › 올린 사진 찾기에서 다시 할 수 있어요.")
                    .font(.system(size: 14)).foregroundStyle(Tone.amberText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Tone.amberFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        } bottom: {
            if let chosen {
                Button("확인하기") {
                    // 찾기 화면은 내 프로필 아이디를 쓴다
                    store.edit { $0.me.x = chosen }
                    finding = true
                }
                .buttonStyle(PrimaryButtonStyle())
            }
            Button("건너뛰기", action: done)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Tone.g600)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
        }
        .fullScreenCover(isPresented: $finding, onDismiss: done) { PostedFinderView() }
    }
}

// MARK: - 모아보기 시작 안내

/// 준비를 마친 뒤 모아보기 맨 위에 뜨는 짧은 안내. 닫으면 다시 안 뜬다.
struct StartTips: View {
    @AppStorage("fff.tips.home") private var show = false
    @State private var addingEvent = false

    var body: some View {
        if show {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("이렇게 시작해 보세요").font(.system(size: 16, weight: .bold)).foregroundStyle(Tone.g900)
                    Spacer()
                    Button {
                        withAnimation(.snappy) { show = false }
                    } label: {
                        Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Tone.g600)
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("안내 닫기")
                }
                Button { addingEvent = true } label: {
                    tip("calendar.badge.plus", "행사 추가하기", "다녀온·갈 행사를 넣으면 날짜로 사진을 묶어 물어봐요")
                }
                .buttonStyle(.plain)
                NavigationLink(value: Route.shooters) {
                    tip("camera.fill", "사진사 추가하기", "X 아이디를 넣고 조회하면 프로필도 같이 받아요")
                }
                .buttonStyle(.plain)
                tip("plus.circle.fill", "사진 넣기", "오른쪽 아래 + 로 사진이나 공유 링크를 바로 넣어요", chevron: false)
                tip("checkmark.bubble.fill", "확인할 것 답하기", "\"이 사진들 그 행사 맞아요?\"에 맞다고만 하면 정리돼요", chevron: false)
            }
            .padding(16)
            .background(Tone.blueFill, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .sheet(isPresented: $addingEvent) { EventSheet(editing: nil) }
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }

    private func tip(_ icon: String, _ title: String, _ text: String, chevron: Bool = true) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Tone.onBlue)
                .frame(width: 34, height: 34)
                .background(Tone.blue, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 15, weight: .bold)).foregroundStyle(Tone.g900)
                Text(text).font(.system(size: 13)).foregroundStyle(Tone.g700)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            if chevron {
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Tone.g400)
            }
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}
