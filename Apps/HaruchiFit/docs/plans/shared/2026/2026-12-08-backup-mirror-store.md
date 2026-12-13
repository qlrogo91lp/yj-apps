# 하루치 iCloud 백업을 미러링 저장소로 바꾸는 구현 플랜

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 12/3(YJ-51)에 직접 만든 CloudKit 백업 엔진을 걷어내고, iCloud 에 올릴 내용만 담는 작은 SwiftData 저장소를 자동 미러링에 맡긴다.

**Architecture:** 기록 저장소(`default.store`)는 지금처럼 로컬 전용(`.none`)으로 두고 화면은 계속 여기만 읽는다.
그 옆에 `backup.store` 를 새로 두어 CloudKit 자동 미러링(`.automatic`)으로 연다. 여기에는 `WorkoutBackupPayload`(앱이 기록한 시각·구간, 메모, 부위 태그)와 삭제 표식만 들어간다.
두 저장소는 네트워크가 끼지 않는 로컬 함수 `WorkoutBackupReconciler.run` 이 맞춘다. 서버와의 송수신·재시도·계정 처리는 시스템 미러링이 한다.

**Tech Stack:** SwiftData + CloudKit(private DB) 자동 미러링 · CryptoKit(SHA-256) · Swift Testing · iOS 17

**Spec:** 별도 스펙 없음. 2026-12-08 대화에서 확정한 설계를 아래 "결정" 에 옮겼다.
배경은 `docs/logs/2026/2026-12-08-store-rename-crash.md` (YJ-58) 와 `README.md` 의 "업데이트와 새 설치 (YJ-51)".

**Linear:** YJ-59. YJ-56(백업 진행 표시)은 이 플랜이 그 화면을 없애므로 함께 닫는다.

## 결정

사용자가 정한 것:

- **방식 B.** 기록 저장소는 그대로 두고 올릴 것만 담는 미러링 저장소를 옆에 둔다. 기록 모델을 둘로 쪼개는 방식(Ralli 와 같은 구조)은 화면·집계 39개 파일과 1.0.1 사용자 저장소 이전이 필요해 택하지 않았다
- **건강 앱에서 읽은 값은 iCloud 에 올리지 않는다.** 칼로리·심박·HealthKit UUID, 건강 앱 운동의 시각·시간·종류는 기기에만 둔다 (App Review Guidelines 5.1.3(ii), Ralli 와 같은 선)
- **주기적 동기화와 상태 문구를 두지 않는다.** Ralli 처럼 시스템이 뒤에서 처리한다
- **1.1.0 업로드는 이 작업 뒤로 미룬다.** 12/3 엔진으로 나간 빌드가 없으므로 그 엔진이 Development 서버에 올린 백업(`HaruchiAppRecordsV1` 영역)은 버린다

구현하면서 내가 정한 것 (검토 대상):

- **병합 함수는 남긴다.** 대화에서는 3방향 병합을 뺀다고 했지만, 기준값이 없으면 오래된 기기가 새 기기의 편집을 되돌린다.
  `WorkoutBackupPayload.merge(base:local:remote:)` 와 원장(`WorkoutBackupEntry`)은 이미 있고 테스트돼 있으며 네트워크와 무관하다. 그대로 쓴다
- **건강 운동 연결 키는 계정 키 없이 계산한다.** `hk-v2-` + SHA-256(`"HaruchiFit/health-link/v2/" + UUID`).
  12/3 엔진의 HMAC 은 키를 같은 private DB 에 저장했으므로 DB 를 읽을 수 있는 쪽에는 추가 보호가 없었다. UUID 는 무작위 122비트라 해시만으로 되돌릴 수 없다.
  키를 서버에서 받아올 필요가 없어져 `WorkoutBackupState` 가 통째로 사라진다
- **계정 묶기를 없앤다.** iCloud 계정이 바뀌면 시스템이 `backup.store` 를 비우고, 맞추기 함수가 이 기기의 기록을 새 계정에 다시 올린다. 기록 저장소는 영향받지 않는다
- **백업 저장소는 엔티티 하나, 관계 없음.** 내용은 JSON `Data` 한 칸에 둔다. Production 스키마는 추가만 되므로 열을 늘리지 않을 구조를 택했다.
  엔티티 이름은 `CloudWorkout` (레코드 타입 `CD_CloudWorkout`). 11/19 에 배포된 `CD_WorkoutRecord` · `CD_Segment` 와 겹치지 않는다
- **두 컨테이너로 연다** (Ralli `RalliStorage` 와 같은 모양). 한 컨테이너에 설정 둘을 넣는 방식은 이 저장소에서 검증된 적이 없다

## Global Constraints

