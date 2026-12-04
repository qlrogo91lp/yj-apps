import Foundation
import SwiftData

/// 경기 구간·누적 측정값은 기기의 Health 저장소에만 둔다.
@Model
final class MatchHealthRecord {
    @Attribute(.unique) var matchKey: UUID
    var caloriesBurned: Double?
    var totalCaloriesBurned: Double?
    var workoutElapsedSeconds: Int?
    var workoutCaloriesBurned: Double?
    var workoutTotalCaloriesBurned: Double?
    var averageHeartRate: Double?

    // CloudKit may deliver another score after the initial time-based match.
    // Keep HealthKit-derived values attributable to the workout that supplied them.
    var restoredFrom: UUID?
    var restoredActive: Double?
    var restoredTotal: Double?
    var restoredHeart: Double?

    init(matchKey: UUID) {
        self.matchKey = matchKey
    }

    func merge(_ match: Match, previous: MatchHealthRecord?) {
        caloriesBurned = match.caloriesBurned ?? previous?.caloriesBurned
        totalCaloriesBurned = match.totalCaloriesBurned ?? previous?.totalCaloriesBurned
        workoutElapsedSeconds = match.workoutElapsedSeconds ?? previous?.workoutElapsedSeconds
        workoutCaloriesBurned = match.workoutCaloriesBurned ?? previous?.workoutCaloriesBurned
        workoutTotalCaloriesBurned = match.workoutTotalCaloriesBurned ?? previous?.workoutTotalCaloriesBurned
        averageHeartRate = match.averageHeartRate ?? previous?.averageHeartRate
        restoredFrom = previous?.restoredFrom
        restoredActive = previous?.restoredActive
        restoredTotal = previous?.restoredTotal
        restoredHeart = previous?.restoredHeart
    }

    func apply(to match: Match) {
        match.caloriesBurned = caloriesBurned ?? restoredActive
        match.totalCaloriesBurned = totalCaloriesBurned ?? restoredTotal
        match.workoutElapsedSeconds = workoutElapsedSeconds
        match.workoutCaloriesBurned = workoutCaloriesBurned
        match.workoutTotalCaloriesBurned = workoutTotalCaloriesBurned
        match.averageHeartRate = averageHeartRate ?? restoredHeart
    }

    static func hasMetrics(_ match: Match) -> Bool {
        match.caloriesBurned != nil || match.totalCaloriesBurned != nil || match.workoutElapsedSeconds != nil
            || match.workoutCaloriesBurned != nil || match.workoutTotalCaloriesBurned != nil || match.averageHeartRate != nil
    }
}
