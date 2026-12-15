import SwiftUI
import UIKit

// 여러 화면이 같이 쓰는 부품

struct Avatar: View {
    let data: Data?
    let name: String
    var size: CGFloat = 44
    var round = true

    var body: some View {
        Group {
            if let data, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Text(String(name.replacingOccurrences(of: "@", with: "").replacingOccurrences(of: "#", with: "").prefix(1)).uppercased())
                    .font(.system(size: size * 0.38, weight: .bold))
                    .foregroundStyle(Tone.g700)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Tone.g400.opacity(0.28))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: round ? size / 2 : size * 0.27, style: .continuous))
        .accessibilityHidden(true)
    }
}

struct SectionHead<Trailing: View>: View {
    let title: String
    var count: String?
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title).font(.system(size: 17, weight: .bold)).foregroundStyle(Tone.g900)
            if let count { Text(count).font(.system(size: 14, weight: .medium)).foregroundStyle(Tone.g600) }
            Spacer()
            trailing()
        }
        .padding(.top, 14)
    }
}

extension SectionHead where Trailing == EmptyView {
    init(_ title: String, count: String? = nil) {
        self.init(title: title, count: count) { EmptyView() }
    }
}

/// 목록 한 줄 — 왼쪽 그림, 제목·부제, 오른쪽 값, 꺾쇠
struct ListRow<Lead: View>: View {
    let title: String
    var sub: String?
    var value: String?
    var chevron = true
    var tint: Color?
    /// 값(오른쪽 글자)을 스크린샷에서 가린다 — 클로즈드 행사 이름
    var secret = false
    @ViewBuilder var lead: () -> Lead

    var body: some View {
        HStack(spacing: 14) {
            lead()
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 16, weight: .bold)).foregroundStyle(tint ?? Tone.g900).lineLimit(1)
                if let sub, !sub.isEmpty {
                    Text(sub).font(.system(size: 13)).foregroundStyle(Tone.g600).lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            if let value { Text(value).font(.system(size: 14)).foregroundStyle(Tone.g600).hiddenInScreenshots(secret) }
            if chevron {
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(Tone.g400)
            }
        }
        .frame(minHeight: 52)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

extension ListRow where Lead == EmptyView {
    init(_ title: String, sub: String? = nil, value: String? = nil, chevron: Bool = true, tint: Color? = nil, secret: Bool = false) {
        self.init(title: title, sub: sub, value: value, chevron: chevron, tint: tint, secret: secret) { EmptyView() }
    }
}

/// 색이 있는 작은 알약 (카테고리·상태)
struct Pill: View {
    let text: String
    var color = "gray"

    var body: some View {
        let c = TagColor.pair(color)
        Text(text)
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(c.text)
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(c.fill, in: Capsule())
    }
}

/// 회색 면 카드
struct Card<Content: View>: View {
    var fill = Tone.fill
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0, content: content)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(fill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// 아래에서 올라오는 시트의 뼈대
struct SheetBody<Content: View>: View {
    let title: String
    var lead: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(title).font(.system(size: 22, weight: .bold)).foregroundStyle(Tone.g900).padding(.top, 32)
                if let lead { Text(lead).font(.system(size: 14)).foregroundStyle(Tone.g600) }
                content()
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Tone.bg)
        .presentationDragIndicator(.visible)
    }
}

/// 이름표 달린 입력칸
struct Field: View {
    let label: String
    @Binding var text: String
    var placeholder = ""
    var plain = false
    var multiline = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.system(size: 13, weight: .medium)).foregroundStyle(Tone.g700)
            Group {
                if multiline {
                    TextField(placeholder, text: $text, axis: .vertical).lineLimit(3...6)
                } else {
                    TextField(placeholder, text: $text)
                }
            }
            .font(.system(size: 16))
            .textInputAutocapitalization(plain ? .never : .sentences)
            .autocorrectionDisabled(plain)
            .padding(.horizontal, 14)
            .padding(.vertical, 14)
            .background(Tone.fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}