- 최소 버전 iOS 17 · watchOS 10 그대로
- `default.store` 스키마 변경은 **추가·삭제만.** `originalName`(이름 변경)을 쓰지 않는다. `schemaRenamesNoProperty` 테스트가 지킨다 (YJ-58)
- `CloudWorkout` 은 CloudKit 제약을 지킨다: 모든 속성에 기본값 또는 optional, `.unique` 없음, 관계 없음. Production 배포 뒤에는 속성 추가만 된다
- `CloudWorkout.payload` 에는 `WorkoutBackupPayload` 만 인코딩한다. 칼로리·심박·HealthKit UUID 를 넣지 않는다
- 새 화면 문자열 없음. `backup_*` 15개 키는 지운다
- 테스트는 Swift Testing, `watchosTests/Models/` 에 둔다. 그래서 새 영속 코드는 `Shared/Persistence/` 에 둔다 (워치 앱은 실행 중에 SwiftData 를 쓰지 않는다)
- CloudKit 컨테이너 `iCloud.com.yj.HaruchiFit` · 엔타이틀먼트는 바꾸지 않는다
- 본인 아이폰(실제 기록이 있는 기기)에는 **TestFlight 로만** 설치한다. Xcode Debug 빌드는 Development 환경에 올린다
- 브랜치 `feat/haruchi-backup-mirror-store`, 워크트리 `../yj-apps-worktrees/haruchi-backup-mirror-store`. main 작업 폴더에는 Ralli 쪽 미커밋 변경이 있으니 건드리지 않는다
- 커밋은 gitmoji, 작업마다 하나. PR 은 마지막에 하나 올리고 머지하지 않는다
- 실기기 저장소 복사본(`/private/tmp/claude-501/s/645526528326/scratchpad/device-after/`)은 개인 기록이다. 저장소나 테스트 fixture 에 넣지 않는다

테스트 명령 (아래 작업에서 `<Suite>` 만 바꿔 쓴다):

```bash
WATCH=$(.github/scripts/pick-simulator.sh watchOS '^Apple Watch')
xcodebuild -workspace YJApps.xcworkspace -scheme "HaruchiFitWatchTests" -destination "id=$WATCH" \
  -only-testing:HaruchiFitWatchTests/<Suite> test
```

## Review Focus

1. **맞추기의 저장이 다시 맞추기를 부른다.** 저장 알림과 원격 변경 알림이 둘 다 맞추기를 예약한다. 바뀐 게 없으면 저장하지 않아야 되먹임이 끊긴다 → `secondRunSavesNothing` (작업 4)
2. **오래된 기기가 새 편집을 되돌린다.** 예전 폰을 다시 켰을 때 그 폰의 옛 메모가 iCloud 를 덮으면 안 된다 → `staleDeviceTakesNewerEditInsteadOfRevertingIt` (작업 4)
3. **같은 키의 행이 둘 내려온다.** CloudKit 은 유일 제약이 없어 재설치 직후 양쪽에서 만든 행이 겹친다. 하나로 접히고 삭제 표식이 이겨야 한다 → `duplicateRowsCollapseAndDeletionWins` (작업 3)
4. **iCloud 로그아웃·계정 변경으로 백업 저장소가 비워진다.** 기록은 그대로이고 다시 로그인하면 백업이 다시 채워져야 한다 → `emptiedCloudStoreIsRefilled` (작업 4), 실제 동작은 작업 7
5. **상세 시트가 띄운 기록을 복원·삭제가 건드린다.** 열려 있는 동안은 맞추기를 통째로 건너뛴다 → `skipsWhileARecordIsProtected` (작업 4)
6. **11/19 빌드가 같은 미러링 영역에 남긴 `CD_WorkoutRecord` 레코드.** 새 모델에 없는 타입을 만났을 때 가져오기가 멈추지 않는지는 테스트로 못 본다 → 작업 7 수동 확인. 멈추면 Development 환경을 초기화한다

## File Structure

| 파일 | 역할 |
|---|---|
| `Shared/Persistence/CloudWorkout.swift` (새) | 미러링되는 유일한 모델 |
| `Shared/Persistence/WorkoutBackupStorage.swift` (새) | `backup.store` 를 연다. 미러링 실패 시 같은 파일을 로컬로 연다 |
| `Shared/Persistence/ModelContext+CloudWorkout.swift` (새) | 백업 저장소 읽기(겹친 행 접기)·쓰기 |
| `Shared/Persistence/WorkoutBackupReconciler.swift` (새) | 두 저장소를 맞추는 함수 하나 |
| `Shared/Persistence/ModelContext+WorkoutBackup.swift` | 키 계산, 원장 비교. 계정·전송 시도 관련 함수 제거 |
| `Shared/Persistence/WorkoutBackupState.swift` | `WorkoutBackupState` 삭제, `WorkoutBackupEntry` 축소. 파일 이름을 `WorkoutBackupEntry.swift` 로 바꾼다 |
| `Shared/Persistence/WorkoutStorageMigration.swift` | 스키마에서 `WorkoutBackupState` 제거 |
| `Shared/Persistence/ModelContext+WatchRecord.swift` · `ModelContext+RecordDeletion.swift` · `WorkoutRecord+Import.swift` | 키를 상태 객체 없이 계산 |
| `iOSApp/Services/WorkoutBackupCoordinator.swift` | 두 컨텍스트를 들고 맞추기를 부르는 얇은 객체로 다시 쓴다 |
| `iOSApp/Services/WorkoutBackupCloudStore.swift` | 삭제 |
| `iOSApp/iOSApp.swift` | 30초 반복·계정 알림 제거, 원격 변경 알림 연결 |
| `iOSApp/ContentView.swift` · `iOSApp/Localizable.xcstrings` | 상태 줄과 `backup_*` 문자열 제거 |

---

### Task 1: 직접 만든 네트워크 엔진과 상태 줄을 걷어낸다

