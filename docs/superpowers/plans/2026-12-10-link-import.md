# 링크에서 가져오기 + 홈 후보 줄 끄기 + 저장 순서 제안 — 구현 계획

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**목표:** 공유 링크(구글·네이버·아마존)에서 골라 받아 사진첩 앨범에 넣고 사진사·행사까지 붙인다. 여기에 형이 추가로 요청한 두 가지를 함께 넣는다. 하나는 홈의 "업로드 후보 n장" 줄을 끄는 설정이고, 다른 하나는 저장 순서가 가까운 사진을 보고 행사·사진사를 제안하는 기능이다.

**구조:** 공급처마다 `LinkSource` 를 하나씩 둔다. 이들이 목록·미리보기·원본 주소를 만든다. 고르기 상태, 분석, 저장은 `LinkImporter`(ObservableObject)가 맡는다. 화면은 `LinkImportView` 하나에 모은다. 저장 순서는 앨범을 정렬 없이 읽은 순서(= 앨범에 넣은 순서)를 쓴다.

**기술:** SwiftUI, Photos, Vision(기존 SuitMatcher), URLSession. 외부 의존성은 없다.

**설계:** `docs/superpowers/specs/2026-12-10-link-import-design.md`

## 전체 제약

- iOS 17 이상, 아이폰 전용. 새 패키지를 추가하지 않는다.
- **기록 파일(Catalog·Opts)에 새로 넣는 칸은 전부 옵셔널이다.** 합성 Decodable 은 키가 없으면 실패한다. 그러면 기존 기록 파일을 못 읽는다.
- 화면 문구는 한국어로 쓰고, 기존 말투("~해요")를 따른다.
- 사진 파일은 고치지 않는다. 새로 저장하고 앨범에 넣기만 한다.
- 테스트 대상(target)이 없다. 맥도 없다. 그래서 각 작업의 확인은 다음 두 가지다.
  - **CI 컴파일 통과:** `git push` 하면 `.github/workflows/build.yml` 이 돈다.
  - 공급처 요청은 `tools/probe-links.sh` 의 `curl` 재현으로 확인한다.

## 검토할 때 볼 것

1. 링크가 **빈 폴더**이거나 사진이 0장 → "가져올 사진이 없어요". 빈 격자를 띄우지 않는다.
2. **따라가는 곳이 폴더**(앨범 아님) → 저장 전에 막고, 기존 안내 문구를 보여 준다.
3. 받는 중 **한 장 실패** → 나머지는 계속 받는다. 끝나면 실패 수와 "다시 시도"를 보여 준다.
4. **본보기가 없는 첫 사용자** → 퍼슈트 구역 대신 안내 문구를 띄우고, 화면은 정상으로 보인다.
5. 저장 순서 제안: 앞뒤 이웃이 서로 다른 값이면 **제안하지 않는다**(틀린 제안보다 침묵).

---

### 작업 1: 기록 파일 새 칸 + 홈 후보 줄 끄기

**파일:** 수정 `App/Model/Catalog.swift`, `App/Views/HomeView.swift:207`, `App/Views/SettingsView.swift:50`

**인터페이스:**
- 만드는 것:
  - `Opts.plannedStrip: Bool?`. nil 은 켬. 읽을 때는 `opts.showPlanned: Bool { plannedStrip ?? true }`.
  - `Catalog.imported: [String: String]?`. "공급처:파일ID" → 사진 키.
  - `Catalog.linkShooters: [String: String]?`. "공급처:폴더ID" 또는 "공급처:owner:ID" → 사진사 ID.
  - `CatalogStore.remember(imported: [String: String], links: [String], shooter: String?)`

- [ ] 세 칸을 추가한다. `merge` 는 두 사전을 합친다(newer 우선).
- [ ] `HomeView` 의 업로드 후보 줄을 `store.catalog.opts.showPlanned` 일 때만 그린다.
- [ ] `SettingsView` "표시" 구역의 금요일 블록 아래에 "업로드 후보 줄" 토글을 넣는다. 아이콘은 `tray.full.fill`, 색은 `"teal"`.
- [ ] 푸시해서 CI 컴파일 통과를 확인하고 커밋한다.

### 작업 2: 저장 순서로 행사·사진사 제안

**파일:** 수정 `App/Model/PhotoLibrary.swift`(fetch), `App/Views/HomeView.swift`(Suggestion)

**인터페이스:**
- 만드는 것:
  - `PhotoLibrary.addedOrder: [String: Int]`. 로컬 ID → 앨범에 넣은 순서. 폴더면 앨범마다 따로 매기되, 앨범 사이에는 1000 칸을 띄운다.
  - `Suggestion.Kind.near(field: NearField, valueId: String)`. `enum NearField { case event, shooter }`