/// 날짜(없을 수도 있는) 고르기. 값은 "YYYY-MM-DD".
/// 날짜를 우리 글씨로 보여주고, 누르면 달력이 올라온다.
struct DayField: View {
    let label: String
    @Binding var day: String?
    @State private var picking = false

    private static let pretty: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.dateFormat = "yyyy.MM.dd (E)"
        return f
    }()

    var body: some View {
        HStack(spacing: 4) {
            Text(label).font(.system(size: 15)).foregroundStyle(Tone.g700)
            Spacer()
            Button {
                if day == nil { day = Day.today }
                picking = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "calendar").font(.system(size: 14, weight: .semibold))
                    Text(day.map { Self.pretty.string(from: Day.local($0)) } ?? "정하기")
                        .font(.system(size: 15, weight: .bold).monospacedDigit())
                }
                .foregroundStyle(day == nil ? Tone.blueText : Tone.g900)
                .padding(.horizontal, 14)
                .frame(height: 40)
                .background(day == nil ? Tone.blueFill : Tone.fill, in: Capsule())
            }
            .buttonStyle(.plain)
            if day != nil {
                IconButton(symbol: "xmark", label: "\(label) 지우기") { day = nil }
            }
        }
        .frame(minHeight: 48)
        .sheet(isPresented: $picking) {
            VStack(spacing: 8) {
                DatePicker(label, selection: Binding(get: { Day.local(day ?? Day.today) }, set: { day = Day.string($0) }),
                           displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .environment(\.locale, Locale(identifier: "ko_KR"))
                Button("완료") { picking = false }.buttonStyle(PrimaryButtonStyle())
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .presentationDetents([.height(480)])
            .presentationDragIndicator(.visible)
        }
    }
}

/// 켜고 끄는 줄
struct SwitchRow: View {
    let title: String
    var sub: String?
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 16, weight: .bold)).foregroundStyle(Tone.g900)
                if let sub { Text(sub).font(.system(size: 13)).foregroundStyle(Tone.g600) }
            }
        }
        .tint(Tone.green)
        .frame(minHeight: 52)
        .padding(.vertical, 4)
    }
}

/// 체크 표시가 있는 한 줄 (체크리스트·할 일)
struct CheckRow<Trailing: View>: View {
    let text: String
    let done: Bool
    var sub: String?
    let toggle: () -> Void
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            Button(action: toggle) {
                HStack(spacing: 12) {
                    Image(systemName: done ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 24))
                        .foregroundStyle(done ? Tone.green : Tone.g400)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(text)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(done ? Tone.g600 : Tone.g900)
                            .strikethrough(done, color: Tone.g400)
                        if let sub { Text(sub).font(.system(size: 12)).foregroundStyle(Tone.g600) }
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(done ? .isSelected : [])
            trailing()
        }
        .sensoryFeedback(.selection, trigger: done)
    }
}

extension CheckRow where Trailing == EmptyView {
    init(text: String, done: Bool, sub: String? = nil, toggle: @escaping () -> Void) {
        self.init(text: text, done: done, sub: sub, toggle: toggle) { EmptyView() }
    }
}

/// 작은 아이콘 버튼 (지우기·고정 등)
struct IconButton: View {
    let symbol: String
    let label: String
    var color = Tone.g600
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// 한 줄 입력 + 추가 버튼
struct AddLine: View {
    let placeholder: String
    let add: (String) -> Void
    @State private var text = ""

    var body: some View {
        HStack(spacing: 8) {
            TextField(placeholder, text: $text)
                .font(.system(size: 16))
                .onSubmit(submit)
                .padding(.horizontal, 14)
                .frame(height: 48)
                .background(Tone.fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            Button("추가", action: submit)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Tone.blueText)
                .frame(width: 60, height: 48)
                .background(Tone.blueFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .buttonStyle(.plain)
                .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private func submit() {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        add(value)
        text = ""
    }
}

struct EmptyNote: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 14))
            .foregroundStyle(Tone.g600)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, 22)
    }
}

