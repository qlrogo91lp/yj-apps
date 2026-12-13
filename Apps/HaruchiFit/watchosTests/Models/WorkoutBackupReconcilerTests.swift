import Foundation
@testable import HaruchiFit_Watch_App
import SwiftData
import Testing

@MainActor
struct WorkoutBackupReconcilerTests {
    /// One device: its local record store and its mirrored backup store.
    @MainActor
    private struct Device {
        let records: ModelContext
        let cloud: ModelContext

        init() throws {
            records = try GrassFixture.makeContext()
            cloud = try ModelContext(WorkoutBackupStorage.open(cloud: false, inMemory: true))
        }

        @discardableResult func reconcile(canApplyRemote: Bool = true) throws -> Bool {
            try WorkoutBackupReconciler.run(records: records, cloud: cloud, canApplyRemote: canApplyRemote)
        }

        func rows() throws -> [CloudWorkout] {
            try cloud.fetch(FetchDescriptor<CloudWorkout>(sortBy: [SortDescriptor(\.key)]))
        }

        func workouts() throws -> [WorkoutRecord] {
            try records.fetch(FetchDescriptor<WorkoutRecord>())
        }
    }

    /// Stands in for system mirroring: replaces the rows of `to` with those of `from`.
    private func mirror(from: Device, to: Device) throws {
        for row in try to.rows() {
            to.cloud.delete(row)
        }
        for row in try from.rows() {
            let copy = CloudWorkout(key: row.key)
            copy.payload = row.payload
            copy.hasDeletionMarker = row.hasDeletionMarker
            copy.stamp = row.stamp
            to.cloud.insert(copy)
        }
        try to.cloud.save()
    }

    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    private func watchMessage(uuid: UUID?) -> WorkoutRecordMessage {
        WorkoutRecordMessage(healthKitUUID: uuid, startedAt: start, endedAt: start.addingTimeInterval(840),
                             totalSeconds: 840, activeCalories: 140, totalCalories: 192, averageHeartRate: 142,
                             segments: [.init(kind: .strength, startOffset: 0, durationSeconds: 600),
                                        .init(kind: .cardio, startOffset: 600, durationSeconds: 240)],
                             appRecordID: UUID())
    }

    private struct Seeded {
        let watchUUID: UUID
        let plainHealthUUID: UUID
        let notedHealthUUID: UUID
    }

    /// A Watch workout, a manual record, a Health workout without a note and one with the memo "Good".
    @discardableResult
    private func seed(_ device: Device) throws -> Seeded {
        let seeded = Seeded(watchUUID: UUID(), plainHealthUUID: UUID(), notedHealthUUID: UUID())
        try device.records.saveWatchRecord(watchMessage(uuid: seeded.watchUUID))
        let manual = WorkoutRecord(startedAt: start.addingTimeInterval(86400), endedAt: start.addingTimeInterval(87000),
                                   totalSeconds: 600, memo: "Manual", source: .manual)
        device.records.insert(manual)
        manual.segments = [Segment(kind: .strength, startOffset: 0, durationSeconds: 600, position: 0)]
        manual.bodyPartsRaw = ["legs"]
        try device.records.save()
        try device.records.applyImportedWorkouts([ImportFixture.workout(uuid: seeded.plainHealthUUID),
                                                  ImportFixture.workout(uuid: seeded.notedHealthUUID)])
        let noted = try #require(device.workouts().first { $0.healthKitUUID == seeded.notedHealthUUID })
        noted.memo = "Good"
        try device.records.save()
        return seeded
    }

    private func decoded(_ row: CloudWorkout) throws -> WorkoutBackupPayload? {
        try row.payload.map { try JSONDecoder().decode(WorkoutBackupPayload.self, from: $0) }
    }

    @Test func firstRunUploadsAppDataOnly() throws {
        let device = try Device()
        let seeded = try seed(device)
        #expect(try device.reconcile())
        let rows = try device.rows()
        #expect(rows.count == 3)
        let texts = rows.compactMap { $0.payload.flatMap { String(data: $0, encoding: .utf8) } }
        #expect(texts.count == 3)
        for text in texts {
            #expect(!text.contains("alories") && !text.contains("eart"))
            for uuid in [seeded.watchUUID, seeded.plainHealthUUID, seeded.notedHealthUUID] {
                #expect(!text.localizedCaseInsensitiveContains(uuid.uuidString))
            }
        }
        let health = try #require(rows.first { $0.key == ModelContext.healthBackupName(seeded.notedHealthUUID) })
        let payload = try #require(try decoded(health))
        #expect(payload.workout == nil && payload.memo == "Good")
    }

