import Foundation
@testable import HaruchiFit_Watch_App
import SwiftData
import Testing

@MainActor
struct WatchRecordSaveTests {
    private let start = Date(timeIntervalSince1970: 1_760_000_000)

    private func message(uuid: UUID?,
                         offset: TimeInterval = 0,
                         segments: [WorkoutRecordMessage.SegmentPayload]? = nil,
                         activeCalories: Double = 200,
                         totalCalories: Double = 260) -> WorkoutRecordMessage
    {
        let payload = segments ?? [.init(kind: .strength, startOffset: 0, durationSeconds: 1800),
                                   .init(kind: .cardio, startOffset: 1800, durationSeconds: 1800)]
        return WorkoutRecordMessage(healthKitUUID: uuid,
                                    startedAt: start.addingTimeInterval(offset),
                                    endedAt: start.addingTimeInterval(offset + 3600),
                                    totalSeconds: 3600,
                                    activeCalories: activeCalories,
                                    totalCalories: totalCalories,
                                    averageHeartRate: 120,
                                    segments: payload)
    }

    private func records(_ context: ModelContext) throws -> [WorkoutRecord] {
        try context.fetch(FetchDescriptor<WorkoutRecord>(sortBy: [SortDescriptor(\.startedAt)]))
    }

    @Test("새 UUID 면 기록 한 건과 구간이 그대로 들어간다")
    func newRecordIsInserted() throws {
        let context = try GrassFixture.makeContext()

        try context.saveWatchRecord(message(uuid: UUID()))

        let saved = try records(context)
        #expect(saved.count == 1)
        #expect(saved[0].source == .watch)
        #expect(saved[0].orderedSegments.map(\.kind) == [.strength, .cardio])
        #expect(saved[0].orderedSegments.map(\.durationSeconds) == [1800, 1800])
    }

    @Test("같은 UUID 를 다시 보내면 부위·메모·영속 ID 를 유지한다")
    func resendKeepsAnnotations() throws {
        let context = try GrassFixture.makeContext()
        let uuid = UUID()
        try context.saveWatchRecord(message(uuid: uuid))
        let original = try #require(records(context).first)
        let id = original.persistentModelID
        original.toggle(.chest)
        original.setMemo("가슴 데이")

        try context.saveWatchRecord(message(uuid: uuid, activeCalories: 300))

        let saved = try records(context)
        #expect(saved.count == 1)
        #expect(saved[0].persistentModelID == id)
        #expect(saved[0].bodyParts == [.chest])
        #expect(saved[0].memo == "가슴 데이")
        #expect(saved[0].activeCalories == 300)
    }

    @Test("건강 앱 import 가 먼저 만든 근력 기록을 워치 기록으로 바로잡는다")
    func importedRecordIsCorrectedByWatchRecord() throws {
        let context = try GrassFixture.makeContext()
        let uuid = UUID()
        let imported = WorkoutRecord.make(from: ImportedWorkout(uuid: uuid, kind: .strength,
                                                                startedAt: start,
                                                                endedAt: start.addingTimeInterval(3600),
                                                                totalSeconds: 3600,
                                                                activeCalories: 200,
                                                                averageHeartRate: 120))
        context.insert(imported)
        try context.save()

        try context.saveWatchRecord(message(uuid: uuid, totalCalories: 260))

        let saved = try records(context)
        #expect(saved.count == 1)
        #expect(saved[0].source == .watch)
        #expect(saved[0].totalCalories == 260)
        #expect(saved[0].orderedSegments.map(\.kind) == [.strength, .cardio])
        #expect(try context.fetch(FetchDescriptor<Segment>()).count == 2)
    }

    @Test func resendWithoutSegmentsKeepsOriginalSegments() throws {
        let context = try GrassFixture.makeContext()
        let uuid = UUID()
        try context.saveWatchRecord(message(uuid: uuid))

        try context.saveWatchRecord(message(uuid: uuid, segments: [], activeCalories: 300))

        let record = try #require(records(context).first)
        #expect(record.activeCalories == 300)
        #expect(record.orderedSegments.map(\.kind) == [.strength, .cardio])
        #expect(try context.fetch(FetchDescriptor<Segment>()).count == 2)
    }

