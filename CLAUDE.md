# CLAUDE.md

yj-apps 모노레포 공통 규약. 앱별 아키텍처·명령은 `Apps/<앱>/CLAUDE.md` 를 본다.

## 저장소 구조

```
yj-apps/
├─ Packages/YJKit/       공용 인프라 패키지 (WorkoutCore / WorkoutUI / WorkoutShareUI / ConnectivityCore / PersistenceCore)
├─ Apps/GolfCounter/     GolfCounter — iOS + Watch + Complication
├─ Apps/TennisCounter/   Ralli(TennisCounter) — iOS + Watch + Complication + LiveActivity
├─ Apps/HaruchiFit/      HaruchiFit — iOS + Watch + Complication
├─ Apps/Hanjan/          한잔(Hanjan) — iOS + Watch + Complication + LiveActivity
│  └─ APPSTORE.md        App Store 문구 원본. 세 앱 폴더에 하나씩 있다 (아래 "스토어 문구")
├─ YJApps.xcworkspace    이것 하나만 연다. 앱별 .xcodeproj 를 따로 열지 않는다
├─ Makefile              앱 순회 lint / format / fix
├─ tools/store-assets/   App Store 크리에이티브 에셋(헤더·검색 결과 영상) 제작 도구. Xcode 프로젝트 밖 — README 참고
├─ .swiftlint.yml        공통 규칙 (앱별 설정이 parent_config 로 상속)
└─ docs/               모노레포 공통 문서 (specs/ideas/plans/logs)
```

## 작업 방식

**구현은 승인된 플랜에서 출발한다. 플랜 없이 코드를 건드리지 않는다.**

기본 흐름: 분석·브레인스토밍 → 플랜 제시 → **사용자 승인** → 구현 → 검증 → 커밋

- "분석해줘", "구조 파악해줘", "어떻게 생각해?", "이거 왜 이래?"는 전부 **분석 요청이지
  구현 요청이 아니다.** 분석 결과와 제안까지만 내놓고 멈춘다.
- 스코프나 방식을 되묻고 답을 받은 것은 **질문에 대한 답일 뿐 구현 승인이 아니다.**
  받은 답을 반영한 플랜을 다시 제시하고, 거기서 승인을 한 번 더 받는다.
- 사용자가 구현을 지시했더라도, 파일을 새로 만들거나 지우거나 두 개 이상을 고치는
  변경이면 먼저 플랜(바꿀 파일 목록 + 각 파일에서 할 일)을 보이고 승인을 받는다.
- 브랜치 생성·커밋·PR도 승인 대상이다. 플랜에 포함해서 함께 확인받는다.

물어보지 않고 바로 해도 되는 것 — 읽기·검색, 빌드·테스트·lint 실행, 한 곳짜리
오타나 컴파일 에러 수정, 직전 턴에 승인받은 플랜의 실행.

플랜은 **바꿀 파일 단위로** 적는다. 규모가 크면 `docs/plans/`에 문서로
남기고, 작으면 대화 안에서 제시해도 된다.

## 진행 중인 작업 — Linear

진행 중인 작업과 나중에 할 일은 **Linear `yj-workpace` › YJ 팀**에서 관리한다. 오랜만에 돌아오면 여기부터 본다.

```bash
orca linear list --filter open --team YJ --workspace all --limit 50 --json
```

| 상태 | 무엇을 두는가 |
|---|---|
| Backlog | 나중에 할 것 · 아이디어 · 보류 · 브레인스토밍 전 |
| Todo | 다음 버전에 넣기로 정한 것 |
| In Progress | 구현 중 |
| Done / Canceled | 끝났거나 접은 것 |

- **라벨** — 앱: `Ralli` / `Haruchi` / `Golf` / `YJKit`, 종류: `Bug` / `Feature` / `Improvement`.
  여러 개를 같이 붙인다 (세 앱 공통이면 앱 라벨 셋 다). 라벨 그룹으로 묶지 않는다 — 그룹 안에서는 하나만 고를 수 있다