끝나면 앱은 백업을 하지 않는다 (작업 5에서 다시 잇는다). `Shared/` 의 원장 코드는 그대로 남아 테스트가 계속 통과한다.

**Files:**
- Delete: `iOSApp/Services/WorkoutBackupCloudStore.swift`, `iOSApp/Services/WorkoutBackupCoordinator.swift`
- Modify: `iOSApp/iOSApp.swift`, `iOSApp/ContentView.swift`, `iOSApp/Localizable.xcstrings`

**Interfaces:**
- Produces: `HaruchiFitApp` 에 `backup` 관련 멤버가 없다. `ContentView` 는 `WorkoutBackupCoordinator` 를 모른다

- [ ] **Step 1:** `iOSApp.swift` 에서 `backup` StateObject 와 그 주입, `.task(id: scenePhase)` 30초 반복, `.CKAccountChanged` 수신, `ModelContext.didSave` 수신, `sync.protectedRecordID` 의 `onChange`, `scheduleBackup()`, `backupAfterSave`, `import CloudKit` 을 지운다. HealthKit 동기화(`sync.sync()`)를 부르는 `onChange(of: scenePhase)` 는 남긴다
- [ ] **Step 2:** `ContentView.swift` 에서 `.safeAreaInset`, `backupFooter`, `backupRowLayout`, `backupAction`, `syncButton`, `backupLabel`, `backup` · `sync` · `dynamicTypeSize` 프로퍼티를 지운다. 탭 셸과 알림만 남는다
- [ ] **Step 3:** `Localizable.xcstrings` 에서 `backup_` 로 시작하는 15개 키를 지운다. `grep -c '"backup_' iOSApp/Localizable.xcstrings` → `0`
- [ ] **Step 4:** 두 서비스 파일을 지운다
- [ ] **Step 5:** 빌드와 테스트

```bash
IOS=$(.github/scripts/pick-simulator.sh iOS '^iPhone')
xcodebuild -workspace YJApps.xcworkspace -scheme "HaruchiFit" -destination "id=$IOS" build
xcodebuild -workspace YJApps.xcworkspace -scheme "HaruchiFitWatchTests" -destination "id=$WATCH" test
```
Expected: 빌드 성공, 테스트 전부 통과 (`Shared/` 를 안 건드렸다)

- [ ] **Step 6:** Commit — `🔥 remove: 하루치핏의 직접 만든 CloudKit 백업 전송과 상태 줄을 걷어낸다`

---

### Task 2: 연결 키를 계정 키 없이 계산하고 원장을 줄인다

**Files:**
- Modify: `Shared/Persistence/ModelContext+WorkoutBackup.swift`, `Shared/Persistence/WorkoutBackupState.swift` (→ `WorkoutBackupEntry.swift` 로 이름 변경), `Shared/Persistence/WorkoutStorageMigration.swift`, `Shared/Persistence/ModelContext+WatchRecord.swift`, `Shared/Persistence/ModelContext+RecordDeletion.swift`, `Shared/Persistence/WorkoutRecord+Import.swift`
- Test: `watchosTests/Models/WorkoutBackupMergeTests.swift`, `watchosTests/Models/WorkoutStorageMigrationTests.swift`, `watchosTests/Models/WatchRecordSaveTests.swift`

**Interfaces:**
- Produces:
  - `extension ModelContext { nonisolated static func healthBackupName(_ uuid: UUID) -> String }` — `"hk-v2-"` + SHA-256(`"HaruchiFit/health-link/v2/" + uuid.uuidString`) 의 소문자 16진수 64자
  - `func prepareWorkoutBackup() throws` (인자 없음)
  - `func isWorkoutDeleted(names: Set<String>) throws -> Bool`
  - `final class WorkoutBackupEntry` — 속성 `name: String`, `hasDeletionMarker = false`, `serverDeleted = false`, `serverPayload: Data?`, `init(name: String)`, `func base() throws -> WorkoutBackupPayload?`
  - `struct WorkoutBackupChange { let name: String; let payload: WorkoutBackupPayload? }` (`systemFields` 없음)
  - `WorkoutStorageMigration.schema` = `[WorkoutRecord, Segment, WorkoutBackupEntry]`
- 없어지는 것: `WorkoutBackupState`, `workoutBackupState()`, `bindWorkoutBackup(to:)`, `markWorkoutBackupAttempt(_:)`, `WorkoutBackupEntry` 의 `localHealthID` · `systemFields` · `attemptedPayload`

- [ ] **Step 1: 실패하는 테스트를 쓴다** — `WorkoutBackupMergeTests` 에 추가

```swift
@Test func healthBackupNameIsStableAndHidesTheUUID() {
    let uuid = UUID(uuidString: "0F2A0179-074D-46F9-AEA7-90B4378F42D6")!
    let name = ModelContext.healthBackupName(uuid)
    #expect(name == ModelContext.healthBackupName(uuid))
    #expect(name.hasPrefix("hk-v2-") && name.count == 6 + 64)
    #expect(!name.localizedCaseInsensitiveContains("0F2A0179"))
    #expect(name != ModelContext.healthBackupName(UUID()))
}

/// 앱 키로 지운 운동이 나중에 HealthKit UUID 를 달고 다시 와도 되살아나지 않는다.
@Test func deletedWatchRecordStaysDeletedWhenItReturnsWithAHealthID() throws {
    let context = try GrassFixture.makeContext()
    let appID = UUID()
    var message = watchMessage(uuid: nil); message.appRecordID = appID   // watchMessage 가 uuid: UUID? 를 받게 고친다
    try context.saveWatchRecord(message)
    let record = try #require(context.fetch(FetchDescriptor<WorkoutRecord>()).first)
    #expect(context.deleteRecord(record))
    message.healthKitUUID = UUID()
    try context.saveWatchRecord(message)
    #expect(try context.fetch(FetchDescriptor<WorkoutRecord>()).isEmpty)
}
```

