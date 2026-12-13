# 하루치 핏 (HaruchiFit)

Apple Watch에서 근력·유산소 구간을 기록하고 iPhone에서 운동한 날의 격자, 기록, 통계를 보는 앱이다.
폰을 열지 않고도 Watch에서 시작·종료·저장을 완료하는 흐름을 중심으로 한다.

## 주요 기능과 구성

- Watch에서 운동 시작·일시정지·재개·종료, 근력↔유산소 구간 전환과 요약
- iPhone의 홈 활동 격자, 달력·목록, 연간 통계
- 기록의 부위 태그·메모, 수동 기록 추가, 건강 앱 운동 가져오기, 기록 카드 공유
- Watch 문자판의 컴플리케이션

| 폴더 | 역할 |
|---|---|
| `WatchApp/` | 운동 세션·구간 추적·요약·폰 전송 |
| `iOSApp/` | 홈·기록·통계·온보딩, HealthKit 가져오기와 저장 서비스 |
| `Shared/` | 운동 모델·SwiftData 모델·통신 메시지·집계 규칙 |
| `Common/` | iOS·Watch·컴플리케이션 모두에 포함되는 외부 패키지 의존 없는 모델·스냅샷 |
| `ComplicationApp/` | Watch 문자판 위젯 |
| `watchosTests/` | Watch ViewModel과 공용 계산 규칙 테스트 |

## 데이터는 어디에 저장되는가

| 저장소 | 실제 용도 |
|---|---|
| HealthKit | 건강 앱 운동과 건강 지표의 원본. Watch는 운동을 쓰고 iOS는 가져옴 |
| SwiftData `default.store` | 앱 소유 운동·메모·부위 태그, 건강 운동과 지표의 로컬 캐시, 백업 원장. 로컬 전용 |
| SwiftData `backup.store` | iCloud에 올릴 앱 기록만 담는 백업 저장소. CloudKit private DB로 자동 미러링 |
| UserDefaults | iOS 온보딩 확인 여부, Watch의 마지막 시작 유형 `startSegmentKind`, 건강 가져오기 쿼리 앵커 |
| App Group UserDefaults | Watch→컴플리케이션의 운동 스냅샷. `group.com.yj.HaruchiFit` |

[Watch ViewModel](WatchApp/Features/Workout/WorkoutViewModel.swift)은 구간 시간을 관리하고,
[iOS 진입점](iOSApp/iOSApp.swift)은 화면과 무관하게 워치 기록을 받아 저장한다.
운동 타입은 HealthKit에서 근력으로 유지하며 근력·유산소의 구간 구분은 앱이 직접 보관한다.

### 업데이트와 새 설치 (YJ-59)

저장소는 둘이다. 기록 저장소(`default.store`)는 이전 빌드와 같은 기본 SwiftData SQLite 파일을
`cloudKitDatabase: .none`으로 연다. 화면, 워치 수신, 스티커와 공유, 단축어는 모두 이 저장소만 읽는다. 기존 기기에서
업데이트하면 이미 저장된 운동, 혼합 구간, 부위 태그, 메모, 수동 운동과 건강 지표가 그대로 남는다.
그 옆의 백업 저장소(`backup.store`)는 CloudKit private DB로 자동 미러링한다. 엔티티는 `CloudWorkout`
(레코드 타입 `CD_CloudWorkout`) 하나이고, 운동 하나가 키 하나의 행이다. 서버와의 송수신·재시도·계정 처리는
시스템 미러링이 하고, 앱은 두 저장소를 기기 안에서 맞추기만 한다([WorkoutBackupReconciler](Shared/Persistence/WorkoutBackupReconciler.swift)).
미러링으로 열지 못하면 같은 파일을 로컬로 연다.

올라가는 것은 `WorkoutBackupPayload` 하나다. 수동 운동과 워치 앱에서 기록한 운동의 종류·시각·시간과
근력/유산소 구간의 종류·순서·길이, 메모와 부위 태그를 담는다. 건강 앱에서 읽은 운동은 사용자가 붙인 메모와 태그만
올라가고, 한 번도 메모나 태그를 붙이지 않았으면 올라가지 않는다. 칼로리·심박, HealthKit UUID, 건강 앱 운동의
시각·시간·종류는 기기에만 둔다. HealthKit UUID가 있는 운동(워치 기록 포함)의 키는 `hk-v2-` 와 그 UUID의 SHA-256 이고,
없는 기록(수동 기록 등)의 키는 `app-v1-` 와 앱 UUID다.

