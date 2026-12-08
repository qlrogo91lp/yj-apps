# CloudKit 이력 저장소의 속성 이름 변경으로 인한 실행 크래시

- 브랜치: `fix/haruchi-store-rename-crash`
- 상태: 구현·자동 검증·시뮬레이터 종단 확인 완료. 실기기 확인 대기.

## 증상

HaruchiFit iOS 가 실행 직후 크래시한다. `iOSApp.swift` 가 부르는 `WorkoutStorageMigration.open()` 에서
`NSCocoaErrorDomain 134110` 이 난다.

> Properties cannot be renamed in stores that are used with CloudKit.
> Cannot rename 'WorkoutBackupEntry.isDeleted' to 'WorkoutBackupEntry.hasDeletionMarker'.

## 원인과 시간순

| 시점 | 내용 |
|---|---|
| 11/19 빌드 (`9fbb1ef`) | 기본 SwiftData 저장소를 CloudKit 미러링으로 열었다. 저장소에 CloudKit 이력 테이블(`ANSCK*`)이 생겼다 |
| 12/3 빌드 (`df51b1f`, YJ-51) | `cloudKitDatabase: .none` 으로 바꾸고 `WorkoutBackupEntry` 를 추가했다. 컬럼 이름은 `isDeleted` |
| 12/4 커밋 `ca9ffe4` | `@Attribute(originalName: "isDeleted") var hasDeletionMarker` 로 이름을 바꿨다 |

Core Data 는 CloudKit 이력이 있는 저장소에서 어떤 이름 변경도 거부한다. `.none` 으로 열어도 같다.
`isDeleted` 컬럼이 있던 12/3 빌드는 개발 기기에만 설치됐다 (TestFlight·App Store 빌드에는 없었다).

## 변경

- `WorkoutBackupState.swift`: `originalName` 을 뺐다. `isDeleted` 컬럼은 버려지고 `hasDeletionMarker` 가 새로 더해진다. 삭제 표식은 false 로 초기화된다.
- `WorkoutStorageMigration.swift`: 스키마 변경은 추가만 가능하다는 규칙을 doc comment 로 남겼다.
- `WorkoutStorageMigrationTests.swift`: 스키마에 이름 변경이 없음을 보는 구조 가드와, 12/3 스키마로 만든 저장소를 다시 여는 데이터 보존 테스트를 더했다.

## 규칙: 이 저장소는 추가만 한다

이 저장소는 CloudKit 이력을 가질 수 있다. 스키마 변경은 **속성·엔티티 추가만** 한다.
`originalName` (엔티티·속성 이름 변경)을 쓰지 않는다. 쓰면 앱이 저장소를 열지 못한다.
테스트 저장소에는 CloudKit 이력을 흉내 낼 방법이 없어, `schemaRenamesNoProperty` 가 스키마 자체를 지킨다.

## 검증

실기기 저장소를 읽기 전용으로 복사해 임시 macOS 하니스와 시뮬레이터에서 확인했다.

- 현재 스키마(`originalName` 있음): 134110 재현.
- `originalName` 없는 스키마: 저장소가 열린다. 기록 412 · 구간 434 · 메모 · 백업 항목 17 · 백업 상태 1 이 그대로 남고, 컬럼이 `ZHASDELETIONMARKER` 가 된다.
- `originalName` 스키마로 만든 저장소는 수정된 스키마로 마이그레이션 없이 다시 열리고 표식도 유지된다 (`renamingIdentifier` 는 버전 해시에 들어가지 않는다).
- `xcodebuild -scheme HaruchiFitWatchTests` 전체 243개 통과, 실패 0개. `schemaRenamesNoProperty` 는 수정 전 실패, 수정 후 통과했다.
- `xcodebuild -scheme HaruchiFit` iOS 빌드 성공. HaruchiFit 의 swiftlint 위반 0개, swiftformat 통과.
- 시뮬레이터에 빌드한 앱을 설치하고 실기기 저장소 복사본을 넣어 실행했다. 12초 뒤에도 프로세스가 살아 있고, `ZWORKOUTRECORD` 412 · `ZSEGMENT` 434 · `ZWORKOUTBACKUPENTRY` 17, `ZHASDELETIONMARKER` 컬럼을 확인했다.

## 실기기 확인

이 브랜치를 Xcode 로 **덮어 설치**한다. 앱을 삭제하면 기록이 사라지므로 삭제하지 않는다.