- [ ] `fetch` 에서 같은 앨범을 정렬 없이(`sortDescriptors` 없음) 한 번 더 읽어 순서를 매긴다.
- [ ] `compute` 에 이웃 규칙을 추가한다.
  - 빈칸(행사 또는 사진사)인 사진마다, 저장 순서로 앞뒤 **6칸 안에서** 그 칸이 채워진 이웃을 가까운 순으로 **앞 2장, 뒤 2장까지** 모은다.
  - 모은 이웃이 **2장 이상이고 값이 전부 같으면** 그 값을 제안한다.
  - 같은 (칸, 값) 끼리 한 카드로 묶는다. id 는 `"near:event→{id}"` 또는 `"near:shooter→{id}"` 이다. 사진이 1장이어도 띄운다(형이 놓치는 게 1~2장이라서).
  - 사진사 이웃에서 `unknown` 사진사는 제외한다.
  - 문구: 이유는 "앞뒤로 저장한 사진이 전부 ○○", 질문은 "○○ 사진인가요?"(행사) / "○○ 사진사가 찍은 사진인가요?"(사진사).
- [ ] `accept` 에서 `.near` 를 처리한다. 빈칸만 채운다(기존 규칙과 같음).
- [ ] 이미 날짜·카메라 제안에 들어간 사진도 이웃 제안에 겹쳐 나올 수 있다. 이건 허용한다. 하나를 수락하면 빈칸이 채워져서 다른 쪽은 다음 계산 때 사라진다.
- [ ] CI 통과를 확인하고 커밋한다.

### 작업 3: 사진 한 장 저장 함수 떼어 내기

**파일:** 수정 `App/Model/PhotoLibrary.swift`

**인터페이스:**
- 만드는 것: `func save(file: URL, name: String, isVideo: Bool) async -> String?`. 새 사진의 로컬 ID 를 돌려주고, 실패하면 nil. `func requireAlbum() throws -> String`(앨범 ID, 아니면 `AlbumError.notAlbum`).
- [ ] `importFiles` 가 이 두 함수를 쓰도록 바꾼다. 동작은 바뀌지 않는다.
- [ ] CI 통과를 확인하고 커밋한다.

### 작업 4: 공급처 읽기 (구글·네이버·아마존)

**파일:** 생성 `App/Model/LinkImport/LinkSource.swift`, `GoogleDriveSource.swift`, `MyboxSource.swift`, `AmazonPhotosSource.swift`, `tools/probe-links.sh`

**인터페이스:**
```swift
struct RemoteItem: Identifiable, Hashable {
    let id: String            // 공급처 안의 파일 ID
    let name: String
    let size: Int64?
    let takenAt: Date?
    let isVideo: Bool
    let thumbURL: URL
    let folder: String?       // 하위 폴더 이름
}
struct RemoteListing {
    let provider: String      // "gdrive" | "mybox" | "amazon"
    let title: String         // 폴더/모음 이름
    let folderKey: String     // "공급처:폴더ID"
    let ownerKey: String?     // "공급처:owner:ID"
    let ownerName: String?
    let items: [RemoteItem]
}
protocol LinkSource: Sendable {
    func list() async throws -> RemoteListing
    func thumbnail(_ item: RemoteItem) async throws -> Data
    func download(_ item: RemoteItem, to dir: URL) async throws -> URL
}
enum LinkError: Error { case unsupported, notFound, password, blocked, expired, empty, network; var text: String }
enum LinkSources { static func make(for raw: String) async throws -> any LinkSource }
```
- [ ] `tools/probe-links.sh` 를 만든다. 링크 하나를 받아 설계 문서 표의 요청 순서대로 `curl` 하고, 장수와 첫 파일 원본의 크기를 찍는다. 아까 받은 링크 세 개로 돌려서 통과하는지 본다.
- [ ] 세 공급처를 설계 문서 표 그대로 구현한다.
  - 네이버는 자기 `URLSession`(쿠키 저장소 포함)을 쓴다. 모든 요청에 `Referer: https://mybox.naver.com/` 를 붙인다. 열 때 accessCount PATCH 를 한 번 보낸다.
  - 구글은 HTML 에서 `file/d/{id}` 와 `flip-entry-title` 을 짝짓는다. 하위 폴더는 끝까지 따라간다. 원본 응답이 `text/html` 이면 확인 폼(`confirm`, `uuid`)을 뽑아 한 번 더 요청한다.
  - 아마존은 링크의 호스트(`amazon.co.jp` 등)를 그대로 쓴다. 200장씩 `offset` 으로 넘긴다.
  - 영상 판별: 확장자(mp4, mov, m4v) 또는 `contentType` 이 video 인지 본다.
- [ ] `make(for:)` 는 다음 순서로 가른다.
  - `naver.me` 는 리다이렉트를 따라간 최종 주소로 판단한다.
  - `drive.google.com` 이면 구글이다. `/drive/folders/`, `/file/d/`, `open?id=` 를 다 받는다.
  - 호스트에 `amazon.` 이 있고 경로에 `/share/` 가 있으면 아마존이다.
  - 나머지는 `unsupported` 다.