    @Test func resendUpdatesMatchingWatchSegmentsAmongDuplicates() throws {
        let context = try GrassFixture.makeContext()
        let uuid = UUID()
        try context.saveWatchRecord(message(uuid: uuid))
        let original = try #require(records(context).first)
        original.memo = "혼합 운동"
        let other = GrassFixture.record(in: context, startedAt: start, totalSeconds: 3600,
                                        segments: [(.strength, 0, 3600)])
        other.healthKitUUID = uuid
        other.memo = "근력 운동"
        try context.save()

        let descriptor = FetchDescriptor<WorkoutRecord>(predicate: #Predicate { $0.healthKitUUID == uuid })
        let first = try #require(context.fetch(descriptor).first)
        let target = first === original ? other : original
        let payload = target.orderedSegments.map {
            WorkoutRecordMessage.SegmentPayload(kind: $0.kind, startOffset: $0.startOffset,
                                                durationSeconds: $0.durationSeconds)
        }
        try context.saveWatchRecord(message(uuid: uuid, segments: payload, activeCalories: 300))

        #expect(try records(context).count == 2)
        #expect(target.activeCalories == 300)
        #expect(first.activeCalories != 300)
        #expect(original.orderedSegments.map(\.kind) == [.strength, .cardio])
        #expect(other.orderedSegments.map(\.kind) == [.strength])
        #expect(original.memo == "혼합 운동")
        #expect(other.memo == "근력 운동")
    }

    @Test("서로 다른 UUID 를 연달아 저장하면 둘 다 남는다")
    func consecutiveMessagesAreAllSaved() throws {
        let context = try GrassFixture.makeContext()

        try context.saveWatchRecord(message(uuid: UUID()))
        try context.saveWatchRecord(message(uuid: UUID(), offset: 7200))

        #expect(try records(context).count == 2)
    }

    @Test("UUID 가 없으면 중복 검사 없이 추가한다")
    func recordWithoutUUIDIsInserted() throws {
        let context = try GrassFixture.makeContext()

        try context.saveWatchRecord(message(uuid: nil))
        try context.saveWatchRecord(message(uuid: nil))

        #expect(try records(context).count == 2)
    }

    @Test func nilHealthIDWithAnAppIDReplaysOnlyOnceAfterRestore() throws {
        let source = try GrassFixture.makeContext()
        let base = message(uuid: nil)
        var wire = base.toDictionary()
        #expect(WorkoutRecordMessage(from: wire)?.appRecordID == nil)
        let id = UUID()
        wire["appRecordID"] = id.uuidString
        let queued = try #require(WorkoutRecordMessage(from: wire))
        #expect(queued.appRecordID == id)
        #expect(queued.toDictionary()["appRecordID"] as? String == id.uuidString)
        try source.saveWatchRecord(queued)
        try source.saveWatchRecord(queued)
        #expect(try records(source).count == 1)

        let fresh = try GrassFixture.makeContext()
        try fresh.applyWorkoutBackupPage(source.pendingWorkoutBackup())
        try fresh.save()
        try fresh.saveWatchRecord(queued)
        #expect(try records(fresh).count == 1)
    }

    @Test func replayOfAConflictingWatchTimelineRetainsTheSelectedOriginal() throws {
        let context = try GrassFixture.makeContext()
        let state = try context.bindWorkoutBackup(to: "fixture")
        state.linkKey = Data(repeating: 13, count: 32)
        try context.save()
        let uuid = UUID()
        let mixed = message(uuid: uuid)
        let single = message(uuid: uuid, segments: [.init(kind: .strength, startOffset: 0, durationSeconds: 3600)])
        try context.saveWatchRecord(mixed)
        try context.saveWatchRecord(single)
        let batch = try context.pendingWorkoutBackup()
        try context.acknowledgeWorkoutBackup(batch)
        try context.saveWatchRecord(single)
        let restored = try #require(records(context).first)
        #expect(restored.orderedSegments.map(\.kind) == [.strength, .cardio])
        #expect(batch.first?.payload?.alternateWorkouts?.first?.segments.first?.durationSeconds == 3600)
        #expect(try context.pendingWorkoutBackup().isEmpty)
    }
}