// MARK: 토스트

/// 토스트 오른쪽 버튼 하나 (되돌리기 등)
struct ToastAction {
    let label: String
    let run: @MainActor () -> Void
}

@MainActor
final class Toaster: ObservableObject {
    static let shared = Toaster()
    @Published private(set) var text: String?
    @Published private(set) var action: ToastAction?
    private var hide: Task<Void, Never>?

    func show(_ message: String, action: ToastAction? = nil) {
        text = message
        self.action = action
        hide?.cancel()
        // 버튼이 있으면 누를 틈을 주려고 더 오래 둔다
        let wait: UInt64 = action == nil ? 2_200_000_000 : 5_500_000_000
        hide = Task { [weak self] in
            try? await Task.sleep(nanoseconds: wait)
            if !Task.isCancelled {
                self?.text = nil
                self?.action = nil
            }
        }
    }

    func runAction() {
        guard let action else { return }
        hide?.cancel()
        text = nil
        self.action = nil
        action.run()
    }
}

@MainActor
func toast(_ message: String) { Toaster.shared.show(message) }

/// 되돌릴 수 있는 일을 마친 뒤의 토스트. 부르기 전에 store.checkpoint() 로 찍어 둬야 한다.
/// 되돌린 뒤에도 한 단계 더 남아 있으면 다시 권한다.
@MainActor
func undoToast(_ message: String, _ store: CatalogStore) {
    Toaster.shared.show(message, action: ToastAction(label: "되돌리기") {
        guard store.undo() else { return }
        if store.canUndo { undoToast("되돌렸어요 · 한 번 더 되돌릴 수 있어요", store) } else { toast("되돌렸어요") }
    })
}

struct ToastHost: ViewModifier {
    @ObservedObject private var toaster = Toaster.shared

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let text = toaster.text {
                HStack(spacing: 12) {
                    Text(text)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Tone.g900)
                    if let action = toaster.action {
                        Button(action.label) { toaster.runAction() }
                            .font(.system(size: 14, weight: .heavy))
                            .foregroundStyle(Tone.blueText)
                            .frame(minHeight: 44)
                            .buttonStyle(.plain)
                    }
                }
                    .padding(.horizontal, 18)
                    .frame(minHeight: 44)
                    .liquidGlass()
                    .padding(.bottom, 96)
                    .padding(.horizontal, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .animation(.snappy(duration: 0.25), value: toaster.text)
    }
}

/// 이름 하나만 받는 알림창
struct NamePrompt: ViewModifier {
    let title: String
    var placeholder = "이름"
    var action = "만들기"
    @Binding var isPresented: Bool
    let done: (String) -> Void
    @State private var name = ""

    func body(content: Content) -> some View {
        content.alert(title, isPresented: $isPresented) {
            TextField(placeholder, text: $name)
            Button(action) {
                let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
                name = ""
                if !value.isEmpty { done(value) }
            }
            Button("취소", role: .cancel) { name = "" }
        }
    }
}

extension View {
    func namePrompt(_ title: String, placeholder: String = "이름", action: String = "만들기", isPresented: Binding<Bool>,
                    done: @escaping (String) -> Void) -> some View {
        modifier(NamePrompt(title: title, placeholder: placeholder, action: action, isPresented: isPresented, done: done))
    }

    /// 되돌릴 수 없는 동작 앞의 확인
    func confirm(_ title: String, message: String? = nil, action: String, isPresented: Binding<Bool>, run: @escaping () -> Void) -> some View {
        confirmationDialog(title, isPresented: isPresented, titleVisibility: .visible) {
            Button(action, role: .destructive, action: run)
            Button("취소", role: .cancel) {}
        } message: {
            if let message { Text(message) }
        }
    }
}

// MARK: 사진사 만들기 · 고치기