`WorkoutRecordMessage` 의 실제 이니셜라이저·가변성에 맞춰 메시지를 만든다 (필드를 바꿀 수 없으면 두 메시지를 따로 만든다).

- [ ] **Step 2:** 실행해서 컴파일 실패(`healthBackupName` 없음)를 확인한다 — `<Suite>` = `WorkoutBackupMergeTests`
- [ ] **Step 3: 구현**
  - `healthBackupName` 을 `appBackupName` 옆에 둔다 (`import CryptoKit`)
  - `prepareWorkoutBackup()`: `healthKitUUID` 가 있으면 `backupLink = healthBackupName(uuid)`, 없고 건강 가져오기가 아니면 지금처럼 앱 키. 원장 이름을 고치던 두 번째 반복은 지운다. 대신 이름이 `hk-v1-` 로 시작하는 원장 행을 지운다 (출시된 적 없는 12/3 빌드의 HMAC 키)
  - `saveWatchRecord`: `link = uuid.map(healthBackupName) ?? id.map(appBackupName)`. 삭제 검사는 건강 키와 앱 키 **둘 다** 넘긴다
  - `deleteRecord`: `name = record.backupLink ?? uuid.map(healthBackupName) ?? appBackupName(appID)`
  - `applyImportedWorkouts`: 삭제된 운동을 `deletedLinks.contains(healthBackupName(workout.uuid))` 로 거른다. `WorkoutImportPlanner.inserts(existing:)` 에는 빈 집합을 넘긴다
  - `applyWorkoutBackupPage` · `acknowledgeWorkoutBackup` · `pendingWorkoutBackup`: `attemptedPayload` · `systemFields` 분기를 지운다. `keepingEmptyAnnotation` 은 `base != nil` 하나로 판단한다
- [ ] **Step 4: 기존 테스트를 새 인터페이스로 고친다**
  - `WorkoutBackupMergeTests`: `fixtureState` 와 `prepareWorkoutBackup(using:)` 호출을 인자 없는 형태로 바꾼다. `anotherAccountCannotRebindExistingRecordsOrPendingEdits` 와 `earlierBatchAckDoesNotAdvanceUnconfirmedRows` 는 없어진 기능이라 지운다. `acknowledgementOfEarlierEditDoesNotMarkLaterEditAsComplete` 는 `markWorkoutBackupAttempt` 호출만 빼고 남긴다
  - `WorkoutStorageMigrationTests`: `reopensPreviousSQLiteAndResumesAnUnacknowledgedBatch` 를 `reopensPreviousSQLiteAndListsItsRecordsForBackup` 으로 바꾼다. 1.0.1 스키마 저장소를 `open(url:)` 로 열고 `prepareWorkoutBackup()` 뒤 `pendingWorkoutBackup().count == 2`, `acknowledgeWorkoutBackup` 뒤 비는 것까지 본다. `reopens1203DevStoreAndKeepsData` 는 `workoutBackupState()` 단언을 빼고, `DevStore1203` 의 `WorkoutBackupState` 엔티티는 그대로 시드한다 (엔티티 삭제 이전을 이 테스트가 덮는다)
- [ ] **Step 5:** 전체 워치 테스트 통과, iOS 빌드 성공 확인
- [ ] **Step 6:** Commit — `♻️ refactor: 하루치핏 백업 키를 계정 키 없이 계산하고 원장을 줄인다`

기기 저장소 복사본으로 미리 확인한 것: `WorkoutBackupState` 엔티티와 열 4개를 뺀 스키마가 CloudKit 이력이 있는 실기기 저장소를 연다 (운동 413 · 구간 435 · 원장 18 유지, 2026-12-08 macOS 하네스).

---

### Task 3: 미러링 저장소와 읽기·쓰기

**Files:**
- Create: `Shared/Persistence/CloudWorkout.swift`, `Shared/Persistence/WorkoutBackupStorage.swift`, `Shared/Persistence/ModelContext+CloudWorkout.swift`
- Test: `watchosTests/Models/CloudWorkoutTests.swift` (새)

