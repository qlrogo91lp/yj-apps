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
| SwiftData | 앱 소유 운동·메모·부위 태그, 건강 운동과 지표의 로컬 캐시, 백업 진행 상태 |
| CloudKit private DB | 앱 기록의 백업과 복원 |
| UserDefaults | iOS 온보딩 확인 여부, Watch의 마지막 시작 유형 `startSegmentKind`, 건강 가져오기 쿼리 앵커 |
| App Group UserDefaults | Watch→컴플리케이션의 운동 스냅샷. `group.com.yj.HaruchiFit` |

[Watch ViewModel](WatchApp/Features/Workout/WorkoutViewModel.swift)은 구간 시간을 관리하고,
[iOS 진입점](iOSApp/iOSApp.swift)은 화면과 무관하게 워치 기록을 받아 저장한다.
운동 타입은 HealthKit에서 근력으로 유지하며 근력·유산소의 구간 구분은 앱이 직접 보관한다.

### 업데이트와 새 설치 (YJ-51)

이전 iCloud 지원 빌드는 운동·구간 전체를 미러링했다. YJ-51 빌드는 같은 기본 SwiftData SQLite 파일을
`cloudKitDatabase: .none`으로 연다. 기존 기기에서 업데이트하면 이미 저장된 운동, 혼합 구간, 부위 태그,
메모, 수동 운동과 건강 지표가 로컬에 남는다. 워치 수신, 스티커와 공유, 단축어도 같은 저장소를 사용한다.

iPhone은 기존 iCloud 컨테이너의 private DB에 있는 `HaruchiAppRecordsV1` 영역에서 앱 기록을 별도로
백업한다. 수동 운동의 종류·입력 시각·시간, 워치 앱에서 기록한 시각·시간과 근력/유산소 구간의 종류·순서·길이,
메모와 부위 태그를 백업한다. 건강 앱에서 읽은 운동에는 사용자가 붙인 메모와 태그만 백업한다.
연결 키는 계정별 키로 계산한 HMAC이다. 원본 HealthKit UUID·샘플·건강 앱의 운동 시각과 합성 구간,
심박·활동/총 칼로리는 이 전송 경로에 포함되지 않는다.

1. 기존 기기에서 앱을 삭제하기 전에 업데이트한다. 같은 Apple 계정과 네트워크를 연결한 채 앱을 열고
   **기록** 탭에서 **iCloud 백업 완료**를 확인한다. 처음에는 기존 로컬 기록을 모아 배치로 보낸다.
   오프라인이나 실패 상태에서도 로컬 기록을 사용할 수 있다. 네트워크가 돌아온 뒤 앱을 열거나 **동기화**를 누른다.
2. 새 기기나 재설치 앱은 같은 Apple 계정에서 서버가 확인한 앱 기록을 내려받는다.
   건강 권한 없이도 수동 운동과 워치 구간을 볼 수 있다. 건강 앱 운동에 붙인 메모와 부위 태그는
   **기록 → 건강 운동 연결 대기**에서 확인하고 수정할 수 있다. 연결 전에는 달력·통계·스티커에 날짜를 만들지 않는다.
3. 건강 권한을 허용하면 로컬에서 읽을 수 있는 운동과 지표가 연결된다. 기록에서 당겨서 새로고침하면 건강 기록
   전체를 다시 확인한다. 빈 결과는 기존 값을 지우지 않으며, 앱이 기록한 구간이나 사용자가 붙인 메모를 덮어쓰지 않는다.
   새 건강 가져오기는 활동과 기초 에너지를 모두 읽었을 때 총 칼로리를 채운다. 기존 로컬의 지표 열은 보존한다.
   같은 운동에 서로 다른 구간 원본이 있으면 상세의 **이 운동의 다른 버전**에서 확인할 수 있고 집계에는 한 번만 반영된다.
4. 삭제는 앱 백업에도 반영된다. 삭제가 서버에서 확인되면 늦게 도착한 워치 기록이나 건강 앱 전체 조회로 되살아나지
   않는다. 운동 자체는 건강 앱에 남는다. 백업을 처음 확인한 계정에 로컬 사본을 연결하며, 다른 계정으로 바꾸면 기존 사본은
   기기에 남고 백업은 일시 중지된다. 원래 계정에 다시 로그인하면 이어서 처리한다.

백업 완료 전에 앱을 삭제하면 서버에 도달하지 않은 새 기록과 편집·삭제는 복원할 수 없다.
이전 미러링 서버에만 남아 있는 기록은 현재 빌드에서 복원하지 못한다. 그 구형 영역의 Development 스키마와
구간 관계 fixture가 검증될 때 읽기 전용 변환을 평가한다. 앱이 꺼져 있는 동안이나 구버전에서 지웠을 때
서버에 남은 삭제 이력을 이 빌드가 추정할 수는 없다. 구버전은 계속 기존 미러링을 사용할 수 있다.

#### 실제 기기에서 확인할 항목

- 격리된 Development 계정과 두 기기에서 기존 앱 위 업데이트, 첫 배치 도중 강제 종료·재시도, 백업 완료 뒤
  삭제/재설치와 기기 변경을 확인한다. 건강 권한 거부→허용, 워치 지연 배달, 별개 수동 운동, 부위·메모 수정과
  삭제, iCloud 해제와 계정 변경, 기존 스티커·공유를 대조한다.
- 같은 건강 운동의 UUID가 두 기기에 그대로 연결되는지 확인한다. iCloud 건강 동기화와 별개로 복제되거나
  다시 가져온 운동은 새 UUID를 얻을 수 있어 날짜나 길이만으로 연결하지 않는다.
- Development에서 전송 키, 암호화 필드와 긴 메모의 파일 첨부, 서버 change tag 충돌, 계정 바뀌는 동안의 전송,
  한 기기가 오프라인일 때의 편집·삭제를 확인한다. 실제 구형 스키마·관계 fixture와 서버 전용 레거시 복원은 아직
  검증하지 못했다.
- App Review Guidelines 5.1.3(ii)는 iCloud의 개인 건강정보 저장을 제한한다. 사용자가 쓴 메모, 운동 시간·종류·구간·부위와
  파생 연결값이 해당하는지는 확인이 필요하다. private DB·암호화만으로 허용 여부를 판단할 수 없으므로 공개 배포 전에 실제 필드를
  Apple과 확인한다. Production에는 새 스키마를 승격하지 않았다. [App Review Guidelines 5.1.3](https://developer.apple.com/app-store/review/guidelines/#health-and-health-research)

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
| iCloud / CloudKit | iOS entitlement. 전용 private zone에서 앱 기록 백업 | [iOS entitlements](HaruchiFit.entitlements), [앱 진입점](iOSApp/iOSApp.swift) |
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
