import Foundation
import SwiftData

/// Frozen representation of the original, unversioned default.store.
enum RalliLegacySchema: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static let models: [any PersistentModel.Type] = [Match.self, SetRecord.self, WorkoutSessionRecord.self]

    @Model
    class Match {
        var id: UUID = UUID()
        var startedAt: Date = Date()
        var endedAt: Date?
        var caloriesBurned: Double?
        var totalCaloriesBurned: Double?
        var durationSeconds: Int?
        var workoutElapsedSeconds: Int?
        var workoutCaloriesBurned: Double?
        var workoutTotalCaloriesBurned: Double?
        var opponentName: String?
        var myTotalSets: Int = 0
        var yourTotalSets: Int = 0
        var isCompleted: Bool = false
        @Relationship(deleteRule: .cascade, inverse: \SetRecord.match) var sets: [SetRecord]?

        var matchId: UUID?

        var workoutSessionId: UUID?
        var mode: String = "one_set"
        var noAdRule: Bool = true
        var resultRaw: String = "win"
        var averageHeartRate: Double?

        init() {}
    }

    @Model
    class SetRecord {
        var myGames: Int = 0
        var yourGames: Int = 0
        var setNumber: Int = 0
        var match: Match?

        init(myGames: Int, yourGames: Int, setNumber: Int) {
            self.myGames = myGames
            self.yourGames = yourGames
            self.setNumber = setNumber
        }
    }

    @Model
    final class WorkoutSessionRecord {
        var workoutSessionId: UUID?
        var startedAt: Date = Date()
        var endedAt: Date?
        var elapsedSeconds: Int?
        var activeCalories: Double?
        var totalCalories: Double?
        var averageHeartRate: Double?
        var healthKitUUID: UUID?

        init() {}
    }
}
