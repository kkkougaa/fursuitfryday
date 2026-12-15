import SwiftUI

/// 설정 › 올린 사진 찾기. 처음 한 번 돌려서 이미 X 에 올린 사진에 사용 기록을 채운다.
struct PostedFinderView: View {
    @EnvironmentObject private var library: PhotoLibrary
    @EnvironmentObject private var store: CatalogStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var finder = PostedFinder()

    private var handle: String? { store.catalog.me.x.flatMap(normX) }

    var body: some View {
        NavigationStack {
            Group {
                switch finder.phase {
                case .idle, .failed: intro
                case .reading(let posts, let until):
                    progress("X 에 올린 글 읽는 중", "글 \(posts)개" + (until.map { " · \(Self.month($0))까지 봤어요" } ?? ""))
                case .comparing(let done, let total):
                    progress("앨범 사진과 비교 중", "\(done) / \(total)장")
                case .review: review
                case .applied(let n):
                    VStack(spacing: 16) {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 48)).foregroundStyle(Tone.green)
                        Text("\(n)장에 사용 기록을 남겼어요").font(.system(size: 17, weight: .bold)).foregroundStyle(Tone.g900)
                        Button("완료") { dismiss() }.buttonStyle(PrimaryButtonStyle()).padding(.horizontal, 40)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Tone.bg)
            .navigationTitle("올린 사진 찾기")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("닫기") {
                        finder.cancel()
                        dismiss()
                    }
                }
            }
        }
        .modifier(ToastHost())
        .onDisappear { finder.cancel() }
    }

    private var intro: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("X 에 올린 사진·영상을 앨범 사진과 비교해서, 이미 올린 사진에 사용 기록(트윗 링크)을 채워요. 처음 한 번만 하면 돼요.")
                    .font(.system(size: 15)).foregroundStyle(Tone.g700)
                Text("내가 직접 올린 글만 봐요. 리트윗은 빼요. 찾은 결과는 확인한 뒤에 적용해요.")
                    .font(.system(size: 13)).foregroundStyle(Tone.g600)
                if let last = UserDefaults.standard.object(forKey: "fff.posted.scanned") as? Date {
                    Text("지난번에 \(Day.dotted(Day.string(last)))에 찾았어요").font(.system(size: 13)).foregroundStyle(Tone.g600)
                }
                if case .failed(let why) = finder.phase {
                    Text(why).font(.system(size: 14, weight: .semibold)).foregroundStyle(Tone.amberText)
                        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Tone.amberFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                if let handle {
                    Button("@\(handle) 글에서 찾기") { finder.start(handle: handle, library: library, store: store) }
                        .buttonStyle(PrimaryButtonStyle())
                    Text("올린 글이 많으면 몇 분 걸려요. 끝날 때까지 앱을 열어 두세요.")
                        .font(.system(size: 13)).foregroundStyle(Tone.g600)
                } else {
                    Text("먼저 프로필 탭에서 내 프로필을 눌러 X 아이디를 넣어 주세요.")
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(Tone.amberText)
                }
            }
            .padding(20)
        }
    }

    private func progress(_ title: String, _ detail: String) -> some View {
        VStack(spacing: 12) {
            ProgressView()
            Text(title).font(.system(size: 16, weight: .bold)).foregroundStyle(Tone.g900)
            Text(detail).font(.system(size: 14)).foregroundStyle(Tone.g600)
            Text("앱을 열어 두세요").font(.system(size: 12)).foregroundStyle(Tone.g600)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var review: some View {
        let sure = finder.matches.filter(\.sure)
        let maybe = finder.matches.filter { !$0.sure }
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("글 \(finder.postCount)개에서 \(finder.matches.count)장을 찾았어요."
                     + (finder.stoppedAt.map { " X 가 중간에 응답하지 않아 \(Self.month($0))까지만 봤어요." } ?? ""))
                    .font(.system(size: 14)).foregroundStyle(Tone.g700)
                if finder.matches.isEmpty {
                    EmptyNote(text: "앨범에서 같은 사진을 찾지 못했어요.")
                }
                if !sure.isEmpty { group("거의 확실해요", sure) }
                if !maybe.isEmpty { group("비슷해요 — 확인해 주세요", maybe) }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button(finder.picked.isEmpty ? "고른 사진이 없어요" : "\(finder.picked.count)장에 사용 기록 남기기") {
                if let handle { finder.apply(handle: handle, library: library, store: store) }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(finder.picked.isEmpty)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(.bar)
        }
    }

    private func group(_ title: String, _ list: [PostedFinder.Match]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(title) · \(list.count)장").font(.system(size: 15, weight: .bold)).foregroundStyle(Tone.g900)
                Spacer()
                let all = Set(list.map(\.id))
                Button(all.isSubset(of: finder.picked) ? "모두 빼기" : "모두 고르기") {
                    if all.isSubset(of: finder.picked) { finder.picked.subtract(all) } else { finder.picked.formUnion(all) }
                }
                .font(.system(size: 14, weight: .bold))
            }
            ForEach(list) { m in row(m) }
        }
    }

    private func row(_ m: PostedFinder.Match) -> some View {
        let on = finder.picked.contains(m.id)
        return HStack(spacing: 10) {
            AsyncImage(url: m.image) { img in img.resizable().scaledToFill() } placeholder: { Tone.fill }
                .frame(width: 72, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            Image(systemName: "arrow.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Tone.g600)
            Group {
                if let asset = library.byId[m.localId] {
                    Thumb(asset: asset, side: 72)
                } else {
                    Tone.fill
                }
            }
            .frame(width: 72, height: 72)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(Day.dotted(Day.string(m.postDate))).font(.system(size: 14, weight: .semibold)).foregroundStyle(Tone.g800)
                Text("X 에 올림").font(.system(size: 12)).foregroundStyle(Tone.g600)
            }
            Spacer()
            SelectMark(on: on)
        }
        .padding(8)
        .background(Tone.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { if on { finder.picked.remove(m.id) } else { finder.picked.insert(m.id) } }
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    static func month(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month], from: date)
        return "\(c.year ?? 0)년 \(c.month ?? 0)월"
    }
}
