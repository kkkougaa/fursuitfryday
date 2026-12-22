import SwiftUI

/// 설정 › 자동 백업 — 날마다 남겨 둔 사본을 보고, 하나를 골라 그때 기록으로 되돌린다.
struct AutoBackupView: View {
    @EnvironmentObject private var store: CatalogStore
    @EnvironmentObject private var library: PhotoLibrary
    @State private var copies: [AutoBackup.Copy] = []
    @State private var picked: Picked?

    private struct Picked {
        let copy: AutoBackup.Copy
        let catalog: Catalog
    }

    var body: some View {
        List {
            Section {
                if copies.isEmpty {
                    Text("아직 사본이 없어요. 앱을 여는 날마다 하나씩 생겨요.")
                        .font(.system(size: 15)).foregroundStyle(Tone.g600)
                }
                ForEach(copies) { copy in
                    Button { pick(copy) } label: {
                        HStack {
                            Text(title(copy)).font(.system(size: 16)).foregroundStyle(Tone.g900)
                            Spacer(minLength: 8)
                            Text(ByteCountFormatter.string(fromByteCount: Int64(copy.bytes), countStyle: .file))
                                .font(.system(size: 15)).foregroundStyle(Tone.g600)
                        }
                    }
                }
            } footer: {
                Text("하루에 한 번, 앱을 처음 열 때의 기록을 남겨요. 바뀐 게 없는 날은 건너뛰고 최근 \(AutoBackup.keep)개만 둬요.\n앱을 지우면 사본도 같이 사라져요. 폰을 바꾸거나 앱을 새로 깔 때는 ‘기록 내보내기’를 써 주세요.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("자동 백업")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: refresh)
        .confirm("이 기록으로 되돌릴까요?", message: message, action: "되돌리기",
                 isPresented: Binding(get: { picked != nil }, set: { if !$0 { picked = nil } })) {
            if let picked { restore(picked.catalog) }
            picked = nil
        }
    }

    private var message: String {
        guard let picked else { return "" }
        return "\(title(picked.copy)) · 사진 기록 \(picked.catalog.photos.count)장 · 행사 \(picked.catalog.events.count)개. "
            + "그 뒤에 고친 내용은 사라져요. 지금 기록은 ‘되돌리기 직전’으로 남겨 둘게요. 사진 자체는 그대로예요."
    }

    private func title(_ copy: AutoBackup.Copy) -> String {
        guard let day = copy.day else { return "되돌리기 직전" }
        return day == Day.today ? "\(Day.dotted(day)) (오늘)" : Day.dotted(day)
    }

    private func refresh() { copies = AutoBackup.list(in: AutoBackup.folder) }

    private func pick(_ copy: AutoBackup.Copy) {
        guard let catalog = AutoBackup.read(copy) else {
            toast("이 사본은 읽지 못했어요")
            return
        }
        picked = Picked(copy: copy, catalog: catalog)
    }

    private func restore(_ catalog: Catalog) {
        // 지금 기록을 못 남기면 되돌리지 않는다
        guard AutoBackup.writeBeforeRestore(store.catalog, in: AutoBackup.folder) else {
            toast("지금 기록을 남기지 못해 되돌리지 않았어요")
            return
        }
        store.restore(catalog)
        library.adoptKeys()
        refresh()
        toast("기록을 되돌렸어요")
    }
}
