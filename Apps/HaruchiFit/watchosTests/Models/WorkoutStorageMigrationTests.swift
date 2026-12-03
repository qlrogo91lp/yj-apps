import Foundation
@testable import HaruchiFit_Watch_App
import SwiftData
import Testing

/// The schema shipped before app-only backup, including its original entity and property names.
private enum PreviousWorkoutStore {
    @Model
    final class WorkoutRecord {
        var healthKitUUID: UUID?
        var startedAt: Date = Date()
        var endedAt: Date?
        var totalSeconds: Int = 0
        var activeCalories: Double?
        var totalCalories: Double?
        var averageHeartRate: Double?
        @Relationship(deleteRule: .cascade, inverse: \Segment.record) var segments: [Segment]?
        var memo: String?
        var bodyPartsRaw: [String] = []
        var sourceRaw: String = "watch"

        init() {}
    }

    @Model
    final class Segment {
        var kindRaw: String = "strength"
        var startOffset: Int = 0
        var durationSeconds: Int = 0
        var record: WorkoutRecord?

        init(kindRaw: String, startOffset: Int, durationSeconds: Int) {
            self.kindRaw = kindRaw
            self.startOffset = startOffset
            self.durationSeconds = durationSeconds
        }
    }
}

@MainActor
struct WorkoutStorageMigrationTests {
    @Test func reopensPreviousSQLiteAndResumesAnUnacknowledgedBatch() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let oldSchema = Schema([PreviousWorkoutStore.WorkoutRecord.self, PreviousWorkoutStore.Segment.self])
        let oldDefault = ModelConfiguration(schema: oldSchema, cloudKitDatabase: .automatic)
        let newDefault = ModelConfiguration(schema: WorkoutStorageMigration.schema, cloudKitDatabase: .none)
        #expect(oldDefault.url == newDefault.url)
        let url = directory.appendingPathComponent(oldDefault.url.lastPathComponent)
        let healthID = UUID()
        let originalID = try seed(oldSchema: oldSchema, url: url, healthID: healthID)
        let staged = try stageInitialBatch(url: url, healthID: healthID, originalID: originalID)

        let restoredContainer = try WorkoutStorageMigration.open(url: url)
        defer { withExtendedLifetime(restoredContainer) {} }
        let reopened = restoredContainer.mainContext
        let state = try #require(try reopened.workoutBackupState())
        try reopened.prepareWorkoutBackup(using: state)
        let pending = try reopened.pendingWorkoutBackup()
        #expect(pending.map(\.name) == staged.map(\.name))
        #expect(pending.map(\.payload) == staged.map(\.payload))
        try reopened.acknowledgeWorkoutBackup(pending)
        #expect(try reopened.pendingWorkoutBackup().isEmpty)
    }

    private func seed(oldSchema: Schema, url: URL, healthID: UUID) throws -> PersistentIdentifier {
        let configuration = ModelConfiguration(schema: oldSchema, url: url, cloudKitDatabase: .none)
        let container = try ModelContainer(for: oldSchema, configurations: configuration)
        let context = container.mainContext
        let watch = PreviousWorkoutStore.WorkoutRecord()
        watch.healthKitUUID = healthID
        watch.memo = "Mixed workout"
        watch.bodyPartsRaw = ["chest", "legs"]
        watch.activeCalories = 140
        watch.totalCalories = 178
        watch.averageHeartRate = 132
        watch.totalSeconds = 600
        context.insert(watch)
        watch.segments = [
            .init(kindRaw: "strength", startOffset: 0, durationSeconds: 360),
            .init(kindRaw: "cardio", startOffset: 360, durationSeconds: 240),
        ]

        let manual = PreviousWorkoutStore.WorkoutRecord()
        manual.sourceRaw = "manual"
        manual.memo = "Manual workout"
        manual.totalSeconds = 300
        context.insert(manual)
        manual.segments = [.init(kindRaw: "strength", startOffset: 0, durationSeconds: 300)]
        try context.save()
        return watch.persistentModelID
    }

    private func stageInitialBatch(url: URL, healthID: UUID, originalID: PersistentIdentifier) throws -> [WorkoutBackupChange] {
        let container = try WorkoutStorageMigration.open(url: url)
        let context = container.mainContext
        let records = try context.fetch(FetchDescriptor<WorkoutRecord>())
        #expect(records.count == 2)
        let watch = try #require(records.first { $0.healthKitUUID == healthID })
        // SwiftData's in-memory PersistentIdentifier can compare unequal across coordinators.
        // The migrated row must still belong to the same on-disk store.
        #expect(watch.persistentModelID.storeIdentifier == originalID.storeIdentifier)
        #expect(watch.memo == "Mixed workout" && watch.bodyPartsRaw == ["chest", "legs"])
        #expect(watch.activeCalories == 140 && watch.totalCalories == 178 && watch.averageHeartRate == 132)
        #expect(watch.orderedSegments.map(\.kind) == [.strength, .cardio])
        #expect(watch.orderedSegments.map(\.durationSeconds) == [360, 240])
        #expect(records.first { $0.source == .manual }?.memo == "Manual workout")
        let state = WorkoutBackupState(account: "fixture")
        state.linkKey = Data(repeating: 123, count: 32)
        context.insert(state)
        try context.prepareWorkoutBackup(using: state)
        let pending = try context.pendingWorkoutBackup()
        #expect(pending.count == 2)
        try context.markWorkoutBackupAttempt(pending)
        return pending
    }
}