- **이슈에는 요약과 문서 링크만 적는다.** 내용은 repo 의 스펙·플랜이 갖는다. 링크는 GitHub URL
  (`https://github.com/qlrogo91lp/yj-apps/blob/main/...`) — repo 상대경로는 Linear 에서 열리지 않는다
- PR 본문에 이슈 키(`YJ-n`)를 적는다
- Ralli 의 예전 번호(#8 · #11 등)는 이슈 제목 앞에 `[Ralli #8]` 로 남아 있다. 지난 문서의 `TODO.md` 언급은 당시 기록이라 고치지 않는다

## 공통 명령

```bash
make lint      # 앱별 swiftlint (검사만)
make format    # 앱별 swiftformat --lint (검사만)
make fix       # 앱별 swiftformat + swiftlint --fix (실제로 고침)
make kit-test  # Packages/YJKit 단독 테스트
```

빌드·테스트는 **워크스페이스 기준**이다. `-project` 가 아니라 `-workspace` 를 쓴다.

```bash
xcodebuild -workspace YJApps.xcworkspace -scheme "<스킴>" -destination "<대상>" build   # 또는 test
```

공유 스킴 17개 — `GolfCounter` / `GolfCounter Watch App` / `GolfComplicationExtension` /
`TennisCounter` / `TennisCounter Watch App` / `RalliComplicationExtension` / `TennisLiveActivityExtension` /
`HaruchiFit` / `HaruchiFit Watch App` / `HaruchiComplicationExtension` / `HaruchiFitWatchTests` /
`Hanjan` / `Hanjan Watch App` / `HanjanComplicationExtension` / `HanjanLiveActivityExtension` / `HanjanTests` / `HanjanWatchTests`

HaruchiFit(`HaruchiFitWatchTests`)과 Hanjan(`HanjanTests` · `HanjanWatchTests`)은 **테스트 전용 스킴**을 갖는다. Golf·Tennis 는 앱 스킴에
`-only-testing` 을 걸어 테스트한다 — 그쪽 워치 스킴에는 iOS 테스트 타깃까지 들어 있기 때문이다.

> **시뮬레이터는 이름이 아니라 UDID로 지정한다.** 런타임이 둘 이상 설치되면 같은 이름의 기기가
> 중복되어 매칭에 실패한다 — `iPhone 17 Pro` 가 iOS 26.4·26.5 에, `Apple Watch Series 11 (46mm)` 이
> watchOS 26.4·26.5 에 동시에 존재한다.

`.github/scripts/pick-simulator.sh <iOS|watchOS> <기기 이름 정규식>` 이 **최신 런타임에서 세대
숫자가 가장 큰 기기**를 골라 UDID를 출력한다. 후보가 없으면 조용히 대체하지 않고 실패한다.
CI와 로컬이 같은 스크립트를 쓴다.

```bash
IOS=$(.github/scripts/pick-simulator.sh iOS '^iPhone')
WATCH=$(.github/scripts/pick-simulator.sh watchOS '^Apple Watch')

xcodebuild -workspace YJApps.xcworkspace -scheme "<스킴>" -destination "id=$IOS" test
make kit-test KIT_DESTINATION="id=$IOS"
```

## GitHub 검사와 한잔 테스트

`.github/workflows/ci.yml` 은 PR 과 `main` push 에서 바뀐 앱만 검사한다. **한잔 테스트·빌드는 여기서
자동으로 돌지 않는다** — `xcode-27` 러너가 제때 배정되지 않아 취소·실패가 잦았다. 린트는 한잔도 그대로 돈다.

- **한잔 코드, `Packages/YJKit`, `YJApps.xcworkspace/`, `.github/scripts/` 를 바꾸는 PR 은 로컬에서 `HanjanTests` 와 `HanjanWatchTests` 를 돌리고
  결과를 PR 본문에 적는다.** PR 을 여는 사람과 리뷰하는 사람이 돌린다 (명령은 `Apps/Hanjan/CLAUDE.md`)
- GitHub 에서 돌려야 하면 직접 실행한다. 한잔 두 작업만 돈다

```bash
gh workflow run ci.yml --ref <브랜치>
```

고른 브랜치의 `ci.yml` 에도 `workflow_dispatch` 가 있어야 한다. 이 트리거가 생기기 전에 만든 브랜치는 `main` 을 먼저 합친다.

`macos-26` 러너도 가끔 배정받지 못해 15분 만에 취소된다. 그때는 `gh run rerun <실행 번호> --failed` 로 다시 돌린다.

## Packages/YJKit

인프라 계층은 로컬 SPM 패키지다. 두 앱이 `XCLocalSwiftPackageReference "../../Packages/YJKit"` 로
참조하므로 **패키지 소스를 고치면 재빌드 시 즉시 반영된다.** 푸시도, 형제 폴더 체크아웃도, local
override 붙였다 떼는 절차도 필요 없다.

프로덕트 구성과 사용법은 `Packages/YJKit/README.md` 를 본다.
앱 코드는 패키지 이름(`YJKit`)이 아니라 **프로덕트 이름**(`import WorkoutCore` 등)으로 가져다 쓴다.

| 프로젝트 | 타깃 | 링크된 프로덕트 |
|---|---|---|
| GolfCounter | `GolfCounter` | ConnectivityCore, PersistenceCore |
| GolfCounter | `GolfCounter Watch App` | ConnectivityCore, WorkoutCore, WorkoutUI |
| TennisCounter | `TennisCounter` | ConnectivityCore, PersistenceCore, WorkoutCore, WorkoutUI |
| TennisCounter | `TennisCounter Watch App` | ConnectivityCore, WorkoutCore, WorkoutUI |
| HaruchiFit | `HaruchiFit` | ConnectivityCore, PersistenceCore, WorkoutCore, WorkoutUI, WorkoutShareUI |
| HaruchiFit | `HaruchiFit Watch App` | ConnectivityCore, WorkoutCore, WorkoutUI |
| Hanjan | `Hanjan` | ConnectivityCore, PersistenceCore |
| Hanjan | `Hanjan Watch App` | ConnectivityCore |

**코어는 도메인을 모른다.** 종목별 규칙·메시지·저장 정책은 앱 레이어가 소유한다.

**워크아웃 동작 계약** (3개 앱이 같은 규칙을 지켜야 숫자 의미가 갈리지 않는다)

- 화면에 넘기는 칼로리는 **워크아웃 누적값**. 경기 구간 값이 필요하면 저장 시점에 `종료값 - 시작값`으로 계산한다.
- 경과시간은 **워치가 단일 소스**. 폰은 `WorkoutAnchor.interpolatedElapsed(...)`로 보간하고 자체 타이머로 세지 않는다.
- pause는 **폰→워치 명령**. 폰은 `WorkoutPauseMessage`를 보내고 `isPaused`는 워치 앵커로만 갱신한다 (낙관적 토글 금지). 워치 미연결이면 `isPauseAvailable: false`.
- 목록·요약의 대표 칼로리는 **활동 칼로리**. 총 칼로리는 상세에서 라벨을 붙여 따로 보인다.

## Xcode 프로젝트 파일

이 프로젝트는 **Xcode 16의 `PBXFileSystemSynchronizedRootGroup`** 방식을 사용한다.

- Swift 파일을 생성하거나 삭제하면 Xcode가 폴더를 자동 스캔해서 빌드 대상에 포함/제외한다.
- **Hanjan 만 Xcode 27 의 새 프로젝트 형식(`Hanjan.xcodeproj/project.xcproj`, JSON)** 이다. 나머지 세 앱은 `project.pbxproj`. 타깃 규약 문서의 `grep … project.pbxproj` 검증 명령은 Hanjan 에서 파일 이름과 표기(`"KEY": "value"`)를 바꿔 써야 한다
- `.xcodeproj/project.pbxproj`를 직접 수정하거나 `xcodeproj` gem 등 프로젝트 파일 편집 도구를 사용할 필요가 없다.
- 파일 이동/생성/삭제는 파일시스템 조작만으로 충분하다.
- **폴더 rename은 Xcode 네비게이터에서 한다.** Finder에서 바꾸면 pbxproj의 `path` 가 남는다.

**타깃을 새로 만들거나 이름을 바꿀 때는 `docs/specs/2026/2026-09-03-xcode-target-conventions.md`
를 먼저 본다.** 이름·번들 ID 규약, 프로덕트 링크 표, 그리고 **빌드가 통과해도 틀려 있는 항목들**
(공유 안 된 스킴, rename이 갱신하지 않는 `TEST_HOST`·`INFOPLIST_FILE`, 배열 키를 넣을 수 없는
`INFOPLIST_KEY_*`, 없으면 크래시하는 HealthKit 권한 문구)의 확인 방법이 거기 있다.

## 앱 코드 컨벤션

3개 앱이 같은 규칙을 쓴다. 앱별 예외가 생기면 그 앱의 `CLAUDE.md` 에 적는다.

### 폴더별 배치 기준

| 폴더 | 무엇을 두는가 | 두지 않는 것 |
|------|-------------|-------------|
| `Features/` | 탭 또는 도메인 단위 기능. View + ViewModel 한 쌍이 기본. 하위에 화면 단위 서브폴더 허용. | 여러 Feature에서 공유되는 UI → `Components/` (앱 전역) |
| `Features/X/Components/` | 해당 Feature 전용 재사용 UI 컴포넌트. 다른 Feature에서 import하면 안 됨. | 비즈니스 로직, ViewModel |
| `Features/X/ScreenName/Components/` | 특정 View 전용 순수 컴포넌트. 같은 폴더의 View에서만 import. | 다른 View에서 공유 컴포넌트 |
| `Shared/Models/` | 플랫폼 독립 데이터 모델. SwiftData `@Model` 클래스, 순수 struct/enum. iOS·Watch 양쪽에서 쓰는 것만. | UI 코드, 프레임워크 의존 코드 |
| `Shared/Services/` | 시스템 프레임워크(HealthKit, WatchConnectivity, CloudKit, Firebase 등) 래퍼. 호출부가 프레임워크 API를 직접 참조하지 않도록 추상화. | View, ViewModel, 데이터 모델 |

### 계층화된 컴포넌트 구조

각 계층은 하위 계층으로만 의존하고, 상위 계층은 import하지 않는다.

```
앱 루트 Components/  ← 두 Feature 이상이 공유하는 컴포넌트 (가장 재사용 가능)
    ↑
Features/X/Components/  ← Feature 내 여러 View가 공유 (Feature 독립적)
    ↑
ScreenName/Components/  ← 특정 View 전용 (가장 낮은 계층)
```

- 특정 View 전용 순수 컴포넌트 → `ScreenName/Components/`
- Feature 내 여러 View에서 공유 → `Features/X/Components/`
- 두 Feature 이상에서 필요 → 앱 루트 `Components/` 로 승격
- 시스템 API 호출 → `Shared/Services/` 로 분리 (ViewModel은 순수 로직만)
- Model이 특정 Feature 전용이어도 → 그래도 `Shared/Models/` 에 둔다 (플랫폼 공유 가능성)

**Import 규칙 (순환 의존성 금지)**

- `ScreenName/Components/` → 상위 폴더의 View/ViewModel import 금지
- `Features/X/Components/` → 다른 Feature import 금지
- Feature → Shared만 import 가능
- ViewModel → UI 프레임워크 import 금지 (순수 비즈니스 로직)

### 역할 분리

- **ViewModel** — 비즈니스 로직만. SwiftUI import 금지, `@Published` 속성만 노출
- **View** — 표현만. 비즈니스 로직은 ViewModel으로 위임
- **Component** — 단일 책임. 한 파일은 한 UI 단위만. Props drilling 최소화
- **Service** — 시스템/외부 API 호출을 캡슐화. 호출부는 Service 인터페이스만 안다

### ViewModel 전달 (단방향)

ViewModel 은 **자기 Feature 안에서만** 쓴다. Feature 경계를 넘거나 컴포넌트로 내려갈 때는 ViewModel 대신
**값은 아래로, 이벤트는 위로** 보낸다.

| 받는 쪽 | 같은 Feature 의 ViewModel | 다른 Feature 의 ViewModel |
|---|---|---|
| 화면 (`Features/X/`, `Features/X/ScreenName/`) | 받아도 된다 | 받지 않는다 — 값과 콜백 |
| 컴포넌트 (`Components/` 전 계층) | 받지 않는다 — 값과 콜백 | 받지 않는다 — 값과 콜백 |

- **다른 Feature 의 화면을 조합할 때** 그 화면에는 보여줄 **값**과 사용자 행동을 알릴 **콜백**만 넘긴다. 콜백을 ViewModel 메서드에
  잇는 일은 ViewModel 을 가진 쪽 화면이 한다. 이걸 어기면 두 Feature 가 서로를 알게 되어 순환이 생긴다
- **같은 Feature 의 하위 화면**은 그 Feature 의 ViewModel 을 받아도 된다. 다만 쓰는 멤버가 몇 개뿐이면 값과 콜백을 우선한다 —
  화면이 하는 일이 시그니처에 드러나고 프리뷰가 가벼워진다
- `@ObservedObject` 로 받든 `@EnvironmentObject` 로 꺼내든 같은 기준을 적용한다
- 권한·불변식은 ViewModel 안에 둔다. 화면이 ViewModel 을 몰라도 규칙이 지켜져야 한다

```swift
// ViewModel 을 가진 쪽 — 자식 화면에는 값과 콜백만 넘긴다
MatchResultView(
    session: session,
    saveState: saveButtonState,
    onSave: { viewModel.saveCurrentMatch() },
    onRematch: { viewModel.restartMatch() }
)

// 자식 화면 — ViewModel 이름을 모른다
struct MatchResultView: View {
    let session: MatchSession
    let saveState: SaveButtonState
    let onSave: () -> Void
    let onRematch: () -> Void
}
```

기준 구현
- 같은 Feature 지만 쓰는 멤버가 적어 값과 콜백을 쓴 예: Ralli `WorkoutSession/` → `Match/` 화면 (iOS·워치)
- 같은 Feature 의 VM 을 그대로 받는 예: GolfCounter 워치 `Round/` 하위 화면들이 `RoundViewModel` 을 받는다

### 파일 네이밍

- View suffix: 독립적인 화면/페이지만 (e.g., `ModeView.swift`)
- `Components/` 안의 순수 컴포넌트: suffix 없음 (e.g., `UndoButton.swift`)
- 한 파일 = 한 타입: 같은 파일에 여러 View/ViewModel 정의 금지 (단, private helper component는 예외)

## Git Workflow

- `main` 직접 push 금지 — 브랜치 + PR, 머지는 항상 일반 merge commit (`gh pr merge <n> --merge --delete-branch`)
- 예외: `docs/specs/`·`plans/`의 스펙/플랜 문서는 코드 변경이 없으므로 브랜치+PR 없이 `main`에 직접 커밋·push 가능
- 커밋 메시지는 gitmoji prefix: ✨ feat / 🐛 fix / ♻️ refactor / 🎨 style / 📝 docs / ✅ test / 🔧 chore / 🔥 remove / ⏪ revert

### 워크트리

네이티브 도구(`EnterWorktree` 등)가 있으면 그걸 쓴다. 없을 때만 `git worktree add` 로 만든다.

- 경로는 **형제 폴더** `../yj-apps-worktrees/<브랜치 leaf>`. 저장소 안(`.worktrees/`)이나 에이전트
  워크스페이스(`~/orca/workspaces/`)에 두지 않는다 — 전자는 `PBXFileSystemSynchronizedRootGroup` 의
  자동 스캔 대상이 될 수 있고, 후자는 세션이 끝나면 회수되어 **실기기·Xcode 확인이 남은 체크아웃이
  밑에서 사라진다.** 이 저장소는 `xcodebuild` 로 안 끝나는 수동 확인 항목이 계속 남는다
- **트랙당 하나만** 파고 트랙이 끝날 때까지 유지한다. DerivedData 는 워크스페이스 **경로 해시**라
  워크트리를 새로 팔 때마다 통째로 새로 생기고 풀 빌드를 한 번 한다
- 워크트리를 제거하면 **그 DerivedData 도 같이 지운다.** 안 지우면 수백 MB 짜리 고아만 남는다

```bash
make dd-prune        # 고아 목록만 본다 (검사만)
make dd-prune-apply  # 실제로 지운다
```

고아 판정은 `info.plist` 의 `WorkspacePath` 가 실제로 존재하는지 **하나만** 본다. `YJApps-*` 접두사로
거르면 `YJKit-*` 처럼 다른 이름으로 생긴 것을 놓치므로 스크립트는 DerivedData 전체를 훑는다.

`.gitignore` 의 `.worktrees/` 는 네이티브 도구가 없어 폴백으로 떨어질 때를 대비한 안전망이라 남겨 둔다.

## Docs 공통 규약

저장소 루트와 모든 앱·패키지가 **같은 구조**를 쓴다.

```
docs/
├─ ideas/                  탐색·타당성 검토 (구현 결정 전)
├─ logs/<연도>/            버그 수정·리팩터링 작업 기록
├─ plans/<플랫폼>/<연도>/   구현 계획
└─ specs/<플랫폼>/<연도>/   확정 설계
```

- `<플랫폼>` = `ios` / `watch` / `shared`. **플랫폼은 폴더가 소유한다** — 파일명에 중복 표기하지
  않는다. 양쪽 타깃에 걸치거나 YJKit 패키지 작업이면 `shared/`.
- `<연도>` = `2026`, `2027` … 해가 바뀌면 새 폴더를 만들 뿐 **기존 문서는 옮기지 않는다.**
  월 구분은 파일명이 담당한다 — `YYYY-MM-DD-{설명}.md`.
- `logs/` 는 한 작업이 여러 타깃에 걸치는 경우가 많아 플랫폼으로 나누지 않는다.
- `ideas/` 는 날짜 prefix 없는 탐색 문서(`{설명}.md`)라 폴더로 나누지 않는다.
- **루트 `docs/` 는 플랫폼 분할을 쓰지 않는다** (`docs/specs/<연도>/`). CI·코드 스타일·Xcode 타깃
  규약처럼 모노레포 전체에 걸리는 문서라 ios/watch 구분이 의미 없다.
- 빈 폴더는 미리 만들지 않는다. 첫 문서를 쓸 때 만든다.
- **사용자 검토 전에는 커밋하지 않는다.** 스킬이 커밋을 지시하더라도 마찬가지다.
- 완료된 문서만 커밋한다. 작성 중인 스펙·계획은 커밋하지 않는다.
- 스펙·플랜을 새로 쓰면 Linear 이슈를 만들거나 기존 이슈에 링크를 단다 (위 "진행 중인 작업 — Linear")

## 스토어 문구

App Store 에 올리는 문구는 **앱마다 `Apps/<앱>/APPSTORE.md` 하나**로 형상관리한다.
이름 · 부제 · 키워드 · 프로모션 텍스트 · 설명 · 출시 노트를 필드별 절로 두고, 그 아래 `ko` · `en-US` 를 나란히 적는다.

- **코드 블록 안이 App Store Connect 에 들어가는 값 그대로다.** 블록 밖에는 제목과 글자 수 한도만 둔다
- **파일을 먼저 고치고 그다음에 붙여 넣는다.** 반영은 수동이라, 웹에서 먼저 고치면 파일과 스토어가 어긋나도 알 방법이 없다
- 출시 노트는 **출시마다 덮어쓴다.** 지난 것은 git 이력이 갖는다
- 스크린샷 캡션은 이미지에 박히는 글자지만 같은 파일 맨 아래 절에 둔다
- 문구를 바꾸는 PR 은 코드 변경과 같은 규칙을 따른다 (브랜치 + PR)

## 코드 스타일 도구

`swiftlint`(검사만) 와 `swiftformat`(자동 수정) 을 쓴다. 루트 `.swiftlint.yml` 이 공통 규칙을 갖고,
앱별 `.swiftlint.yml` 이 `parent_config` 로 상속한 뒤 고유 규칙만 더한다. 리스트는 병합된다.

`.swiftformat` 은 앱별로만 둔다. 두 앱의 `--swiftversion` 이 다른 상태이며(golf 5.0 / tennis 6.0),
통일 여부는 `docs/specs/2026/2026-08-27-code-style-tooling-design.md` 의 미결 논의 항목이다.