    @Test func freshDeviceRestoresRecordsAndWaitingAnnotation() throws {
        let source = try Device()
        let seeded = try seed(source)
        try source.reconcile()
        let fresh = try Device()
        try mirror(from: source, to: fresh)
        #expect(try fresh.reconcile())

        let restored = try fresh.workouts()
        #expect(restored.count == 3)
        let originalWatch = try #require(source.workouts().first { $0.healthKitUUID == seeded.watchUUID })
        let watch = try #require(restored.first { $0.source == .watch })
        #expect(watch.startedAt == originalWatch.startedAt && watch.totalSeconds == originalWatch.totalSeconds)
        #expect(watch.orderedSegments.map(\.kind) == [.strength, .cardio])
        #expect(watch.orderedSegments.map(\.durationSeconds) == [600, 240])
        let manual = try #require(restored.first { $0.source == .manual })
        #expect(manual.memo == "Manual" && manual.bodyPartsRaw == ["legs"] && manual.totalSeconds == 600)
        #expect(manual.orderedSegments.map(\.kind) == [.strength])
        let waiting = try #require(restored.first { $0.memo == "Good" })
        #expect(waiting.isHealthLinkPending)

        try fresh.records.applyImportedWorkouts([ImportFixture.workout(uuid: seeded.notedHealthUUID, activeCalories: 77)])
        #expect(try fresh.workouts().count == 3)
        #expect(!waiting.isHealthLinkPending && waiting.healthKitUUID == seeded.notedHealthUUID)
        #expect(waiting.activeCalories == 77 && waiting.memo == "Good")
    }

    @Test func deletionReachesAnotherDeviceAndSurvivesReplay() throws {
        let deviceA = try Device()
        let uuid = UUID()
        let message = watchMessage(uuid: uuid)
        try deviceA.records.saveWatchRecord(message)
        try deviceA.reconcile()
        let deviceB = try Device()
        try mirror(from: deviceA, to: deviceB)
        try deviceB.reconcile()
        #expect(try deviceB.workouts().count == 1)

        let record = try #require(deviceA.workouts().first)
        #expect(deviceA.records.deleteRecord(record))
        try deviceA.reconcile()
        #expect(try deviceA.rows().map(\.hasDeletionMarker) == [true])
        try mirror(from: deviceA, to: deviceB)
        try deviceB.reconcile()
        #expect(try deviceB.workouts().isEmpty)

        try deviceB.records.saveWatchRecord(message)
        try deviceB.records.applyImportedWorkouts([ImportFixture.workout(uuid: uuid)])
        #expect(try deviceB.workouts().isEmpty)
    }

    @Test func staleDeviceTakesNewerEditInsteadOfRevertingIt() throws {
        let deviceA = try Device()
        deviceA.records.insert(WorkoutRecord(startedAt: start, totalSeconds: 600, memo: "Old", source: .manual))
        try deviceA.records.save()
        try deviceA.reconcile()
        let deviceB = try Device()
        try mirror(from: deviceA, to: deviceB)
        try deviceB.reconcile()

        let edited = try #require(deviceB.workouts().first)
        edited.memo = "New"
        try deviceB.records.save()
        try deviceB.reconcile()
        try mirror(from: deviceB, to: deviceA)
        try deviceA.reconcile()

        #expect(try deviceA.workouts().map(\.memo) == ["New"])
        let row = try #require(deviceA.rows().first)
        #expect(try decoded(row)?.memo == "New")
    }

    @Test func emptiedCloudStoreIsRefilled() throws {
        let device = try Device()
        try seed(device)
        let deleted = try #require(device.workouts().first { $0.source == .manual })
        #expect(device.records.deleteRecord(deleted))
        try device.reconcile()
        let before = try device.rows()
        let snapshot = before.map { [$0.key, $0.hasDeletionMarker.description, $0.payload?.base64EncodedString() ?? ""] }
        #expect(before.contains { $0.hasDeletionMarker })
        let recordCount = try device.workouts().count

        for row in before {
            device.cloud.delete(row)
        }
        try device.cloud.save()
        #expect(try device.reconcile())

        let after = try device.rows()
        #expect(after.map { [$0.key, $0.hasDeletionMarker.description, $0.payload?.base64EncodedString() ?? ""] } == snapshot)
        #expect(try device.workouts().count == recordCount)
    }

    @Test func skipsWhileARecordIsProtected() throws {
        let source = try Device()
        try seed(source)
        try source.reconcile()
        let fresh = try Device()
        try mirror(from: source, to: fresh)
        let rowCount = try fresh.rows().count

        #expect(try !fresh.reconcile(canApplyRemote: false))
        #expect(try fresh.workouts().isEmpty)
        #expect(try fresh.rows().count == rowCount)
    }

    @Test func secondRunSavesNothing() throws {
        let device = try Device()
        try seed(device)
        #expect(try device.reconcile())

        var saves = 0
        let center = NotificationCenter.default
        let observers = [device.records, device.cloud].map { context in
            center.addObserver(forName: ModelContext.didSave, object: context, queue: nil) { _ in saves += 1 }
        }
        defer { observers.forEach(center.removeObserver) }
        #expect(try !device.reconcile())
        #expect(saves == 0)
        #expect(!device.records.hasChanges && !device.cloud.hasChanges)
    }

    /// The owner's phone: a 12/3 development store with account-keyed links and an acknowledged manual record.
    @Test func devStoreWithAccountKeyedLinksUploadsEverythingOnce() throws {
        let device = try Device()
        let fixture = try AccountKeyedStore.seed(in: device.records)
        #expect(try device.reconcile())

        let keys = try device.rows().map(\.key)
        #expect(Set(keys) == [ModelContext.healthBackupName(fixture.watchUUID),
                              ModelContext.healthBackupName(fixture.healthUUID),
                              fixture.manualName])
        #expect(keys.count == 3)
        #expect(!keys.contains { $0.hasPrefix("hk-v1-") })
        #expect(try !device.reconcile())
    }
}
