# CLAUDE.md — HaruchiFit

**공통 규약(작업 방식·Git Workflow·빌드 개요·YJKit 사용법)은 저장소 루트 `CLAUDE.md` 를 먼저 본다.**
이 문서는 HaruchiFit 앱 고유 내용만 다룬다.

## Project overview

HaruchiFit — 워치에서 근력/유산소 **세그먼트**를 기록하고, iOS는 잔디·기록·통계를
보여주는 운동 기록 앱. 폰을 한 번도 안 열어도 기록이 완결되는 것이 해피패스다.

- 무엇을 만들지 — `docs/specs/shared/2026/2026-09-02-haruchi-fit-product-spec.md`
- 어떻게 만들지 — `docs/specs/shared/2026/2026-09-02-haruchi-fit-architecture.md` (결정 사항 D-M1~D-M8은 6절)
- 무엇을 어떤 순서로 — `docs/specs/shared/2026/2026-09-07-haruchi-fit-roadmap.md` (**살아있는 문서**. 진행 상태도 여기가 단일 출처)

**구현 초기 단계다.** 워치 세션 기반과 세그먼트 저장까지 되어 있다. iOS는 홈·기록·통계
3탭 셸이 있으며, 홈은 잔디·축적 스탯·이번 주 구성·최근 기록 대시보드이고 기록 탭은 주 단위 목록이다. 통계는 연도별 잔디·요약·월/요일·구성·부위·마일스톤을 보여준다. 행을 탭하면 부위·메모를 고치는 상세 시트가 열린다.
제품 화면은 로드맵의 후속 작업에서 채운다.

| 타깃 | 번들 ID | 최소 버전 |
|---|---|---|
| `HaruchiFit` | `com.yj.HaruchiFit` | iOS 17 |
| `HaruchiFit Watch App` | `com.yj.HaruchiFit.watchkitapp` | watchOS 10 |
| `HaruchiComplicationExtension` | `com.yj.HaruchiFit.watchkitapp.ComplicationApp` | watchOS 10 |
| `HaruchiFitWatchTests` | `com.yj.HaruchiFitWatchTests` | — |

프로덕트 링크 (`Packages/YJKit`, pbxproj 기준):

| 타깃 | 링크된 프로덕트 |
|---|---|
| `HaruchiFit` | ConnectivityCore, PersistenceCore, WorkoutCore, WorkoutUI, WorkoutShareUI |
| `HaruchiFit Watch App` | ConnectivityCore, WorkoutCore, WorkoutUI |
| `HaruchiComplicationExtension` | 없음 — 로컬 스냅샷만 읽는다 |

**Golf·Tennis 와 다른 점: 워치 테스트가 전용 스킴(`HaruchiFitWatchTests`)이다.**
그쪽 두 앱은 앱 스킴에 `-only-testing` 을 걸지만 여기는 그럴 필요가 없다.

## Commands

루트에서 실행한다. 공통 명령·시뮬레이터 지정 규칙은 루트 `CLAUDE.md` 참조.

```bash
IOS=$(.github/scripts/pick-simulator.sh iOS '^iPhone')
WATCH=$(.github/scripts/pick-simulator.sh watchOS '^Apple Watch')

# iOS — 아직 테스트 타깃이 없다. 빌드만.
xcodebuild -workspace YJApps.xcworkspace -scheme "HaruchiFit" \
  -destination "id=$IOS" build

# watch 테스트 — 호스트인 워치 앱까지 함께 빌드된다
xcodebuild -workspace YJApps.xcworkspace -scheme "HaruchiFitWatchTests" \
  -destination "id=$WATCH" test

# complication
xcodebuild -workspace YJApps.xcworkspace -scheme "HaruchiComplicationExtension" \
  -destination "id=$WATCH" build
```

린트는 이 앱 폴더에서 `swiftlint` / `swiftformat --lint .` 를 돌리거나 루트에서 `make lint` / `make format`.

## Architecture & Conventions