**Interfaces:**
- Consumes: `WorkoutBackupChange`, `WorkoutBackupPayload.merge(base:local:remote:)`
- Produces:
  - `@Model final class CloudWorkout { var key: String = ""; var payload: Data?; var hasDeletionMarker: Bool = false; init(key: String) }`
  - `enum WorkoutBackupStorage { static var schema: Schema; static var defaultURL: URL; static func open(url: URL? = nil, cloud: Bool, inMemory: Bool = false) throws -> ModelContainer }`
    - `defaultURL` = 기본 저장소와 같은 폴더의 `backup.store` (`ModelConfiguration().url.deletingLastPathComponent()`)
    - `cloud: true` 면 `.automatic` 으로 열고, 던지면 같은 URL 을 `.none` 으로 연다. `inMemory` 는 이름을 `UUID().uuidString` 으로 준 `.none` 설정 (`GrassFixture` 와 같은 이유)
  - `extension ModelContext { func cloudWorkoutChanges() throws -> [WorkoutBackupChange]; func writeCloudWorkouts(_ changes: [WorkoutBackupChange]) throws }`
    - `cloudWorkoutChanges`: 키마다 하나를 이름순으로 돌려준다. 삭제 표식이면 `payload == nil`. `key` 가 빈 행과 표식도 내용도 없는 행은 건너뛴다. 같은 키가 여럿이면 접는다 — 하나라도 삭제 표식이면 삭제, 아니면 `.sortedKeys` 로 인코딩한 바이트 순서로 정렬해 `merge(base: nil, …)` 로 합친다. 첫 행에 결과를 쓰고 나머지를 지운 뒤 저장한다. 접을 게 없으면 저장하지 않는다
    - `writeCloudWorkouts`: 키로 찾아 고치거나 새로 넣고 저장한다. `payload == nil` 이면 `hasDeletionMarker = true`, `payload = nil`. 인코딩은 `.sortedKeys`

- [ ] **Step 1: 실패하는 테스트를 쓴다**

```swift
@MainActor
struct CloudWorkoutTests {
    private func makeCloud() throws -> ModelContext {
        ModelContext(try WorkoutBackupStorage.open(cloud: false, inMemory: true))
    }

    @Test func writtenChangesReadBack() throws {
        let cloud = try makeCloud()
        try cloud.writeCloudWorkouts([.init(name: "app-v1-a", payload: .init(memo: "Legs")),
                                      .init(name: "hk-v2-b", payload: nil)])
        let changes = try cloud.cloudWorkoutChanges()
        #expect(changes.map(\.name) == ["app-v1-a", "hk-v2-b"])
        #expect(changes[0].payload?.memo == "Legs" && changes[1].payload == nil)
        try cloud.writeCloudWorkouts([.init(name: "app-v1-a", payload: .init(memo: "Back"))])
        #expect(try cloud.fetchCount(FetchDescriptor<CloudWorkout>()) == 2)
        #expect(try cloud.cloudWorkoutChanges().first?.payload?.memo == "Back")
    }

    @Test func duplicateRowsCollapseAndDeletionWins() throws {
        let cloud = try makeCloud()
        for memo in ["One", "Two"] {
            let row = CloudWorkout(key: "app-v1-a")
            row.payload = try JSONEncoder().encode(WorkoutBackupPayload(memo: memo))
            cloud.insert(row)
        }
        for marked in [false, true] {
            let row = CloudWorkout(key: "hk-v2-b")
            row.hasDeletionMarker = marked
            row.payload = marked ? nil : try JSONEncoder().encode(WorkoutBackupPayload(memo: "Late edit"))
            cloud.insert(row)
        }
        try cloud.save()
        let changes = try cloud.cloudWorkoutChanges()
        #expect(changes.map(\.name) == ["app-v1-a", "hk-v2-b"])
        #expect(changes[0].payload?.memo == "One\n\nTwo")
        #expect(changes[1].payload == nil)
        #expect(try cloud.fetchCount(FetchDescriptor<CloudWorkout>()) == 2)
    }

    @Test func schemaIsCloudKitCompatible() {
        let entity = WorkoutBackupStorage.schema.entities
        #expect(entity.map(\.name) == ["CloudWorkout"])
        #expect(entity[0].relationships.isEmpty)
        #expect(entity[0].attributes.allSatisfy { $0.isOptional || $0.defaultValue != nil })
        #expect(entity[0].attributes.allSatisfy { !$0.isUnique })
    }
}
```

- [ ] **Step 2:** 실행해서 컴파일 실패를 확인한다 — `<Suite>` = `CloudWorkoutTests`
- [ ] **Step 3:** 세 파일을 구현한다
- [ ] **Step 4:** 테스트 통과 확인
- [ ] **Step 5:** Commit — `✨ feat: 하루치핏에 iCloud 로 미러링할 백업 저장소를 추가한다`

---

### Task 4: 두 저장소를 맞추는 함수

**Files:**
- Create: `Shared/Persistence/WorkoutBackupReconciler.swift`
- Modify: `Shared/Persistence/ModelContext+WorkoutBackup.swift`
- Test: `watchosTests/Models/WorkoutBackupReconcilerTests.swift` (새)

**Interfaces:**
- Consumes: 작업 2·3의 전부
- Produces:
  - `@MainActor enum WorkoutBackupReconciler { @discardableResult static func run(records: ModelContext, cloud: ModelContext, canApplyRemote: Bool = true) throws -> Bool }` — 어느 쪽이든 저장했으면 `true`
  - `extension ModelContext { func unseenWorkoutBackup(in changes: [WorkoutBackupChange]) throws -> [WorkoutBackupChange] }` — 원장의 기준값과 다른 것만 (원장 없음 포함). 비교는 디코딩한 `WorkoutBackupPayload` 의 `==` 와 삭제 여부로 한다
  - `pendingWorkoutBackup(missingFrom present: Set<String>? = nil)` — `present` 를 주면, 기준값이 있는데(`serverPayload != nil` 또는 `serverDeleted`) 이름이 `present` 에 없는 것도 현재 내용으로 돌려준다