맞추기는 앱이 포그라운드로 올 때, 기록을 저장했을 때, 미러링이 변경을 가져왔을 때, 기록 상세 시트를 닫았을 때
0.5초 뒤에 돌고, 포그라운드를 떠날 때는 바로 한 번 돈다. 주기 반복은 없다. 바뀐 것이 없으면 아무것도 저장하지 않는다.
다른 기기의 변경은 앱이 떠 있거나 다시 열릴 때 들어온다. 원격 알림 백그라운드 모드(`remote-notification`)는 쓰지 않는다 — Ralli 와 같다.
기록 상세 시트가 열려 있는 동안은 그 기록을 복원·삭제가 건드리지 않도록 맞추기를 건너뛴다.
백업 진행이나 완료를 보여 주는 화면은 없다.

1. 새 기기나 재설치 앱은 같은 Apple 계정의 백업이 내려오면 앱 기록을 되살린다. 건강 권한 없이도 수동 운동과
   워치 구간을 볼 수 있다. 건강 앱 운동에 붙인 메모와 부위 태그는 **기록 → 건강 운동 연결 대기**로 오고, 건강 권한을
   허용해 같은 운동을 읽으면 그 기록에 연결된다. 연결 전에는 달력·통계·스티커에 날짜를 만들지 않는다.
2. 건강 권한을 허용하면 로컬에서 읽을 수 있는 운동과 지표가 연결된다. 기록에서 당겨서 새로고침하면 건강 기록
   전체를 다시 확인한다. 빈 결과는 기존 값을 지우지 않으며, 앱이 기록한 구간이나 사용자가 붙인 메모를 덮어쓰지 않는다.
   새 건강 가져오기는 활동과 기초 에너지를 모두 읽었을 때 총 칼로리를 채운다. 기존 로컬의 지표 열은 보존한다.
   같은 운동에 서로 다른 구간 원본이 있으면 상세의 **이 운동의 다른 버전**에서 확인할 수 있고 집계에는 한 번만 반영된다.
3. 삭제는 삭제 표식 행으로 백업된다. 백업 저장소에 행이 없는 것은 삭제로 보지 않는다. 지운 운동은 늦게 도착한 워치
   기록이나 건강 앱 전체 조회로 되살아나지 않는다. 운동 자체는 건강 앱에 남는다.
4. 두 기기가 같은 기록을 따로 고치면 마지막으로 맞춘 값을 기준으로 합친다. 예전 기기를 다시 켜도 그 기기의 옛 값이
   새 편집을 되돌리지 않는다. 같은 키의 행이 겹쳐 내려오면 하나로 접고, 삭제 표식이 있으면 삭제가 이긴다.
5. iCloud 계정을 바꾸거나 로그아웃해 백업 저장소가 비워져도 기록 저장소는 그대로다. 비워진 뒤 맞추기가 이 기기의
   기록을 새 계정에 다시 올린다.

미러링이 올리기 전에 앱을 지우면 그 사이의 새 기록과 편집·삭제는 복원할 수 없다.
백업 행 하나를 해석하지 못하면 맞추기 전체가 멈춘다. 건너뛰면 그 행을 이 기기의 내용으로 덮어쓰게 되기 때문이다.
그래서 `WorkoutBackupPayload` 형식을 바꿀 때는 필드 추가만 한다.

이전 빌드가 남긴 백업은 복원하지 않는다. 11/19 빌드가 운동·구간 전체를 미러링한 레코드(`CD_WorkoutRecord` 등)와
12/3 개발 빌드가 쓴 별도 영역은 읽지 않는다. 12/3 개발 빌드가 깔려 있던 기기에서는 첫 실행에 계정 키 링크(`hk-v1-`)가
새 키로 바뀌고, 그 원장 행은 버려진 뒤 기록이 전부 새로 올라간다.

#### 실제 기기에서 확인할 항목

순서와 상세는 [YJ-59 플랜](docs/plans/shared/2026/2026-12-08-backup-mirror-store.md)의 Task 7을 따른다.

- 테스트 Apple 계정의 Development 환경에서 `CD_CloudWorkout` 레코드가 생기는지, 레코드에 칼로리·심박 필드가 없는지 본다.
  시뮬레이터에서 할 때는 로그인된 계정이 테스트 계정인지 먼저 확인한다.
