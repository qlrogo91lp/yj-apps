import Foundation
@testable import HaruchiFit_Watch_App
import SwiftData
import Testing

@MainActor
struct WorkoutBackupMergeTests {
    @Test func concurrentEditsRetainBothMemosAndIndependentTags() {
        let base = WorkoutBackupPayload(memo: "original", bodyPartsRaw: ["chest"])
        let local = WorkoutBackupPayload(memo: "local", bodyPartsRaw: ["legs"])
        let server = WorkoutBackupPayload(memo: "server", bodyPartsRaw: ["chest", "back"])
        let merged = WorkoutBackupPayload.merge(base: base, local: local, remote: server)
        #expect(merged.memo == "local\n\nserver")
        #expect(merged.bodyPartsRaw == ["back", "legs"])
        let cleared = WorkoutBackupPayload(bodyPartsRaw: merged.bodyPartsRaw)
        #expect(WorkoutBackupPayload.merge(base: merged, local: cleared, remote: merged).memo == nil)
        #expect(WorkoutBackupPayload.merge(base: base, local: .init(), remote: server).memo == "server")
    }

    @Test func healthBackupNameIsStableAndHidesTheUUID() throws {
        let uuid = try #require(UUID(uuidString: "0F2A0179-074D-46F9-AEA7-90B4378F42D6"))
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
        try context.saveWatchRecord(watchMessage(uuid: nil, appRecordID: appID))
        let record = try #require(context.fetch(FetchDescriptor<WorkoutRecord>()).first)
        #expect(context.deleteRecord(record))
        try context.saveWatchRecord(watchMessage(uuid: UUID(), appRecordID: appID))
        #expect(try context.fetch(FetchDescriptor<WorkoutRecord>()).isEmpty)
    }

    /// 링크가 건강 키와 어긋난 기록을 지워도 건강 앱 가져오기가 되살리지 않는다.
    @Test(arguments: ["hk-v1-stale", "app-v1-11111111-1111-1111-1111-111111111111"])
    func deletedHealthWorkoutStaysDeletedWhenItsLinkWasStale(link: String) throws {
        let context = try GrassFixture.makeContext()
        let uuid = UUID()
        let record = WorkoutRecord(healthKitUUID: uuid, startedAt: .distantPast, totalSeconds: 600)
        context.insert(record)
        record.segments = [Segment(kind: .strength, startOffset: 0, durationSeconds: 600)]
        record.backupLink = link
        try context.save()
        #expect(context.deleteRecord(record))
        try context.applyImportedWorkouts([ImportFixture.workout(uuid: uuid)])
        #expect(try context.fetch(FetchDescriptor<WorkoutRecord>()).isEmpty)
        try context.saveWatchRecord(watchMessage(uuid: uuid, appRecordID: UUID()))
        #expect(try context.fetch(FetchDescriptor<WorkoutRecord>()).isEmpty)
    }

    /// 12/3 개발 빌드의 계정 키 링크는 새 키로 바뀌고, 그 원장 행은 버려져 다음 맞추기에서 새로 올라간다.
    @Test func prepareReplacesAccountKeyedHealthLinks() throws {
        let context = try GrassFixture.makeContext()
        let fixture = try AccountKeyedStore.seed(in: context)
        try context.prepareWorkoutBackup()

        let watchName = ModelContext.healthBackupName(fixture.watchUUID)
        let healthName = ModelContext.healthBackupName(fixture.healthUUID)
        let records = try context.fetch(FetchDescriptor<WorkoutRecord>())
        #expect(records.first { $0.healthKitUUID == fixture.watchUUID }?.backupLink == watchName)
        #expect(records.first { $0.healthKitUUID == fixture.healthUUID }?.backupLink == healthName)
        let entries = try context.fetch(FetchDescriptor<WorkoutBackupEntry>())
        #expect(!entries.contains { $0.name.hasPrefix("hk-v1-") })
        #expect(entries.map(\.name) == [fixture.manualName])

        let pending = try context.pendingWorkoutBackup()
        #expect(Set(pending.map(\.name)) == [watchName, healthName])
        #expect(pending.first { $0.name == healthName }?.payload?.memo == "Note")

        var saves = 0
        let observer = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: context, queue: nil) { _ in
            saves += 1
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        try context.prepareWorkoutBackup()
        #expect(!context.hasChanges)
        #expect(saves == 0)
    }