`run` 의 순서 (이 순서가 결정이다):

1. `canApplyRemote == false` 면 아무것도 하지 않고 `false`
2. `records.prepareWorkoutBackup()`
3. `remote = cloud.cloudWorkoutChanges()`
4. `incoming = records.unseenWorkoutBackup(in: remote)` → 비어 있지 않으면 `records.applyWorkoutBackupPage(incoming)`
5. `records.consolidateWorkoutBackupDuplicates()`, 바뀐 게 있으면 `records.save()`
6. `pending = records.pendingWorkoutBackup(missingFrom: Set(remote.map(\.name)))` → 비어 있지 않으면 `cloud.writeCloudWorkouts(pending)` 뒤 `records.acknowledgeWorkoutBackup(pending)`
7. 던지면 호출부가 두 컨텍스트를 `rollback()` 한다 (작업 5)

백업 저장소에 **행이 없는 것은 삭제가 아니다.** 삭제는 `hasDeletionMarker` 행으로만 전해진다.

- [ ] **Step 1: 실패하는 테스트를 쓴다.** 기기 하나는 `(records, cloud)` 컨텍스트 쌍이다. 미러링은 한쪽 `CloudWorkout` 행 전체를 다른 쪽에 베끼는 도우미로 흉내 낸다

```swift
@MainActor
struct WorkoutBackupReconcilerTests {
    private struct Device {
        let records: ModelContext
        let cloud: ModelContext
        init() throws {
            records = try GrassFixture.makeContext()
            cloud = ModelContext(try WorkoutBackupStorage.open(cloud: false, inMemory: true))
        }
        @discardableResult func reconcile(canApplyRemote: Bool = true) throws -> Bool {
            try WorkoutBackupReconciler.run(records: records, cloud: cloud, canApplyRemote: canApplyRemote)
        }
    }

    /// 시스템 미러링 흉내: `to` 의 행을 `from` 의 행으로 바꾼다.
    private func mirror(from: Device, to: Device) throws { /* 행 전부 삭제 후 key·payload·hasDeletionMarker 복사, save */ }
```

  각 테스트가 단언할 것:

  - `firstRunUploadsAppDataOnly` — 워치 기록(HealthKit UUID · 활동 140 · 총 192 · 심박 142, 구간 둘), 수동 기록, 메모 없는 건강 가져오기, 메모 `"Good"` 이 달린 건강 가져오기를 넣고 `reconcile()`. 행은 3개. 모든 `payload` 를 문자열로 바꿨을 때 `"alories"`, `"eart"`, 두 UUID 의 `uuidString` 이 들어 있지 않다. 건강 가져오기 행의 디코딩 결과는 `workout == nil && memo == "Good"`
  - `freshDeviceRestoresRecordsAndWaitingAnnotation` — 위 기기를 새 기기로 `mirror` 한 뒤 새 기기 `reconcile()`. 워치·수동 기록의 시각·구간·메모가 같다. 건강 운동의 메모는 `isHealthLinkPending == true` 인 기록으로 온다. 이어서 같은 UUID 로 `applyImportedWorkouts` 하면 그 기록에 칼로리가 채워지고 기록 수가 늘지 않는다
  - `deletionReachesAnotherDeviceAndSurvivesReplay` — A 에서 지우고 `reconcile`, B 로 `mirror`, B `reconcile` → B 의 기록이 사라진다. B 에 같은 워치 메시지와 건강 운동을 다시 넣어도 0건이다
  - `staleDeviceTakesNewerEditInsteadOfRevertingIt` — A·B 가 같은 기록(메모 `"Old"`)으로 맞춰진 뒤 B 가 `"New"` 로 고치고 `reconcile`, A 로 `mirror`, A `reconcile` → A 의 메모가 `"New"`, A 의 백업 행도 `"New"`
  - `emptiedCloudStoreIsRefilled` — `reconcile` 뒤 백업 행을 전부 지우고 다시 `reconcile` → 행 수가 원래대로이고 삭제 표식 행도 돌아온다. 기록 저장소는 그대로다
  - `skipsWhileARecordIsProtected` — 새 기기에 `mirror` 한 뒤 `reconcile(canApplyRemote: false)` → `false`, 기록 0건, 백업 행 그대로
  - `secondRunSavesNothing` — `reconcile()` 이 `true`, 바로 다시 부르면 `false`. 두 번째 호출 동안 `ModelContext.didSave` 알림이 한 번도 오지 않는다 (두 컨텍스트 모두)

- [ ] **Step 2:** 실행해서 컴파일 실패를 확인한다 — `<Suite>` = `WorkoutBackupReconcilerTests`
- [ ] **Step 3:** `unseenWorkoutBackup`, `pendingWorkoutBackup(missingFrom:)`, `WorkoutBackupReconciler.run` 을 구현한다
- [ ] **Step 4:** 새 테스트와 전체 워치 테스트 통과 확인
- [ ] **Step 5:** Commit — `✨ feat: 하루치핏 기록 저장소와 백업 저장소를 맞추는 함수를 추가한다`

---

### Task 5: 앱에 잇는다