```
WatchApp/
  WatchApp.swift                    진입점
  BrandColor.swift                  색 토큰 (타깃마다 따로 둔다 — 골프·테니스도 그렇다)
  Features/Workout/                 단계별 화면 + 뷰모델
    WorkoutRootView.swift           phase 분기만
    WorkoutViewModel.swift · SessionPhase.swift
    Start/ · Session/ · Summary/    각 단계의 화면
    Summary/Components/             그 화면 전용 순수 컴포넌트
  Services/                         시스템 프레임워크 래퍼와 그 프로토콜
iOSApp/
  iOSApp.swift · ContentView.swift  ContentView 는 홈·기록·통계 3탭 셸이다
  AppAlert.swift · AppAlertCenter.swift  앱 전역 실패 알림
  HaruchiPalette.swift               iOS 다크 색 토큰
  Components/                        두 Feature 이상이 쓰는 컴포넌트 (RecordRow — 홈·기록)
  Features/Home/                     홈 대시보드 — 잔디 히어로·스탯·이번 주 구성·최근 기록
  Features/Records/                  달력/주 단위 기록 목록 · 스와이프 삭제
    Calendar/                         월 이동 · 일별 농도 · 날짜별 기록
    Detail/                           기록 상세 하프 시트 · 부위 태깅 · 메모
  Features/Onboarding/               첫 실행 3장(컨셉·워치·권한) — 루트 교체, 판정은 Shared/Models/OnboardingGate
  Features/Statistics/               후속 작업이 채울 탭 화면
    Components/                      연도 선택 · 연 잔디 · 요약 · 차트 · 마일스톤
  Services/
ComplicationApp/                    컴플리케이션 익스텐션
Common/                             세 타깃 공유 — 외부 의존 0
Shared/                             워치 앱 ↔ iOS 앱 공유
  Models/                           순수 모델·집계 규칙 (잔디 집계 · 기록 목록 섹션 · 홈 대시보드). 워치 테스트가 여기를 검증한다
  Persistence/                      SwiftData @Model
  Services/                         전송 메시지
watchosTests/
  Workout/ · Support/               테스트는 대상 폴더를 따라간다
APPSTORE.md                         App Store 문구 원본 (ko · en-US). 규약은 루트 `CLAUDE.md` 의 "스토어 문구"
```

- **`Shared/` 에 UI 를 두지 않는다.** 루트 `CLAUDE.md` 규약이고, 골프·테니스의 `Shared/` 에도
  SwiftUI 파일이 하나도 없다. 워치·iOS 가 같은 뷰를 써야 하면 `Packages/YJKit` 의 `WorkoutUI`
  프로덕트로 올리거나(거기 `Shared/`·`Watch/`·`iOS/` 로 갈라 둔 자리가 있다) 복제한다.
- **공유 폴더가 둘인 이유 — 타깃 조합이 다르다.** 폴더가 타깃 부착의 단위라 하나로는 안 된다.

  | 폴더 | 붙는 타깃 | 의존 |
  |---|---|---|
  | `Common/` | iOS 앱 · 워치 앱 · **컴플리케이션** | 없음 (Foundation 만) |
  | `Shared/` | iOS 앱 · 워치 앱 | `ConnectivityCore` · SwiftData |

  `Shared/Services/WorkoutRecordMessage.swift` 가 `ConnectivityMessage` 를 채택해
  **`ConnectivityCore` 에 의존**하는데 컴플리케이션 타깃은 어떤 프로덕트도 링크하지 않는다.
  붙이면 링커가 깨진다 (2026-09-08 실측). 그래서 위젯이 봐야 하는 것만 `Common/` 에 뺐다 —
  `SegmentKind` · `SummaryFormat` · `WorkoutSnapshot` · `WorkoutSnapshotStore` · `ComplicationState`.
- **표시 로직은 `Common/` 에 둔다.** 위젯 타깃에는 테스트 타깃을 붙일 수 없어서,
  `ComplicationState` 를 여기 두어야 `watchosTests` 가 `@testable import` 로 닿는다 (골프와 같은 이유).
- ⚠️ **App Group `group.com.yj.HaruchiFit`** 로 워치 앱과 컴플리케이션이 스냅샷을 주고받는다.
  워치 앱·컴플리케이션 두 타깃의 entitlements 에 들어 있다. **컴플리케이션 쪽 설정이 빠져도
  빌드는 통과하고 실행에서만 조용히 nil 이 된다** — 2026-09-08 에 실제로 겪었다. 의심되면
  `.../HaruchiComplicationExtension.build/*.xcent` 에 `application-groups` 가 있는지 본다.
