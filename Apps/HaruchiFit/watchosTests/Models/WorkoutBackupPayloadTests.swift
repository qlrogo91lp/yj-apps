import Foundation
@testable import HaruchiFit_Watch_App
import SwiftData
import Testing

@MainActor
struct WorkoutBackupPayloadTests {
    @Test func healthAnnotationsEncodeOnlyAppValues() throws {
        let uuid = UUID()
        let record = WorkoutRecord(healthKitUUID: uuid, activeCalories: 123, totalCalories: 456,
                                   averageHeartRate: 179, memo: "annotation", source: .healthKitImport)
        record.bodyPartsRaw = ["chest"]
        record.segments = [Segment(kind: .cardio, startOffset: 0, durationSeconds: 42)]
        let payload = try #require(WorkoutBackupPayload(record: record))
        let data = try JSONEncoder().encode(payload)
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(json.keys) == ["memo", "bodyPartsRaw"])
        #expect(!String(decoding: data, as: UTF8.self).contains(uuid.uuidString))
        record.memo = nil
        record.bodyPartsRaw = []
        #expect(WorkoutBackupPayload(record: record) == nil)
    }

    @Test func appWorkoutRoundTripKeepsEqualOffsetOrderAndExcludesMetrics() throws {
        let record = WorkoutRecord(healthKitUUID: UUID(), activeCalories: 987, totalCalories: 999,
                                   averageHeartRate: 178, source: .watch)
        record.segments = [
            Segment(kind: .cardio, startOffset: 0, durationSeconds: 0, position: 1),
            Segment(kind: .strength, startOffset: 0, durationSeconds: 60, position: 0),
        ]
        let payload = try #require(WorkoutBackupPayload(record: record))
        let data = try JSONEncoder().encode(payload)
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let workout = try #require(json["workout"] as? [String: Any])
        #expect(Set(workout.keys) == ["source", "startedAt", "totalSeconds", "segments"])
        #expect(try JSONDecoder().decode(WorkoutBackupPayload.self, from: data) == payload)
        #expect(payload.workout?.segments.map(\.kindRaw) == ["strength", "cardio"])
    }
}