**Files:**
- Create: `iOSApp/Services/WorkoutBackupCoordinator.swift`
- Modify: `iOSApp/iOSApp.swift`

**Interfaces:**
- Consumes: `WorkoutBackupStorage.open(cloud:)`, `WorkoutBackupReconciler.run`
- Produces:
  - `HaruchiFitApp.backupContainer: ModelContainer` (static, `WorkoutBackupStorage.open(cloud: true)`). 열지 못하면 `modelContainer` 와 같은 방식으로 `fatalError`
  - `@MainActor final class WorkoutBackupCoordinator { init(records: ModelContext, cloud: ModelContainer); func reconcile(canApplyRemote: Bool) }` — 호출마다 `ModelContext(cloud)` 를 새로 만든다 (미러링이 가져온 행을 보기 위해). 실패하면 두 컨텍스트를 `rollback()` 하고 `print` 만 한다. 알림은 띄우지 않는다. `ObservableObject` 가 아니다

- [ ] **Step 1:** 코디네이터를 쓴다
- [ ] **Step 2:** `iOSApp.swift` 에 잇는다. 맞추기를 예약하는 곳은 넷이고 모두 기존 `scheduleBackup()`(0.5초 디바운스, 포그라운드에서만)을 거친다
  - `scenePhase` 가 `.active` 가 될 때 (콜드 런치 포함, 온보딩 중에는 제외)
  - `ModelContext.didSave` (기록 저장소의 `mainContext`)
  - `.NSPersistentStoreRemoteChange` (객체 필터 없이, 메인 런루프에서 받는다)
  - `sync.protectedRecordID` 가 `nil` 로 돌아올 때

  `canApplyRemote` 는 `sync.protectedRecordID == nil`. 주기 반복과 `.CKAccountChanged` 는 두지 않는다
- [ ] **Step 3:** iOS 빌드 성공, 전체 워치 테스트 통과
- [ ] **Step 4: 시뮬레이터에서 실기기 저장소 복사본으로 확인한다** (iCloud 로그인이 없는 시뮬레이터 — 로컬 동작만 본다)

```bash
UDID=$IOS; xcrun simctl boot $UDID 2>/dev/null; xcrun simctl install $UDID <빌드된 HaruchiFit.app>
C=$(xcrun simctl get_app_container $UDID com.yj.HaruchiFit data)/Library/Application\ Support
mkdir -p "$C" && cp /private/tmp/claude-501/s/645526528326/scratchpad/device-after/default.store* "$C/" && chmod u+w "$C"/default.store*
xcrun simctl launch $UDID com.yj.HaruchiFit && sleep 15
sqlite3 "$C/default.store" "select count(*) from ZWORKOUTRECORD; select count(*) from ZSEGMENT;"
sqlite3 "$C/backup.store" "select count(*), sum(ZHASDELETIONMARKER) from ZCLOUDWORKOUT; select count(*) from ZCLOUDWORKOUT where cast(ZPAYLOAD as text) like '%alories%' or cast(ZPAYLOAD as text) like '%eart%';"
```
Expected: 앱이 떠 있다 (크래시 보고 없음). `413` · `435`. 백업 행 수는 원장 행 수(`sqlite3 "$C/default.store" "select count(*) from ZWORKOUTBACKUPENTRY"`, 약 18)와 같고 삭제 표식 0, 건강 값이 든 행 `0`. 15초 더 두고 `backup.store` 수정 시각이 바뀌지 않는 것으로 되먹임이 없음을 본다. 끝나면 `xcrun simctl uninstall $UDID com.yj.HaruchiFit` 로 개인 기록을 지운다

- [ ] **Step 5:** Commit — `✨ feat: 하루치핏 백업을 미러링 저장소와 맞추기로 다시 잇는다`

---

### Task 6: 문서와 Linear

**Files:**
- Modify: `Apps/HaruchiFit/README.md` ("데이터는 어디에 저장되는가" 표, "업데이트와 새 설치" 절, 권한 표의 iCloud 줄), `Apps/HaruchiFit/CLAUDE.md` ("데이터 — HealthKit 과 SwiftData 의 역할 분리" 절), `Apps/HaruchiFit/docs/plans/shared/2026/2026-10-19-release-checklist.md` (CloudKit 줄에 `CD_CloudWorkout` 배포 항목)

- [ ] **Step 1:** README 의 "업데이트와 새 설치" 를 지금 동작으로 다시 쓴다. 담을 내용: 저장소 둘의 역할, 올라가는 것과 안 올라가는 것(위 "결정"), 백업 상태 표시가 없다는 것, 재설치 뒤 건강 운동의 메모는 "연결 대기" 로 온다는 것, 계정을 바꾸면 이 기기의 기록이 새 계정에 다시 올라간다는 것, 11/19 미러링과 12/3 영역의 백업은 복원하지 않는다는 것. `HaruchiAppRecordsV1` · HMAC · "iCloud 백업 완료" 문구는 지운다
- [ ] **Step 2:** `CLAUDE.md` 의 데이터 절에서 `WorkoutBackupCoordinator` · tombstone · change tag · pull token 설명을 저장소 둘과 `WorkoutBackupReconciler` 설명으로 바꾼다. "`default.store` 는 추가·삭제만, `CloudWorkout` 은 추가만" 규칙을 한 줄로 넣는다
- [ ] **Step 3:** 출시 체크리스트에 "Development 에서 `CD_CloudWorkout` 생성 확인 → Production 에 스키마 배포" 를 더한다
- [ ] **Step 4:** Linear 이슈에 PR 링크를 달고, YJ-56 에 "상태 줄을 없앴다" 는 코멘트와 함께 닫는다
- [ ] **Step 5:** Commit — `📝 docs: 하루치핏 백업 구조 설명을 미러링 저장소 기준으로 고친다`, PR 을 올린다 (머지하지 않는다)

