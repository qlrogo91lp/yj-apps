import Foundation
@testable import TennisCounter
import Testing
import WorkoutCore

struct WorkoutEndMessageTests {
    @Test func roundTripWithFinalValues() throws {
        let sessionId = UUID()
        let started = Date(timeIntervalSince1970: 1_700_000_000)
        let ended = started.addingTimeInterval(9351)
        let original = WorkoutEndMessage(
            sessionId: sessionId,
            startedAt: started,
            endedAt: ended,
            elapsedSeconds: 9351,
            activeCalories: 1343,
            totalCalories: 1584,
            averageHeartRate: 136,
            healthKitUUID: nil
        )

        let decoded = try #require(WorkoutEndMessage(from: original.toDictionary()))
        #expect(decoded.sessionId == sessionId)
        #expect(decoded.elapsedSeconds == 9351)
        #expect(decoded.activeCalories == 1343)
        #expect(decoded.totalCalories == 1584)
        #expect(decoded.averageHeartRate == 136)
        #expect(decoded.endedAt?.timeIntervalSince1970 == ended.timeIntervalSince1970)
    }

    /// 구버전 워치가 보내는 sessionId 만 있는 메시지도 계속 읽혀야 한다.
    @Test func decodesLegacyMessageWithoutFinalValues() throws {
        let sessionId = UUID()
        let legacy: [String: Any] = ["sessionId": sessionId.uuidString]

        let decoded = try #require(WorkoutEndMessage(from: legacy))
        #expect(decoded.sessionId == sessionId)
        #expect(decoded.elapsedSeconds == nil)
        #expect(decoded.averageHeartRate == nil)
    }

    // MARK: - 점수만 센 운동

    @Test func unmeasuredWorkoutKeepsTimeAndDropsMeasurements() {
        let result = WorkoutResult(durationSeconds: 900, caloriesBurned: 0, averageHeartRate: 80, endedAt: Date())
        let message = MatchConnectivity.workoutEndMessage(sessionId: UUID(), result: result, startedAt: nil,
                                                          totalElapsedSeconds: 850, isMeasured: false)
        #expect(message.elapsedSeconds == 850)
        #expect(message.activeCalories == nil)
        #expect(message.totalCalories == nil)
        #expect(message.averageHeartRate == nil)
    }

    @Test func measuredZeroCaloriesStayZero() {
        let result = WorkoutResult(durationSeconds: 5, caloriesBurned: 0, averageHeartRate: nil)
        let message = MatchConnectivity.workoutEndMessage(sessionId: UUID(), result: result, startedAt: nil)
        #expect(message.activeCalories == 0)
    }

    @Test func otherWorkoutUUIDsRoundTrip() throws {
        let other = UUID()
        let message = WorkoutEndMessage(sessionId: UUID(), elapsedSeconds: 10, otherHealthKitUUIDs: [other])
        #expect(try #require(WorkoutEndMessage(from: message.toDictionary())).otherHealthKitUUIDs == [other])
        #expect(WorkoutEndMessage(sessionId: UUID()).toDictionary()["otherHealthKitUUIDs"] == nil)
    }
}
