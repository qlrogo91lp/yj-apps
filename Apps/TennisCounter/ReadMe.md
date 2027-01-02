# Ralli

Apple Watch와 iPhone에서 테니스 점수를 기록하고, 경기 결과와 운동 지표를 함께 남기는 앱이다.
저장소·프로젝트 이름은 `TennisCounter`, 사용자에게 보이는 이름은 Ralli다.
화면은 SwiftUI, 구성은 Feature 단위 MVVM이며 SwiftLint·SwiftFormat으로 스타일을 검사한다.

## 주요 기능과 구성

- 경기 포맷·룰 선택, 득점·undo, 동점 종료, 3세트 경기의 마지막 세트를 10점 매치 타이브레이크로 대체
- iPhone의 경기 요약·캘린더·기록 상세·공유 카드
- Watch의 운동 시간·심박수·칼로리와 문자판 컴플리케이션
- iPhone 잠금화면·Dynamic Island의 Live Activity

점수 입력을 담당하는 기기와 상대 기기의 표시가 WatchConnectivity로 동기화된다.
HealthKit 운동 세션과 운동시간의 기준은 Watch가 소유한다.

| 폴더 | 역할 |
|---|---|
| `iOSApp/` | 요약·기록·온보딩·경기 화면, 기록 저장·Live Activity 서비스 |
| `WatchApp/` | 운동 세션과 경기 입력, 경기 저장 보관함 |
| `Shared/` | 점수·경기 모델, SwiftData 모델, 통신 메시지 |
| `ComplicationApp/` | Watch 문자판 위젯 |
| `TennisLiveActivity/` | iOS Live Activity 확장 |
| `iosTests/`, `watchosTests/` | 플랫폼별 테스트 |

## 데이터는 어디에 저장되는가

| 저장소 | 실제 용도·코드 |
|---|---|
| SwiftData · 점수 | 기존 `default.store`에 경기·세트, 경기 ID·워크아웃 세션 ID, 경기 시작·종료·구간 시간을 저장한다. 이 저장소만 `iCloud.com.yj.TennisCounter`로 미러링한다. CloudKit 컨테이너를 열 수 없으면 같은 파일에 로컬로 저장한다. |
| SwiftData · 건강 지표 | iPhone의 `Health/metrics.store`에 워크아웃 최종값·HealthKit UUID, 경기별 심박·에너지·운동 누적값, 사용자가 지운 운동 UUID를 저장한다. CloudKit을 끄고 폴더 전체를 기기 백업에서 제외한다. |
| HealthKit | Watch가 테니스 운동을 저장한다. iPhone은 사용자가 허용한 테니스 운동·에너지·심박을 읽어 기록과 연결한다. 건강 앱 자체의 기기 간 동기화는 사용자의 건강 설정을 따른다. |
| UserDefaults | 폰·워치 각각의 마지막 경기 옵션, iOS 온보딩 확인 여부, 워치에 저장한 자주 하는 경기 5개까지([SavedMatchStore](WatchApp/Services/SavedMatchStore.swift), 폰과 맞추지 않음) |
| Watch의 UserDefaults 보관함 | 폰의 경기별 저장 ACK를 받을 때까지 [MatchSaveOutbox](WatchApp/Services/MatchSaveOutbox.swift)에 보관하고 재전송 |
| App Group UserDefaults | Watch 앱→컴플리케이션의 운동 활성 상태. `group.com.yj.TennisCounter` |