---

### Task 7: CloudKit 에서 실제로 도는지 확인한다 (사용자와 함께, 수동)

코드 변경 없음. 순서는 메모리의 CloudKit 검증 단계를 따른다: Development → 스키마 배포 → 본인 아이폰 TestFlight.

- [ ] **Step 1 (Development, 시뮬레이터 또는 여분 기기 + 테스트 Apple ID):** 수동 기록을 하나 만들고 CloudKit Console › Development › private DB › `com.apple.coredata.cloudkit.zone` 에 `CD_CloudWorkout` 레코드가 생기는지 본다. 레코드에 칼로리·심박 필드가 없는지 본다
- [ ] **Step 2:** 앱을 지우고 다시 깐다 → 수동 기록과 메모가 돌아온다. 한쪽에서 지운 기록이 재설치 뒤에도 돌아오지 않는다
- [ ] **Step 3 (Review Focus 6):** 11/19 빌드의 `CD_WorkoutRecord` 레코드가 남아 있는 계정으로 로그인해 Step 1 을 반복한다. 콘솔 로그에 가져오기 실패가 반복되면 Development 환경을 초기화하고, Production 의 본인 계정에 같은 레코드가 있는지 확인한다
- [ ] **Step 4 (Review Focus 4):** 설정에서 iCloud 를 로그아웃했다가 다시 로그인한다 → 기록은 그대로이고 `CD_CloudWorkout` 이 다시 채워진다
- [ ] **Step 5:** Console › Deploy Schema Changes 로 Production 에 배포한다. Production › Record Types 에 `CD_CloudWorkout` 이 보이는지 확인한다
- [ ] **Step 6:** 빌드 번호를 올려 TestFlight 로 본인 아이폰에 설치한다. 기록 413건이 그대로인지, Production 에 레코드가 생기는지 본다. 이 아이폰에 Xcode 로 이 빌드를 깐 적이 있다면 먼저 앱 컨테이너의 `backup.store*` 를 지운다 (Development 에 올린 것으로 기록돼 Production 에 다시 올리지 않는다. 지워도 기록 저장소에서 다시 만들어진다)

## 구현 중 바뀐 것

위 본문은 승인 당시 기록이라 고치지 않는다. 구현에서 달라진 사실만 적는다.

- `deleteRecord` 의 키 우선순위를 건강 키 우선(`healthBackupName(uuid) ?? backupLink ?? appBackupName`)으로 바꿨다. 플랜 공식은 `backupLink` 우선이었다.
  옛 링크로 묶인 사본도 함께 지운다 — `c38c64a`
- `acknowledgementOfEarlierEditDoesNotMarkLaterEditAsComplete` 는 "`markWorkoutBackupAttempt` 호출만 빼고 남긴다" 가 불가능해(전송 시도 기록 없이는 기준값이 없다)
  ACK 뒤 편집하는 흐름으로 다시 썼다 — `533a4f7`
- `CloudWorkout` 에 `stamp` 를 더했다 (플랜은 속성 3개). 같은 키의 행이 겹치면 모든 기기가 `stamp` 가 가장 작은 행을 남긴다 — `c6367ea`
- 포그라운드를 떠날 때 즉시 맞추기를 더했다 (플랜은 디바운스 예약 넷) — `056905b`
- `WorkoutBackupReconciler.run` 의 반환값은 실행 동안 두 컨텍스트의 `ModelContext.didSave` 를 관찰해 정한다
- 디코딩에 실패한 백업 행은 건너뛰지 않고 던진다. 건너뛰면 다시 올리기가 그 행을 이 기기 내용으로 덮는다
- `acknowledgeWorkoutBackup` 은 바뀐 값이 있을 때만 저장한다 (바뀐 게 없는 맞추기가 저장 알림을 내지 않게)
- Task 5 Step 4 는 지정 시뮬레이터에 Apple 계정이 로그인돼 있어(자격 증명 만료, 계정 확인 알림이 앱을 가려 장면이 활성화되지 않았다)
  계정 없는 새 시뮬레이터에서 했다. 결과: 기록 413 · 구간 435 그대로, 백업 행 18(`hk-v2-` 17 + `app-v1-` 1), `hk-v1-` 0, 삭제 표식 0,
  건강 값이 든 행 0, 원장 18. 15초 뒤 백업 저장소 수정 시각 변화 없음. `.automatic` 열기 성공(로컬 폴백 없음).
  포그라운드를 떠날 때 편집이 옮겨지는지는 UI 확인이 남았다 → Task 7 에서 본다
- Task 7 Step 6 에 덧붙일 주의: Task 7 의 Development 확인을 시뮬레이터에서 할 때는 그 시뮬레이터에 로그인된 계정이 테스트 계정인지 먼저 확인한다
