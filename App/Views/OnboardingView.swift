import SwiftUI

/// 처음 켠 사람에게 보여 주는 다섯 장짜리 안내. 화면 그림은 실제 화면을 줄여 그린 것이다.
struct OnboardingView: View {
    var done: () -> Void

    @State private var page = 0
    private let count = 5

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("\(page + 1) / \(count)")
                    .font(.system(size: 14, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Tone.g400)
                Spacer()
                if page < count - 1 {
                    Button("건너뛰기", action: done)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Tone.g600)
                }
            }
            .frame(height: 44)
            .padding(.horizontal, 24)

            TabView(selection: $page) {
                OnboardPage(title: "행사 사진,\n앨범 하나로 정리해요",
                            text: "사진첩에서 행사 사진을 모아 둔 앨범 하나만 골라요. 사진은 그대로 두고, 누가 어디서 찍었는지만 앱에 따로 기록해요.") {
                    MockAlbum()
                }.tag(0)
                OnboardPage(title: "행사별 · 사진사별 ·\n퍼슈트별로 모아 봐요",
                            text: "찍은 날짜와 카메라를 보고 \"이 사진들 그 행사 맞아요?\" 하고 먼저 물어봐요. 맞다고만 하면 한 번에 정리돼요.") {
                    MockHome()
                }.tag(1)
                OnboardPage(title: "사진마다\n행사와 사진사를 붙여요",
                            text: "사진을 열어 행사 · 사진사 · 퍼슈트를 고르면 끝. 사진사 이름을 꾹 누르면 X 아이디도 바로 넣을 수 있어요.") {
                    MockPhoto()
                }.tag(2)
                OnboardPage(title: "올렸으면\n사용 완료로 표시해요",
                            text: "작가 표기와 해시태그를 한 번에 복사하고, 올린 뒤엔 게시물 링크와 함께 사용 완료로 남겨요. 같은 사진을 또 올릴 일이 없어요.") {
                    MockUse()
                }.tag(3)
                OnboardPage(title: "다음 행사 준비부터\n연말 결산까지",
                            text: "다가오는 행사와 챙길 것을 적어 두고, 사진사가 보낸 공유 링크는 복사만 하면 바로 가져와요. 연말엔 한 해를 카드 한 장으로 남겨요.") {
                    MockPlan()
                }.tag(4)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .animation(.easeInOut(duration: 0.25), value: page)

            HStack(spacing: 6) {
                ForEach(0..<count, id: \.self) { i in
                    Capsule()
                        .fill(i == page ? Tone.blue : Tone.g400.opacity(0.4))
                        .frame(width: i == page ? 20 : 6, height: 6)
                }
            }
            .animation(.spring(duration: 0.3), value: page)
            .padding(.bottom, 18)

            Button(page < count - 1 ? "다음" : "시작하기") {
                if page < count - 1 { page += 1 } else { done() }
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        }
        .background(Tone.bg)
    }
}

/// 한 장: 위에 줄인 화면, 아래에 제목과 설명
private struct OnboardPage<Mock: View>: View {
    let title: String
    let text: String
    @ViewBuilder var mock: Mock

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 8)
            MockPhone { mock }
            Spacer(minLength: 20)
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
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
        }
    }
}

// MARK: - 줄인 화면 조각

/// 폰 테두리. 안쪽 화면은 위가 잘리고 아래는 흐려져 끝난다.
private struct MockPhone<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(.horizontal, 14)
            .padding(.top, 16)
            .frame(width: 264, height: 360, alignment: .top)
            .background(Tone.bg)
            .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 34, style: .continuous).stroke(Tone.g400.opacity(0.35), lineWidth: 1))
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [Tone.bg.opacity(0), Tone.bg], startPoint: .top, endPoint: .bottom)
                    .frame(height: 70)
                    .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 34, bottomTrailingRadius: 34, style: .continuous))
                    .allowsHitTesting(false)
            }
            .background(
                RoundedRectangle(cornerRadius: 34, style: .continuous)
                    .fill(Tone.fill)
                    .padding(-8)
            )
            .shadow(color: .black.opacity(0.06), radius: 20, y: 8)
            .accessibilityHidden(true)
    }
}

/// 사진 대신 쓰는 색 칸
private struct MockShot: View {
    var hue: Int = 0
    var corner: CGFloat = 8