`UserDefaults`·SwiftData·HealthKit의 차이는 [루트 설정 안내](../../README.md#userdefaults와-프라이버시-매니페스트)를 본다.
폰↔워치 설정 동기화는 메시지로 처리하며, App Group이 두 기기의 저장소를 공유하는 것은 아니다.

### 업데이트와 재설치

구버전은 `Match`·`SetRecord`·`WorkoutSessionRecord`를 한 저장소에 미러링했다. 경기 점수와 함께 경기별 심박·칼로리, 세션 최종값과 건강 운동 UUID도 같은 CloudKit 경로에 들어갈 수 있었다.

- **업데이트** — iPhone에 내려와 있는 기존 저장소를 오프라인에서 연다. 이전 단계에서 경기 지표를 경기 행 ID로, 운동 최종값을 원본 행 ID로 로컬 건강 저장소에 복사한다. 별도 컨텍스트에서 사본을 검증한 뒤 같은 점수 파일을 새 스키마로 전환한다. 쓰기·검증에 실패하면 재시도 화면이 뜨며 같은 원본으로 다시 시작한다. 새 스키마에서는 세트 관계와 경기별 세션 연결이 유지된다. [저장소 구성과 이전](iOSApp/Services/RalliStorage.swift)
- **건강 앱 연결** — 신규 설치는 온보딩 마지막 페이지에서, 기존 사용자는 건강 안내 한 장에서 선택한다. 건너뛰어도 점수 기록과 이전한 로컬 지표를 볼 수 있다. 이후 기록 탭의 하트 버튼에서 연결할 수 있다. 권한 요청을 마친 뒤에는 건강 앱에서 접근 범위를 바꿀 수 있다.
- **재설치** — 동기화된 경기·세트·구간 시각·세션 ID는 같은 iCloud 계정의 점수 저장소에서 복원된다. 건강 앱 연결 후 iPhone은 HealthKit이 반환하는 기간의 테니스 운동을 읽는다. 점수가 없는 운동도 요약·기록·캘린더에 표시한다. 조회가 비었거나 거절됐을 때 기존 경기와 세트를 보존한다.
- **세션 연결** — 워치 수신 기록의 운동 UUID가 일치하면 같은 운동이다. 연결이 없는 Ralli 출처 운동은 기존 세션의 시작·끝 시각이 일치하거나 같은 세션의 모든 경기가 운동 구간에 들고 양방향 후보가 하나일 때 연결한다. 다른 앱에서 기록했거나 구간이 모호하면 독립 운동으로 둔다. 워크아웃 하나에 경기 여러 판을 저장해도 통계에는 운동 한 번으로 집계한다. [연결 규칙](iOSApp/Services/TennisWorkoutLinks.swift)
- **지표와 공유** — 워치가 전송한 측정값을 우선하고, HealthKit의 운동 통계와 해당 운동에 연결된 경기 구간 샘플로 누락된 값을 채운다. 권한·샘플이 없거나 연결 근거가 부족하면 값이 비어 있을 수 있다. 구버전의 경기 종료 시점 누적값까지 재설치로 복원되지는 않는다. 스티커는 로컬 운동의 시간과 활동 칼로리를 사용한다.
- **구버전과 Production** — 이미 설치된 구버전은 기존 CloudKit 컨테이너·레코드 형식에 계속 접근하고 권한·배포 스키마가 허용하면 건강 필드도 다시 쓸 수 있다. 새 빌드는 경기·세트만 미러링한다. 이번 로컬 이전은 Production의 기존 건강 필드나 값을 일괄 삭제하지 않으므로 구버전이 읽을 가능성이 남는다. 실제로 저장된 값·Production 스키마 배포 상태는 이번 작업에서 조회하거나 변경하지 않았다. 출시 전 실제 계정과 기기에서 점수 동기화와 구·신 버전 공존을 확인해야 한다.

## 권한과 Xcode 설정

아래는 저장소의 설정 파일 기준이다. 실제 서명·Developer Portal 설정은 사용하는 개발자 계정에서 확인한다.

| 설정 | 대상·목적 | 확인할 곳 |
|---|---|---|
| HealthKit | iOS·Watch. Watch의 운동·심박·에너지 측정과 저장, iOS의 테니스 운동 읽기·삭제 연동 | [iOS entitlements](TennisCounter.entitlements), [Watch entitlements](TennisCounter%20Watch%20App.entitlements), Signing & Capabilities |
| 건강 읽기·쓰기 설명 | 사용자 동의 화면의 문구 | 타깃 Info / Build Settings의 `NSHealthShareUsageDescription`, `NSHealthUpdateUsageDescription`; [iOS 번역](iOSApp/InfoPlist.xcstrings)·[Watch 번역](WatchApp/InfoPlist.xcstrings) |
| 실제 건강 권한 요청 | Watch는 운동 쓰기와 활동·기초 에너지·심박 읽기를 요청. iOS는 테니스 기록 복원 시 운동·에너지·심박 읽기를, 삭제 시 운동 쓰기 권한을 요청 | [WorkoutSessionService](../../Packages/YJKit/Sources/WorkoutCore/WorkoutSessionService.swift), [WorkoutDeletionService](../../Packages/YJKit/Sources/WorkoutCore/WorkoutDeletionService.swift) |
| App Groups | Watch 앱·컴플리케이션의 `group.com.yj.TennisCounter` | Watch entitlements와 [컴플리케이션 entitlements](ComplicationAppExtension.entitlements) |
| iCloud / CloudKit | iOS 기록 동기화 | iOS entitlements의 컨테이너·서비스 |
| Live Activities | 진행 중 경기 표시. 지원·빈번한 갱신 키가 iOS에 설정됨 | iOS Info의 `NSSupportsLiveActivities`, `NSSupportsLiveActivitiesFrequentUpdates`, [서비스](iOSApp/Services/LiveActivityService.swift) |
| 기존 entitlement | iOS에 HealthKit background-delivery, iOS·Watch·컴플리케이션에 `aps-environment`가 선언됨 | 각 entitlements. 선언만으로 원격 중계나 새 푸시 기능이 구현된 것은 아님 |
| 수출 규정 | iOS·Watch `ITSAppUsesNonExemptEncryption = NO` | 각 타깃 Build Settings |

권한 요청 시점은 [Watch 운동 ViewModel](WatchApp/Features/WorkoutSession/WorkoutSessionViewModel.swift)과 실제 호출 서비스에서 확인한다.
capability·권한 문구·실제 동의 요청의 역할은 [루트 설정 표](../../README.md#설정을-다시-찾을-때)를 본다.

### 타깃 식별자와 언어 설정

| 스킴 | Bundle ID | 최소 OS |
|---|---|---|
| `TennisCounter` | `com.yj.TennisCounter` | iOS 17 |
| `TennisCounter Watch App` | `com.yj.TennisCounter.watchkitapp` | watchOS 10 |
| `RalliComplicationExtension` | `com.yj.TennisCounter.watchkitapp.widget` | watchOS 10 |
| `TennisLiveActivityExtension` | `com.yj.TennisCounter.TennisLiveActivity` | iOS 17 |

컴플리케이션의 실제 타깃명은 `ComplicationAppExtension`이다.
앱·확장 타깃의 Swift Language Version은 현재 `5.0`이다. 설치된 Swift 컴파일러 버전이나 포매터 설정과 구분한다.
식별자·최소 OS·버전·빌드 번호는 General / Build Settings, 파일 원본은
[TennisCounter.xcodeproj/project.pbxproj](TennisCounter.xcodeproj/project.pbxproj)에 있다.
iOS 화면 방향은 세로, 스타일은 Dark로 설정돼 있다.

## 패키지와 Firebase 초기 설정

[로컬 YJKit](../../Packages/YJKit/README.md)을 사용한다. 실제 연결은 다음과 같다.

| 타깃 | 연결한 프로덕트 |
|---|---|
| iOS | ConnectivityCore, PersistenceCore, WorkoutCore, WorkoutUI, WorkoutShareUI, MonitoringCore |
| Watch | ConnectivityCore, WorkoutCore, WorkoutUI, MonitoringCore |
| 컴플리케이션·Live Activity | YJKit 프로덕트 연결 없음 |

Firebase SDK는 [YJKit Package.swift](../../Packages/YJKit/Package.swift)의 `12.0.0` 이상 조건으로 선언돼 있다.
`MonitoringCore`가 `FirebaseCrashlytics`를 사용하며, 앱 진입점은 [AppCrashReporter](Shared/Services/AppCrashReporter.swift)를 초기화한다.

새 체크아웃에서 실제 Crashlytics를 쓰려면 Firebase의 Ralli 프로젝트에서 타깃별 설정을 받아
`iOSApp/GoogleService-Info.plist`, `WatchApp/GoogleService-Info.plist`에 각각 둔다. 이 파일들은 Git에서 제외돼 있다.
설정이 없으면 Debug에서 Noop 리포터로 빌드·테스트할 수 있지만, Release는 dSYM 업로드 스크립트가 누락을 오류로 처리한다.
스크립트는 두 앱 타깃의 Build Phases에 있고 Release에서만 실행된다.
iOS 크래시 수집과 Watch non-fatal·브레드크럼의 확인 범위는 [Crashlytics 연동 기록](docs/plans/shared/2026/2026-09-07-crashlytics-integration.md)을 본다.

## 프라이버시 매니페스트

| 파일 | UserDefaults 사용 사유 |
|---|---|
| [iOS](iOSApp/PrivacyInfo.xcprivacy) | 자체 저장 `CA92.1` |
| [Watch](WatchApp/PrivacyInfo.xcprivacy) | 자체 저장 `CA92.1`, App Group 공유 `1C8F.1` |
| [컴플리케이션](ComplicationApp/PrivacyInfo.xcprivacy) | App Group 공유 `1C8F.1` |

앱 자체 매니페스트에는 추적 없음·별도 수집 항목 없음으로 선언했다. Firebase SDK의 매니페스트는 별도로 포함된다.
App Store Connect의 앱 개인정보 답변에는 SDK까지 포함한 실제 수집 동작을 반영해야 한다.
Live Activity에는 현재 직접 사용하는 UserDefaults가 없어 해당 선언 파일을 추가하지 않았다.
설정을 바꿀 때는 [공통 개념·Xcode 확인 방법](../../README.md#userdefaults와-프라이버시-매니페스트)을 함께 본다.

## 빌드와 테스트

저장소 루트의 `YJApps.xcworkspace`를 연다. 아래 명령도 루트에서 실행한다.

```bash
IOS=$(.github/scripts/pick-simulator.sh iOS '^iPhone')
WATCH=$(.github/scripts/pick-simulator.sh watchOS '^Apple Watch')
xcodebuild -workspace YJApps.xcworkspace -scheme TennisCounter -destination "id=$IOS" test
xcodebuild -workspace YJApps.xcworkspace -scheme 'TennisCounter Watch App' -destination "id=$WATCH" -only-testing:RalliWatchTests test
xcodebuild -workspace YJApps.xcworkspace -scheme RalliComplicationExtension -destination "id=$WATCH" build
xcodebuild -workspace YJApps.xcworkspace -scheme TennisLiveActivityExtension -destination "id=$IOS" build
```

## 더 읽을 문서

공통 스타일 검사는 루트에서 `make lint`, `make format`으로 실행한다. `make fix`는 실제 파일을 수정한다.

- [공통 개발·CI 안내](../../README.md), [YJKit 사용법](../../Packages/YJKit/README.md)
- [iOS 운동 세션 구조](iOSApp/Features/WorkoutSession/README.md), [Watch 운동 세션 구조](WatchApp/Features/WorkoutSession/README.md)
- [App Store 문구 원본](APPSTORE.md)
- [작업 규약](CLAUDE.md): 에이전트·기여자에게 적용하는 수정·검증 규칙

설정 변경 시 이 문서의 목적·값·원본 링크를 함께 갱신한다. 과거 설계·작업 기록은 당시 상태일 수 있으므로 현재 코드를 확인한다.