- [ ] CI 통과를 확인하고 커밋한다.

### 작업 5: 퍼슈트 점수 — 그림 직접 받기

**파일:** 수정 `App/Model/SuitMatcher.swift`

**인터페이스:**
- 만드는 것: `func mineScore(_ image: CGImage, suits: [String]) -> Float?`. 내 퍼슈트 중 하나로 추천 기준을 통과하면 거리를 돌려주고(작을수록 닮음), 아니면 nil. `func ready(for suits: [String]) -> Bool`(본보기 3장 이상인 퍼슈트가 하나라도 있는가).
- 퍼슈트 ID 는 `Suit.personId`(기록의 `people` 에 들어가는 ID)를 쓴다.
- [ ] 기존 `prints(localId)` 안의 "그림 → 조각별 특징값" 부분을 `prints(image: CGImage)` 로 떼어 내서 함께 쓴다. 기준(한계·2등 차이·거절 기억)은 `suggest` 와 똑같이 적용한다.
- [ ] CI 통과를 확인하고 커밋한다.

### 작업 6: 가져오기 상태 관리 (`LinkImporter`)

**파일:** 생성 `App/Model/LinkImport/LinkImporter.swift`

**인터페이스:**
```swift
@MainActor final class LinkImporter: ObservableObject {
    enum Phase { case idle, reading, choosing, saving(done: Int, total: Int), finished(saved: Int, failed: [RemoteItem]), failed(String) }
    @Published var phase: Phase
    @Published private(set) var listing: RemoteListing?
    @Published var picked: Set<String>
    @Published private(set) var mine: [String]          // 내 퍼슈트로 보이는 항목 ID, 닮은 순
    @Published private(set) var analyzed: Int
    @Published private(set) var thumbs: [String: UIImage]
    @Published var shooterId: String?
    @Published var eventId: String?
    var already: Set<String>                             // 이미 받은 항목 ID
    var allPicked: Bool { get set }                      // 전부 받기 스위치
    func open(_ link: String, library: PhotoLibrary, store: CatalogStore) async
    func save(library: PhotoLibrary, store: CatalogStore) async
    func cancel()
}
```
- [ ] `open`: 목록을 읽는다. 그다음 `already` 를 계산한다(`imported` 키에 있는가). 미리보기를 동시에 4장씩 받으면서 `mineScore` 로 `mine` 을 채운다. 마지막으로 사진사·행사를 미리 채운다(설계 문서의 "자동으로 채우기" 순서 그대로).
- [ ] `save`: `requireAlbum()` 을 확인한다. 고른 항목을 동시에 2장씩 받아 `library.save` 한다. 저장하면 바로 `store.update(["local:"+id]) { event, shooter }` 와 `remember` 를 부른다. 화면 꺼짐을 막고, 끝나면 푼다. 시작 전에 남은 용량(`volumeAvailableCapacityForImportantUsage`)이 예상 크기보다 작으면 `failed("저장 공간이 모자라요 …")` 로 끝낸다.
- [ ] CI 통과를 확인하고 커밋한다.

### 작업 7: 화면 + 입구

**파일:** 생성 `App/Views/LinkImportView.swift`. 수정 `App/Views/PhotosView.swift`(툴바), `App/Views/SettingsView.swift`("파일에서 사진 가져오기" 아래)

- [ ] 입력 단계: 링크 입력칸, `PasteButton`, [불러오기]. 실패하면 오류 문구와 함께 [브라우저에서 열기](`openURL`)를 보여 주고, 가능하면 [파일에서 가져오기]도 안내한다.
- [ ] 고르기 단계: 설계 문서의 그림대로 만든다.
  - 머리에 제목·장수·공급처를 두고, 사진사·행사 고르기를 둔다(기존 고르기 시트 재사용).
  - "내 퍼슈트로 보여요" 구역과 [이것만 고르기], 그 아래 "나머지" 구역(분석 진행 표시)을 둔다.
  - 3열 격자. 탭하면 고르기, 길게 누르면 크게 보기.
  - "받음" 표시는 흐리게 한다.
  - 아래 막대: 전부 받기 토글, [n장 저장 · 약 nMB].
- [ ] 저장 단계: 진행 막대, 취소, "앱을 열어 두세요" 안내. 끝나면 결과와 [다시 시도](실패분만 골라 둔 채 저장 다시)를 보여 준다.
- [ ] 입구 두 곳에 같은 시트를 연다. 아이콘은 `link.badge.plus`.
- [ ] CI 통과를 확인하고 커밋한다.

### 작업 8: 마무리

- [ ] README "구조"에 새 파일을 적고, "웹 버전과 다른 점"에 링크 가져오기 한 줄을 넣는다.
- [ ] 전체 브랜치를 한 번 검토한다. 그다음 푸시하고 CI 통과를 확인한다.
- [ ] 형이 TestFlight 에서 확인할 목록을 정리해 전달한다(설계 문서 "확인 방법").