    private static let pairs: [(Color, Color)] = [
        (Color(red: 0.98, green: 0.80, blue: 0.62), Color(red: 0.93, green: 0.55, blue: 0.45)),
        (Color(red: 0.70, green: 0.82, blue: 0.98), Color(red: 0.47, green: 0.58, blue: 0.93)),
        (Color(red: 0.78, green: 0.92, blue: 0.80), Color(red: 0.40, green: 0.72, blue: 0.60)),
        (Color(red: 0.93, green: 0.80, blue: 0.96), Color(red: 0.68, green: 0.52, blue: 0.88)),
        (Color(red: 0.99, green: 0.90, blue: 0.62), Color(red: 0.95, green: 0.68, blue: 0.30)),
    ]

    var body: some View {
        let p = Self.pairs[hue % Self.pairs.count]
        LinearGradient(colors: [p.0, p.1], startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay(Image(systemName: "pawprint.fill").font(.system(size: 14)).foregroundStyle(.white.opacity(0.55)))
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}

private struct MockSeg: View {
    let items: [String]
    var on = 0

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items.indices, id: \.self) { i in
                Text(items[i])
                    .font(.system(size: 10, weight: i == on ? .bold : .medium))
                    .foregroundStyle(i == on ? Tone.g900 : Tone.g600)
                    .frame(maxWidth: .infinity)
                    .frame(height: 24)
                    .background(i == on ? Tone.card : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .shadow(color: .black.opacity(i == on ? 0.06 : 0), radius: 2, y: 1)
            }
        }
        .padding(2)
        .background(Tone.fill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

private struct MockHeading: View {
    let text: String
    var size: CGFloat = 17

    var body: some View {
        Text(text)
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(Tone.g900)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 사진 정보의 한 줄 (이름 — 값)
private struct MockInfo: View {
    let label: String
    let value: String
    var accent = false

    var body: some View {
        HStack {
            Text(label).font(.system(size: 11)).foregroundStyle(Tone.g600)
            Spacer()
            Text(value).font(.system(size: 11, weight: .semibold)).foregroundStyle(accent ? Tone.blueText : Tone.g900)
        }
        .padding(.vertical, 8)
    }
}

// MARK: - 1. 앨범 고르기

private struct MockAlbum: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            MockHeading(text: "행사 사진을 모아 둘\n앨범을 골라요", size: 16)
                .padding(.top, 6)
            VStack(spacing: 6) {
                album("FursuitFriday", "1,284장", 0, picked: true)
                album("최근 항목", "8,930장", 1, picked: false)
                album("즐겨찾는 항목", "212장", 2, picked: false)
                album("스크린샷", "640장", 3, picked: false)
            }
        }
    }

    private func album(_ name: String, _ count: String, _ hue: Int, picked: Bool) -> some View {
        HStack(spacing: 10) {
            MockShot(hue: hue).frame(width: 38, height: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.system(size: 12, weight: .semibold)).foregroundStyle(Tone.g900)
                Text(count).font(.system(size: 10)).foregroundStyle(Tone.g600)
            }
            Spacer()
            Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 17))
                .foregroundStyle(picked ? Tone.blue : Tone.g400)
        }
        .padding(8)
        .background(picked ? Tone.blueFill : Tone.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - 2. 모아보기

private struct MockHome: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            MockHeading(text: "모아보기")

            VStack(alignment: .leading, spacing: 6) {
                Text("확인할 것").font(.system(size: 10, weight: .bold)).foregroundStyle(Tone.amberText)
                HStack(spacing: 3) {
                    ForEach(0..<4, id: \.self) { MockShot(hue: $0, corner: 5).frame(width: 30, height: 30) }
                }
                Text("06.14 에 찍힌 32장").font(.system(size: 10)).foregroundStyle(Tone.g600)
                Text("퍼리 페스타 사진인가요?").font(.system(size: 12, weight: .bold)).foregroundStyle(Tone.g900)
                HStack(spacing: 6) {
                    Text("맞아요").font(.system(size: 11, weight: .bold)).foregroundStyle(Tone.onBlue)
                        .frame(maxWidth: .infinity).frame(height: 26)
                        .background(Tone.blue, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    Text("아니에요").font(.system(size: 11, weight: .semibold)).foregroundStyle(Tone.g700)
                        .frame(maxWidth: .infinity).frame(height: 26)
                        .background(Tone.card, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
            .padding(10)
            .background(Tone.amberFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            HStack(spacing: 6) {
                MockSeg(items: ["행사별", "사진사별", "퍼슈트별"])
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Tone.g700)
                    .frame(width: 28, height: 28)
                    .background(Tone.fill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }

            VStack(spacing: 0) {
                row("퍼리 페스타 2026", "06.14 · 132장", 0)
                row("여름 퍼밋", "07.20 · 86장", 1)
                row("코믹 월드", "08.03 · 54장", 2)
            }
        }
    }

    private func row(_ name: String, _ sub: String, _ hue: Int) -> some View {
        HStack(spacing: 10) {
            MockShot(hue: hue).frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.system(size: 12, weight: .semibold)).foregroundStyle(Tone.g900)
                Text(sub).font(.system(size: 10)).foregroundStyle(Tone.g600)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(Tone.g400)
        }
        .padding(.vertical, 5)
    }
}

// MARK: - 3. 사진 한 장

private struct MockPhoto: View {
    var body: some View {
        VStack(spacing: 10) {
            MockShot(hue: 1, corner: 14)
                .frame(height: 150)
            VStack(spacing: 0) {
                MockInfo(label: "행사", value: "퍼리 페스타 2026")
                Divider()
                MockInfo(label: "사진사", value: "코우가", accent: true)
                    .background(alignment: .trailing) {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Tone.blueFill)
                            .padding(.horizontal, -8)
                            .padding(.vertical, 2)
                    }
                Divider()
                MockInfo(label: "퍼슈트", value: "모카 · 라떼")
            }
            .padding(.horizontal, 12)
            .background(Tone.fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(alignment: .bottomTrailing) {
                HStack(spacing: 6) {
                    Image(systemName: "at").font(.system(size: 11, weight: .bold))
                    Text("X 아이디 추가 · 정보 수정").font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(Tone.g900)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(Tone.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
                .offset(x: -6, y: 18)
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - 4. 사용 완료

private struct MockUse: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            MockHeading(text: "사용하기", size: 15)
            Text("#FursuitFriday #퍼슈트프라이데이\n📸 @kouga_photo")
                .font(.system(size: 11))
                .foregroundStyle(Tone.g800)
                .lineSpacing(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(Tone.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    Text("복사").font(.system(size: 10, weight: .bold)).foregroundStyle(Tone.blueText)
                        .padding(.horizontal, 8).frame(height: 22)
                        .background(Tone.blueFill, in: Capsule())
                        .padding(8)
                }
            Text("이미 올렸어요").font(.system(size: 13, weight: .bold)).foregroundStyle(Tone.g900)
                .padding(.top, 4)
            VStack(alignment: .leading, spacing: 4) {
                Text("게시물 링크").font(.system(size: 10, weight: .medium)).foregroundStyle(Tone.g700)
                Text("x.com/me/status/18…")
                    .font(.system(size: 11))
                    .foregroundStyle(Tone.g900)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(Tone.fill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 13))
                Text("이 링크로 사용 완료").font(.system(size: 13, weight: .bold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 40)
            .background(Tone.green, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
}

// MARK: - 5. 일정과 결산

private struct MockPlan: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "link.badge.plus").font(.system(size: 12, weight: .bold)).foregroundStyle(Tone.blue)
                VStack(alignment: .leading, spacing: 1) {
                    Text("복사한 링크가 있어요").font(.system(size: 11, weight: .bold)).foregroundStyle(Tone.g900)
                    Text("사진사 링크라면 바로 사진을 가져올게요").font(.system(size: 9)).foregroundStyle(Tone.g600)
                }
                Spacer(minLength: 0)
                Text("붙여넣기").font(.system(size: 10, weight: .bold)).foregroundStyle(Tone.onBlue)
                    .padding(.horizontal, 8).frame(height: 22)
                    .background(Tone.blue, in: Capsule())
            }
            .padding(10)
            .background(Tone.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .shadow(color: .black.opacity(0.10), radius: 8, y: 3)

            MockHeading(text: "일정", size: 15)
            VStack(alignment: .leading, spacing: 6) {
                Text("D-12").font(.system(size: 11, weight: .bold)).foregroundStyle(Tone.blueText)
                Text("가을 퍼슈트 데이").font(.system(size: 14, weight: .bold)).foregroundStyle(Tone.g900)
                Text("10.18 · 체크리스트 3/8").font(.system(size: 10)).foregroundStyle(Tone.g600)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Tone.card)
                        Capsule().fill(Tone.blue).frame(width: g.size.width * 3 / 8)
                    }
                }
                .frame(height: 5)
            }
            .padding(12)
            .background(Tone.blueFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            HStack(alignment: .firstTextBaseline) {
                Text("2026 결산").font(.system(size: 12, weight: .bold)).foregroundStyle(Tone.g900)
                Spacer()
                Text("카드 만들기").font(.system(size: 10, weight: .semibold)).foregroundStyle(Tone.blueText)
            }
            .padding(.top, 2)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 6), spacing: 4) {
                ForEach(0..<12, id: \.self) { i in
                    if [1, 5].contains(i) {
                        RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Tone.fill).aspectRatio(1, contentMode: .fit)
                    } else {
                        MockShot(hue: i, corner: 5).aspectRatio(1, contentMode: .fit)
                    }
                }
            }
        }
    }
}