- 앱 삭제·재설치 뒤 수동 기록과 메모가 돌아오고, 지운 기록이 돌아오지 않는지 본다.
- 편집 직후 홈으로 나갔을 때 그 편집이 백업에 들어가는지 본다.
- 11/19 빌드의 `CD_WorkoutRecord` 레코드가 남은 계정에서 가져오기가 멈추지 않는지 본다.
- iCloud 로그아웃 → 로그인 뒤 기록이 그대로이고 백업이 다시 채워지는지 본다.
- App Review Guidelines 5.1.3(ii)는 iCloud의 개인 건강정보 저장을 제한한다. 건강 앱에서 읽은 값은 올리지 않지만, 사용자가 쓴 메모와
  앱이 기록한 운동 시간·종류·구간·부위가 해당하는지는 공개 배포 전에 확인한다. Production에는 `CD_CloudWorkout` 스키마를 아직
  배포하지 않았다. [App Review Guidelines 5.1.3](https://developer.apple.com/app-store/review/guidelines/#health-and-health-research)

App Group은 같은 기기의 앱·확장 사이 공유다. iPhone↔Watch에는 WatchConnectivity를 쓴다.
저장소 개념은 [공통 설정 안내](../../README.md#userdefaults와-프라이버시-매니페스트)를 본다.

## 권한과 Xcode 설정

| 설정 | 대상·목적 | 확인할 곳 |
|---|---|---|
| HealthKit | iOS·Watch. iOS는 기존 운동을 읽고 Watch는 새 운동을 측정·저장 | [iOS entitlements](HaruchiFit.entitlements), [Watch entitlements](HaruchiFit%20Watch%20App.entitlements), Signing & Capabilities |
| 건강 권한 설명 | 사용자에게 건강 데이터를 왜 쓰는지 설명 | 타깃 Info / Build Settings의 `NSHealthShareUsageDescription`, `NSHealthUpdateUsageDescription`; [iOS 번역](iOSApp/InfoPlist.xcstrings)·[Watch 번역](WatchApp/InfoPlist.xcstrings) |
| iOS 실제 동의 요청 | 운동·활동/기초 에너지·심박 읽기. `toShare`는 비어 있음 | [HealthKitWorkoutImporter](iOSApp/Services/HealthKitWorkoutImporter.swift), [WorkoutSyncCoordinator](iOSApp/Services/WorkoutSyncCoordinator.swift) |
| Watch 실제 동의 요청 | 운동 쓰기와 활동/기초 에너지·심박 읽기 | [WorkoutSessionService](../../Packages/YJKit/Sources/WorkoutCore/WorkoutSessionService.swift), [Watch ViewModel](WatchApp/Features/Workout/WorkoutViewModel.swift) |
| App Groups | Watch 앱·컴플리케이션의 `group.com.yj.HaruchiFit` | Watch entitlements와 [컴플리케이션 entitlements](HaruchiComplicationExtension.entitlements) |
| iCloud / CloudKit | iOS entitlement. `backup.store` 를 private DB로 자동 미러링해 앱 기록을 백업 | [iOS entitlements](HaruchiFit.entitlements), [백업 저장소](Shared/Persistence/WorkoutBackupStorage.swift), [앱 진입점](iOSApp/iOSApp.swift) |
| 수출 규정 | iOS·Watch `ITSAppUsesNonExemptEncryption = NO` | 타깃 Build Settings |

건강 권한 요청 성공이 읽기 허용을 보장하는 것은 아니다. 가져오기 서비스는 읽기 거부 여부를 직접 알 수 없으며 결과가 비어 있을 수 있다.
iOS 건강 가져오기는 앱 활성화 때 실행하고 HealthKit background delivery는 사용하지 않는다.
문구·capability·실제 권한 요청은 [서로 다른 설정](../../README.md#설정을-다시-찾을-때)이다.
개발자 계정의 App ID·프로비저닝 상태는 별도로 확인한다.

### 타깃 식별자와 언어 설정

| 스킴 | Bundle ID | 최소 OS |
|---|---|---|
| `HaruchiFit` | `com.yj.HaruchiFit` | iOS 17 |
| `HaruchiFit Watch App` | `com.yj.HaruchiFit.watchkitapp` | watchOS 10 |
| `HaruchiComplicationExtension` | `com.yj.HaruchiFit.watchkitapp.ComplicationApp` | watchOS 10 |

컴플리케이션의 실제 타깃명은 `ComplicationAppExtension`이다.
앱·확장의 Swift Language Version은 현재 `5.0`, iOS·Watch 앱의 Default Actor Isolation은 `MainActor`다.
Approachable Concurrency도 앱·확장에 설정돼 있다. 이를 변경하면 서비스·콜백의 격리 경계를 함께 확인한다.
원본은 [HaruchiFit.xcodeproj/project.pbxproj](HaruchiFit.xcodeproj/project.pbxproj), GUI는 General / Build Settings다.
표시 문자열은 한국어·영어 String Catalog를 사용한다. 일반 문자열과 건강 권한 문구의 카탈로그는 별개다.

## 패키지 의존성

[로컬 YJKit](../../Packages/YJKit/README.md)의 다음 프로덕트가 연결돼 있다.

| 타깃 | 연결한 프로덕트 |
|---|---|
| iOS | ConnectivityCore, PersistenceCore, WorkoutCore, WorkoutUI, WorkoutShareUI |
| Watch | ConnectivityCore, WorkoutCore, WorkoutUI |
| 컴플리케이션 | 없음. `Common/`의 스냅샷만 읽음 |

Firebase/MonitoringCore는 앱 타깃에 연결돼 있지 않다. YJKit이 외부 Firebase 의존성을 선언한다는 사실과
이 앱이 Crashlytics를 연결·초기화한다는 것은 구분한다.
공용 라이브러리 추가 위치와 앱 타깃 연결 방법은 [루트 패키지 안내](../../README.md#패키지를-추가하거나-연결할-때)를 본다.

## 프라이버시 매니페스트

| 파일 | UserDefaults 사용 사유 |
|---|---|
| [iOS](iOSApp/PrivacyInfo.xcprivacy) | 앱 자체 저장 `CA92.1` |
| [Watch](WatchApp/PrivacyInfo.xcprivacy) | 자체 저장 `CA92.1`, App Group 공유 `1C8F.1` |
| [컴플리케이션](ComplicationApp/PrivacyInfo.xcprivacy) | App Group 공유 `1C8F.1` |

앱 자체 매니페스트는 추적 없음·별도 수집 항목 없음으로 선언돼 있다.
건강 데이터를 기기에 저장·표시하는 동작과 개발자에게 데이터를 수집·전송하는 동작은 구분한다.
API나 수집 동작을 추가하면 선언과 App Store Connect의 앱 개인정보 답변도 함께 검토한다.
[공통 개념·Xcode 확인 방법](../../README.md#userdefaults와-프라이버시-매니페스트)을 참고한다.

## 빌드와 테스트

저장소 루트에서 `YJApps.xcworkspace`를 연다. 아래 명령도 루트에서 실행한다.

```bash
IOS=$(.github/scripts/pick-simulator.sh iOS '^iPhone')
WATCH=$(.github/scripts/pick-simulator.sh watchOS '^Apple Watch')
xcodebuild -workspace YJApps.xcworkspace -scheme HaruchiFit -destination "id=$IOS" build
xcodebuild -workspace YJApps.xcworkspace -scheme HaruchiFitWatchTests -destination "id=$WATCH" test
xcodebuild -workspace YJApps.xcworkspace -scheme HaruchiComplicationExtension -destination "id=$WATCH" build
```

현재 iOS 테스트 타깃은 없고 Watch 전용 테스트 스킴을 사용한다. Watch 테스트가 공용 모델·집계 규칙도 검증한다.

## 더 읽을 문서

- [제품 설계](docs/specs/shared/2026/2026-09-02-haruchi-fit-product-spec.md)
- [아키텍처·데이터 소유권](docs/specs/shared/2026/2026-09-02-haruchi-fit-architecture.md), [로드맵](docs/specs/shared/2026/2026-09-07-haruchi-fit-roadmap.md)
- [건강 운동 가져오기](docs/specs/shared/2026/2026-09-21-healthkit-workout-import.md)
- [App Store 문구](APPSTORE.md), [공통 개발·CI 안내](../../README.md), [작업 규약](CLAUDE.md)

과거 출시 체크리스트는 당시 기록이다. 현재 매니페스트·빌드 설정은 이 문서에서 링크한 소스 파일을 기준으로 확인한다.