/// 새 사진사: 이름과 X 아이디를 한 번에. 아이디는 비워 둬도 된다.
/// 이름을 비우고 아이디만 쓰면 아이디를 이름으로 쓴다.
struct ShooterPrompt: ViewModifier {
    @Binding var isPresented: Bool
    var suggested: String?
    let done: (String) -> Void

    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented) {
            NewShooterSheet(suggested: suggested, done: done)
                .presentationDetents([.medium, .large])
        }
    }
}

/// 새 사진사 만들기. 아이디를 넣고 조회하면 프로필 사진이 오른쪽 위에 뜬다.
struct NewShooterSheet: View {
    var suggested: String?
    let done: (String) -> Void

    @EnvironmentObject private var store: CatalogStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var x = ""
    @State private var found: XLookupField.Found?

    var body: some View {
        SheetBody(title: "새 사진사", lead: "X 아이디는 비워 둬도 돼요.") {
            Field(label: "이름", text: $name)
            XLookupField(text: $x, found: $found)
            Button("만들기") {
                let handle = normX(x)
                if let id = store.createShooter(name: name, x: x) {
                    if let found, let handle, found.handle == handle {
                        store.edit { c in
                            if let i = c.shooters.firstIndex(where: { $0.id == id }) { c.shooters[i].avatar = found.data }
                        }
                    }
                    done(id)
                }
                dismiss()
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty && x.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .overlay(alignment: .topTrailing) { XLookupField.Corner(found: found, name: name) }
        .onAppear { if name.isEmpty, let suggested { name = suggested } }
    }
}

/// X 아이디 칸. 맨 오른쪽 "조회"를 누르면 프로필 사진을 받아 와 보여 준다.
struct XLookupField: View {
    struct Found: Equatable {
        let handle: String
        let data: Data
    }

    var label = "X 아이디 (선택)"
    @Binding var text: String
    @Binding var found: Found?

    @State private var busy = false
    @State private var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.system(size: 13, weight: .medium)).foregroundStyle(Tone.g700)
            HStack(spacing: 8) {
                TextField("@handle 또는 x.com/handle", text: $text)
                    .font(.system(size: 16))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit(look)
                Button(action: look) {
                    Group {
                        if busy { ProgressView().controlSize(.small) } else { Text("조회") }
                    }
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Tone.blueText)
                    .padding(.horizontal, 12)
                    .frame(minWidth: 52, minHeight: 32)
                    .background(Tone.blueFill, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(busy || text.trimmingCharacters(in: .whitespaces).isEmpty)
                .opacity(text.trimmingCharacters(in: .whitespaces).isEmpty ? 0.4 : 1)
            }
            .padding(.leading, 14)
            .padding(.trailing, 8)
            .frame(minHeight: 50)
            .background(Tone.fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            if let note {
                Text(note).font(.system(size: 13)).foregroundStyle(Tone.red)
            } else if let found, normX(text) == found.handle {
                Text("✓ @\(found.handle) 프로필을 찾았어요").font(.system(size: 13)).foregroundStyle(Tone.greenText)
            }
        }
        .onChange(of: text) { _, _ in note = nil }
    }

    private func look() {
        guard let handle = normX(text) else {
            note = "X 아이디 형식이 아니에요 (영문·숫자·밑줄 15자)"
            return
        }
        busy = true
        note = nil
        Task {
            do {
                let data = try await Avatars.fetch(x: handle, force: true)
                found = Found(handle: handle, data: data)
            } catch {
                found = nil
                note = (error as? Avatars.Failure)?.text ?? "프로필 사진을 받아오지 못했어요"
            }
            busy = false
        }
    }

    /// 시트 오른쪽 위에 띄우는 프로필 사진
    struct Corner: View {
        let found: Found?
        var current: Data? = nil
        let name: String

        var body: some View {
            if let data = found?.data ?? current {
                Avatar(data: data, name: name, size: 64)
                    .overlay(Circle().stroke(Tone.bg, lineWidth: 3))
                    .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
                    .padding(.top, 22)
                    .padding(.trailing, 20)
                    .transition(.scale.combined(with: .opacity))
                    .animation(.spring(duration: 0.35), value: found)
            }
        }
    }
}

extension View {
    /// 새 사진사 입력 시트. 만들어진(또는 같은 이름으로 이미 있던) 사진사 ID 를 돌려준다.
    func shooterPrompt(isPresented: Binding<Bool>, suggested: String? = nil, done: @escaping (String) -> Void) -> some View {
        modifier(ShooterPrompt(isPresented: isPresented, suggested: suggested, done: done))
    }