- pbxproj는 Xcode 16 `PBXFileSystemSynchronizedRootGroup` — 파일 생성/삭제는 파일시스템 조작만으로 반영된다.
- 폴더·컴포넌트 계층·Import·네이밍 컨벤션은 루트 `CLAUDE.md` 의 **앱 코드 컨벤션**을 따른다
- 테스트: Swift Testing, ViewModel 우선, View는 테스트하지 않는다.

### 문자열 — String Catalog (ko · en)

화면 문자열은 **의미 키**(`tab_home`)로 쓰고 한국어·영어 값은 카탈로그에 둔다. 코드에 한국어 리터럴을 남기지 않는다.
개발 언어는 `en` 이라 지원하지 않는 언어는 영어로 뜬다. 플랜: `docs/plans/shared/2026/2026-10-12-string-catalog.md`.

| 카탈로그 | 테이블 | 호출 |
|---|---|---|
| `iOSApp/Localizable.xcstrings` · `WatchApp/…` · `ComplicationApp/…` | 기본 | `Text("key")` · `String(localized: "key")` |
| `Shared/Shared.xcstrings` | `Shared` | `String(localized: "key", table: "Shared")` |
| `Common/Common.xcstrings` | `Common` | `String(localized: "key", table: "Common")` |

- **같은 키가 iOS 와 워치에서 필요하면 두 카탈로그에 따로 둔다** (`btn_cancel`). 빠지면 빌드는 통과하고 키 이름이 화면에 뜬다
- `Shared/` 코드가 `table:` 을 빠뜨리면 기본 테이블에서 찾다가 키가 그대로 뜬다
- 키에 값을 끼우면 인자 키가 된다 — `String(localized: "count_workouts \(n)", table: "Shared")` 는 `count_workouts %lld`. 연도는 `String(year)` 로 넘긴다 (`2,026` 방지)
- `String` 을 받는 헬퍼에 키를 넘기면 번역되지 않는다. 파라미터를 `LocalizedStringKey` 로 받거나 호출부에서 `String(localized:)` 로 넘긴다
- 날짜·시각은 번역하지 않고 `DisplayDateFormat`(로케일 템플릿), 횟수·시간은 `DisplayText` 를 쓴다. 한국어만 지금 표기를 지키는 곳은 홈 월 제목(`8월 2026`)과 상세 시간 범위(`저녁 7:12 – 8:24`)
- 표시 문자열로 분기하지 않는다 — 빌더가 이유(enum)를 내고 뷰가 키를 고른다 (`RecordCalendarEmptyState`)
- 브랜드 표기 `Haruchi Fit` 은 `Text(verbatim:)`. 표시 이름(`CFBundleDisplayName`)은 한국어 기기에서도 영어다
- **`HaruchiFitWatchTests` 스킴은 테스트 언어를 한국어로 고정한다.** 빌더 테스트의 기대값이 한국어 표기다
- 번역 제외: `print` · `fatalError` · `#Preview` · 주석 · 테스트 이름 · `kcal`

### 데이터 — HealthKit 과 SwiftData 의 역할 분리

| 데이터 | 원본 |
|---|---|
| 앱이 기록한 워치 시각·시간·구간, 수동 기록, 부위 태그·메모 | 로컬 SwiftData(`default.store`) · iCloud로 미러링하는 백업 저장소(`backup.store`) |
| 건강 앱 운동의 시각·시간·종류와 모든 운동의 칼로리·심박 | HealthKit에서 읽거나 워치가 전달한 값을 기존 SwiftData에 로컬 저장 |
| 잔디 일별 집계 | 날짜가 있는 SwiftData 기록에서 파생 |

- 기존 기본 SwiftData 파일과 건강 지표 열을 유지한다. `WorkoutStorageMigration`은 `.none`으로 열며 백업 원장과 선택적
  앱 식별자·구간 순서 열을 추가한다. iOS 본체와 스티커 단축어가 같은 컨테이너를 읽는다.
- HealthKit 워크아웃 세션 타입은 근력으로 고정한다(D-M8). 이종 구간 전환이 실기기에서 거부되므로 세그먼트 원본을
  앱에서 관리한다. HealthKit 메타데이터에 부위 태그를 넣지 않는다.
- 저장소는 둘이다. 기록 저장소(`default.store`)는 로컬 전용이고 화면은 여기만 읽는다. 백업 저장소(`backup.store`,
  [WorkoutBackupStorage](Shared/Persistence/WorkoutBackupStorage.swift))는 `CloudWorkout` 하나만 담아 CloudKit private DB로 자동 미러링한다.
  서버 송수신·재시도·계정 처리는 시스템 미러링이 하고, 앱은 네트워크 없는 `WorkoutBackupReconciler.run` 으로 두 저장소를 맞춘다.