    @Test func identicalManualTimesAreRestoredAsSeparateRecords() throws {
        let source = try GrassFixture.makeContext()
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        for memo in ["First", "Second"] {
            let record = WorkoutRecord(startedAt: start, endedAt: start.addingTimeInterval(600),
                                       totalSeconds: 600, memo: memo, source: .manual)
            record.bodyPartsRaw = ["chest"]
            source.insert(record)
            record.segments = [Segment(kind: .strength, startOffset: 0, durationSeconds: 600)]
        }
        try source.prepareWorkoutBackup()
        let payloads = try source.pendingWorkoutBackup()
        #expect(Set(payloads.map(\.name)).count == 2)

        let fresh = try GrassFixture.makeContext()
        try fresh.applyWorkoutBackupPage(payloads)
        try fresh.save()
        let records = try fresh.fetch(FetchDescriptor<WorkoutRecord>())
        #expect(Set(records.compactMap(\.memo)) == ["First", "Second"])
        #expect(records.allSatisfy {
            $0.source == .manual && $0.startedAt == start && $0.endedAt == start.addingTimeInterval(600)
                && $0.totalSeconds == 600 && $0.bodyPartsRaw == ["chest"] && $0.orderedSegments.first?.kind == .strength
        })
        #expect(WorkoutRecord.recordsForAggregation(records).count == 2)
        #expect(try fresh.pendingWorkoutBackup().isEmpty)
    }

    private enum Arrival: CaseIterable {
        case backup, health, watch
    }

    @Test func watchBackupAndHealthConvergeInEveryOrder() throws {
        for first in Arrival.allCases {
            let others = Arrival.allCases.filter { $0 != first }
            try verifyArrivalOrder([first] + others)
            try verifyArrivalOrder([first] + others.reversed())
        }
    }

    private func verifyArrivalOrder(_ order: [Arrival]) throws {
        let source = try GrassFixture.makeContext()
        let uuid = UUID()
        let watch = watchMessage(uuid: uuid)
        try source.saveWatchRecord(watch)
        let original = try #require(source.fetch(FetchDescriptor<WorkoutRecord>()).first)
        original.memo = "Same workout"
        original.bodyPartsRaw = ["back", "legs"]
        try source.prepareWorkoutBackup()
        let payloads = try source.pendingWorkoutBackup()

        let fresh = try GrassFixture.makeContext()
        try fresh.prepareWorkoutBackup()
        let health = ImportFixture.workout(uuid: uuid, kind: .strength, totalSeconds: 37, activeCalories: 321, averageHeartRate: nil)
        for step in order {
            switch step {
            case .backup:
                try fresh.applyWorkoutBackupPage(payloads)
                try fresh.save()
            case .health:
                try fresh.applyImportedWorkouts([health])
            case .watch:
                try fresh.saveWatchRecord(watch)
            }
        }
        let records = try fresh.fetch(FetchDescriptor<WorkoutRecord>())
        let restored = try #require(records.first)
        #expect(records.count == 1)
        #expect(WorkoutRecord.recordsForAggregation(records).count == 1)
        #expect(restored.memo == "Same workout" && restored.bodyPartsRaw == ["back", "legs"])
        #expect(restored.startedAt == watch.startedAt && restored.totalSeconds == watch.totalSeconds)
        #expect(restored.orderedSegments.map(\.kind) == [.strength, .cardio])
        #expect(restored.orderedSegments.map(\.durationSeconds) == [600, 240])
        #expect(restored.activeCalories != nil && restored.averageHeartRate == 142)
        #expect(try fresh.pendingWorkoutBackup().isEmpty)
    }

    @Test func healthAnnotationIsAccessibleBeforeHealthPermission() throws {
        let context = try GrassFixture.makeContext()
        let uuid = UUID()
        let name = ModelContext.healthBackupName(uuid)
        let restored = WorkoutBackupChange(name: name, payload: .init(memo: "Health note", bodyPartsRaw: ["legs"]))
        try context.applyWorkoutBackupPage([restored])
        try context.save()
        let pending = try #require(context.fetch(FetchDescriptor<WorkoutRecord>()).first)
        #expect(pending.isHealthLinkPending)
        #expect(pending.orderedSegments.isEmpty)
        #expect(WorkoutRecord.recordsForAggregation([pending]).isEmpty)
        #expect(RecordListBuilder.rows(for: [pending]).isEmpty)
        #expect(RecordShareBuilder.latestRecord(in: [pending]) == nil)
        let workout = ImportFixture.workout(uuid: uuid, kind: .cardio, totalSeconds: 600, activeCalories: 80)
        try context.applyImportedWorkouts([workout])
        #expect(!pending.isHealthLinkPending && pending.healthKitUUID == uuid && pending.startedAt == workout.startedAt)
        #expect(pending.memo == "Health note" && pending.bodyPartsRaw == ["legs"])
        #expect(pending.activeCalories == 80 && pending.orderedSegments.map(\.kind) == [.cardio])
        #expect(try context.pendingWorkoutBackup().isEmpty)
    }

    @Test func acknowledgementOfEarlierEditDoesNotMarkLaterEditAsComplete() throws {
        let context = try GrassFixture.makeContext()
        let uuid = UUID()
        try context.saveWatchRecord(watchMessage(uuid: uuid))
        try context.prepareWorkoutBackup()
        let record = try #require(context.fetch(FetchDescriptor<WorkoutRecord>()).first)
        record.memo = "First revision"
        try context.save()
        let sent = try context.pendingWorkoutBackup()
        try context.acknowledgeWorkoutBackup(sent)
        record.memo = nil
        try context.save()

        // The row this device wrote comes back down after the memo was cleared.
        try context.applyWorkoutBackupPage(sent)
        try context.save()
        #expect(record.memo == nil)
        let cleared = try context.pendingWorkoutBackup()
        #expect(cleared.count == 1 && cleared.first?.payload?.memo == nil)
        try context.acknowledgeWorkoutBackup(cleared)
        #expect(try context.pendingWorkoutBackup().isEmpty)
        try context.applyWorkoutBackupPage(cleared)
        try context.save()
        #expect(record.memo == nil)
    }

    @Test(arguments: [false, true])
    func deletionWinsAgainstDelayedEditsAndWatchAndHealthReplay(onDisk: Bool) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        var containers: [ModelContainer] = []
        defer { withExtendedLifetime(containers) {} }
        func makeContext(_ name: String) throws -> ModelContext {
            if onDisk {
                let container = try WorkoutStorageMigration.open(url: directory.appendingPathComponent(name))
                containers.append(container)
                return container.mainContext
            }
            return try GrassFixture.makeContext()
        }
        let context = try makeContext("source.store")
        let uuid = UUID()
        let watch = watchMessage(uuid: uuid)
        try context.saveWatchRecord(watch)
        try context.prepareWorkoutBackup()
        let original = try context.pendingWorkoutBackup()
        let record = try #require(context.fetch(FetchDescriptor<WorkoutRecord>()).first)
        #expect(context.deleteRecord(record))
        let marker = try #require(context.fetch(FetchDescriptor<WorkoutBackupEntry>()).first)
        #expect(marker.name == original.first?.name)
        #expect(marker.hasDeletionMarker)
        #expect(!marker.serverDeleted)
        #expect(try context.fetch(FetchDescriptor<WorkoutRecord>()).isEmpty)
        let beforeReplay = try context.pendingWorkoutBackup()
        #expect(beforeReplay.count == 1)
        try context.applyWorkoutBackupPage(original)
        try context.save()
        let deletion = try context.pendingWorkoutBackup()
        #expect(marker.hasDeletionMarker)
        #expect(deletion.count == 1)
        #expect(deletion.first?.payload == nil)
        try context.acknowledgeWorkoutBackup(deletion)
        #expect(try context.pendingWorkoutBackup().isEmpty)

        let fresh = try makeContext("restored.store")
        try fresh.prepareWorkoutBackup()
        try fresh.applyWorkoutBackupPage(deletion)
        try fresh.save()
        try fresh.saveWatchRecord(watch)
        try fresh.applyImportedWorkouts([ImportFixture.workout(uuid: uuid)])
        #expect(try fresh.fetch(FetchDescriptor<WorkoutRecord>()).isEmpty)
        #expect(try fresh.pendingWorkoutBackup().isEmpty)
    }

    @Test func allLegacyOriginalsSurviveConsolidationAndLaterAnnotationRemoval() throws {
        let context = try GrassFixture.makeContext()
        let uuid = UUID()
        for kind in [SegmentKind.strength, .cardio] {
            let record = WorkoutRecord(healthKitUUID: uuid, startedAt: .distantPast, totalSeconds: 180, memo: kind.rawValue)
            context.insert(record)
            record.segments = [Segment(kind: kind, startOffset: 0, durationSeconds: 180)]
        }
        try context.prepareWorkoutBackup()
        try context.consolidateWorkoutBackupDuplicates()
        let batch = try context.pendingWorkoutBackup()
        let payload = try #require(batch.first?.payload)
        let kinds = [payload.workout?.segments.first?.kindRaw, payload.alternateWorkouts?.first?.segments.first?.kindRaw]
        #expect(Set(kinds.compactMap(\.self)) == ["strength", "cardio"])
        #expect(payload.memo == "cardio\n\nstrength")
        try context.acknowledgeWorkoutBackup(batch)
        let records = try context.fetch(FetchDescriptor<WorkoutRecord>())
        #expect(records.count == 1)
        let keeper = try #require(records.first)
        keeper.memo = nil
        try context.save()
        let cleared = try context.pendingWorkoutBackup()
        #expect(cleared.count == 1 && cleared.first?.payload?.memo == nil)
        #expect(cleared.first?.payload?.alternateWorkouts == payload.alternateWorkouts)
    }

    private func watchMessage(uuid: UUID?, appRecordID: UUID? = nil) -> WorkoutRecordMessage {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        return WorkoutRecordMessage(healthKitUUID: uuid, startedAt: start, endedAt: start.addingTimeInterval(840),
                                    totalSeconds: 840, activeCalories: 140, totalCalories: 192, averageHeartRate: 142,
                                    segments: [.init(kind: .strength, startOffset: 0, durationSeconds: 600),
                                               .init(kind: .cardio, startOffset: 600, durationSeconds: 240)],
                                    appRecordID: appRecordID)
    }
}