    /// 사진사 ID 가 들어오면 그 사진사의 정보 수정 시트를 띄운다 (꾹 눌러 고치기)
    func shooterEditor(_ id: Binding<String?>) -> some View {
        modifier(ShooterEditHost(id: id))
    }
}

extension CatalogStore {
    /// 이름·아이디로 사진사를 만든다. 같은 이름이 있으면 그 사진사를 쓰고, 아이디가 비어 있었으면 채운다.
    @discardableResult
    func createShooter(name rawName: String, x rawX: String) -> String? {
        var name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        var xText = rawX.trimmingCharacters(in: .whitespacesAndNewlines)
        // 예전처럼 이름 칸에 "@아이디"만 써도 된다
        if xText.isEmpty, name.hasPrefix("@") { xText = name }
        let handle = xText.isEmpty ? nil : normX(xText)
        if !xText.isEmpty, handle == nil { toast("X 아이디 형식이 아니에요 — 이름만 저장할게요") }
        if name.isEmpty { name = handle ?? "" }
        if name.hasPrefix("@"), let handle { name = handle }
        guard let id = addShooter(String(name.prefix(40)), x: handle) else { return nil }
        if let handle {
            var fill = false
            edit { c in
                if let i = c.shooters.firstIndex(where: { $0.id == id }), c.shooters[i].x == nil || c.shooters[i].avatar == nil {
                    if c.shooters[i].x == nil { c.shooters[i].x = handle }
                    fill = c.shooters[i].x == handle && c.shooters[i].avatar == nil
                }
            }
            if fill {
                refreshAvatar(x: handle) { [weak self] data in
                    self?.edit { c in
                        if let i = c.shooters.firstIndex(where: { $0.id == id }) { c.shooters[i].avatar = data }
                    }
                }
            }
        }
        return id
    }
}

/// 꾹 눌러 연 사진사 정보 수정 시트를 들고 있는다
struct ShooterEditHost: ViewModifier {
    @Binding var id: String?
    @EnvironmentObject private var store: CatalogStore

    private var entry: PeopleListView.Entry? {
        guard let id, let s = store.catalog.shooters.first(where: { $0.id == id && !$0.unknown }) else { return nil }
        let count = store.catalog.photos.values.filter { $0.shooter == id }.count
        return PeopleListView.Entry(id: s.id, name: s.name, x: s.x, role: nil, avatar: s.avatar, count: count, pattern: s.filePattern)
    }

    func body(content: Content) -> some View {
        content.sheet(item: Binding(get: { entry }, set: { if $0 == nil { id = nil } })) {
            EntitySheet(kind: .shooter, entry: $0).presentationDetents([.medium, .large])
        }
    }
}

/// 사진사 줄을 꾹 누르면 나오는 메뉴
struct ShooterContextMenu: ViewModifier {
    let shooter: Shooter?
    @Binding var editing: String?

    func body(content: Content) -> some View {
        if let s = shooter, !s.unknown {
            content.contextMenu {
                Button(s.x == nil ? "X 아이디 추가 · 정보 수정" : "사진사 정보 수정", systemImage: "pencil") { editing = s.id }
            }
        } else {
            content
        }
    }
}

extension View {
    func shooterMenu(_ shooter: Shooter?, editing: Binding<String?>) -> some View {
        modifier(ShooterContextMenu(shooter: shooter, editing: editing))
    }
}

// MARK: 스크린샷에서 가리기

/// 안에 든 화면을 스크린샷·화면 녹화·화면 미러링에서 빼는 상자.
/// 비밀번호 칸(isSecureTextEntry)이 쓰는 보호 층 안에 SwiftUI 화면을 넣는다 — 화면에는 그대로 보이고, 찍힌 결과에서는 비어 있다.
/// 보호 층을 못 찾는 iOS 에서는 그냥 보인다(가리지 못할 뿐 깨지지는 않는다).
struct ScreenshotProof<Content: View>: UIViewRepresentable {
    let content: Content