- 맞추기는 원장(`WorkoutBackupEntry`)의 기준값으로 3방향 병합한다. 기준값과 다른 백업 행만 받아들이고, 기준값과 다른 로컬 기록만 올린다.
  기준값은 있는데 백업 행이 없으면(계정 변경 등으로 비워짐) 다시 올린다. 행이 없는 것은 삭제가 아니다 — 삭제는 `hasDeletionMarker` 행으로만 전한다.
- 맞추기 순서는 백업 저장소 저장 → 원장 저장이고 바꾸지 않는다. 이유는 `WorkoutBackupReconciler.run` 의 주석에 있다.
- iOS의 `WorkoutBackupCoordinator`는 포그라운드 진입·기록 저장·원격 변경·상세 시트 닫힘(0.5초 디바운스)과 포그라운드 이탈(즉시)에 맞추기를 부른다.
  주기 반복과 상태 표시는 없다. 상세 시트가 기록을 띄운 동안은 건너뛴다.
- `WorkoutBackupPayload`만 운동을 인코딩한다. 키는 HealthKit UUID가 있으면 `hk-v2-` + SHA-256, 없으면 `app-v1-` + 앱 UUID다.
  건강 앱 샘플·칼로리·심박·HealthKit UUID는 올리지 않는다.
- 삭제 표식은 HealthKit UUID가 있으면 건강 키(`hk-v2-`)로 남긴다. 가져오기와 워치 재전송이 그 키로 삭제를 확인하기 때문이다.
- `CloudWorkout.stamp` 는 행을 만든 기기가 정하는 값이다. 같은 키의 행이 겹치면 모든 기기가 `stamp` 가 가장 작은 행을 남긴다.
- 스키마 규칙: `default.store` 는 추가·삭제만(이름 변경 금지, YJ-58), `CloudWorkout` 은 Production 배포 뒤 추가만 된다.
- 가져오기는 연결된 기존 객체에 확인된 지표만 채운다. 앱 구간과 사용자 메모·태그는 유지한다. 연결 대기는 기록 목록에서 별도로 열고,
  건강 앱과 연결되기 전에는 달력·집계·스티커에 사용하지 않는다. 다른 원본 구간은 운동 상세의 다른 버전으로 보존하고 한 운동으로 집계한다.
  워치 메시지의 새 앱 UUID가 없는 구형 nil-UUID 메시지는 동일성을 추정할 수 없다.
- 업데이트·이전·재설치 흐름, 기기 확인 항목과 이전 빌드 백업을 복원하지 않는 이유는 [README](README.md#업데이트와-새-설치-yj-59)를 참고한다.

### 폰↔워치

루트 `CLAUDE.md` 의 **워크아웃 동작 계약 3조**를 그대로 지킨다. 추가로:

- `WorkoutMetricsMessage` 는 반드시 `.realtimeOnly` — 앵커 보간이 "방금 보냄" 전제 위에 있다
- `ConnectivityService` 는 프로세스당 하나. `onReceive` 등록은 생성한 main-queue turn 안에서 끝낸다
- 세그먼트 전환용 실시간 메시지는 **두지 않는다.** 저장 시점에 결과와 함께 한 번만 보낸다

## Docs

커밋 시점 등 공통 규약은 루트 `CLAUDE.md` 를 따른다. 이 앱의 배치 규칙만 여기 적는다.

- `docs/specs/` — 확정 설계. **로드맵도 여기 있다** — 15개 항목의 순서·의존 관계를 확정할 뿐
  파일 단위 설계를 담지 않으므로 플랜이 아니다. 작업이 끝날 때마다 갱신한다
- `docs/plans/` — 구현 계획. 파일 단위(`Task N — Files: Create/Modify`)로 쓴다
- **상세 플랜은 각 작업 착수 직전에 쓴다.** 미리 쓴 플랜은 앞의 두어 개만 살아남는다는 것을
  두 번 겪었다 (로드맵 문서 서두에 근거).
- 모노레포 공통 문서(CI·코드 스타일·Xcode 타깃 규약)는 **루트 `docs/`** 에 있다