    final class Box {
        var host: UIHostingController<Content>?
    }

    func makeCoordinator() -> Box { Box() }

    func makeUIView(context: Context) -> UIView {
        let host = UIHostingController(rootView: content)
        host.view.backgroundColor = .clear
        host.sizingOptions = [.intrinsicContentSize]
        context.coordinator.host = host

        let field = UITextField()
        field.isSecureTextEntry = true
        let layer = field.subviews.first { String(describing: type(of: $0)).contains("CanvasView") } ?? field.subviews.first
        let container: UIView
        if let layer {
            layer.removeFromSuperview()
            layer.subviews.forEach { $0.removeFromSuperview() }
            container = layer
        } else {
            container = UIView()
        }
        container.backgroundColor = .clear
        container.isUserInteractionEnabled = false
        host.view.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: container.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.host?.rootView = content
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIView, context: Context) -> CGSize? {
        guard let host = context.coordinator.host else { return nil }
        let w = proposal.width ?? .infinity
        let h = proposal.height ?? .infinity
        let fit = host.sizeThatFits(in: CGSize(width: w, height: h))
        return CGSize(width: proposal.width.map { min($0, fit.width) } ?? fit.width,
                      height: proposal.height.map { min($0, fit.height) } ?? fit.height)
    }
}

/// on 이면 이 화면을 스크린샷에서 가린다. 안쪽 화면이 쓰는 앱 공용 객체를 그대로 넘겨준다.
struct ScreenshotHidden: ViewModifier {
    let on: Bool
    @EnvironmentObject private var library: PhotoLibrary
    @EnvironmentObject private var store: CatalogStore

    func body(content: Content) -> some View {
        if on {
            ScreenshotProof(content: content.environmentObject(library).environmentObject(store))
        } else {
            content
        }
    }
}

extension View {
    /// 클로즈드 행사 이름·사진처럼 찍히면 안 되는 것
    func hiddenInScreenshots(_ on: Bool = true) -> some View { modifier(ScreenshotHidden(on: on)) }
}

/// 메뉴(드롭다운) 줄 앞에 붙는 작은 프로필·로고 그림.
/// 메뉴는 그림을 단색으로 칠해 버려서, 원래 색을 지키도록 미리 둥글게 잘라 둔다.
enum MenuIcon {
    @MainActor private static var memo: [Int: UIImage] = [:]

    @MainActor @ViewBuilder
    static func image(_ data: Data?, round: Bool = true) -> some View {
        if let data, let img = make(data, round: round) {
            Image(uiImage: img)
        }
    }

    @MainActor
    private static func make(_ data: Data, round: Bool) -> UIImage? {
        var h = Hasher()
        h.combine(data)
        h.combine(round)
        let key = h.finalize()
        if let hit = memo[key] { return hit }
        guard let src = UIImage(data: data) else { return nil }
        let side: CGFloat = 30
        let out = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
            let rect = CGRect(x: 0, y: 0, width: side, height: side)
            (round ? UIBezierPath(ovalIn: rect) : UIBezierPath(roundedRect: rect, cornerRadius: 7)).addClip()
            let short = min(src.size.width, src.size.height)
            let scale = side / max(short, 1)
            let size = CGSize(width: src.size.width * scale, height: src.size.height * scale)
            src.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
        }.withRenderingMode(.alwaysOriginal)
        if memo.count > 300 { memo.removeAll() }
        memo[key] = out
        return out
    }
}
