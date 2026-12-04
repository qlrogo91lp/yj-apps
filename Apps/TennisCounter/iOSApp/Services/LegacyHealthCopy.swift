import Foundation
import SwiftData

enum LegacyHealthCopy {
    static func copy(from source: ModelContext, to destination: ModelContainer) throws {
        let local = ModelContext(destination)
        local.autosaveEnabled = false
        let matches = try source.fetch(FetchDescriptor<RalliLegacySchema.Match>())
        let sessions = try source.fetch(FetchDescriptor<RalliLegacySchema.WorkoutSessionRecord>())
        var metrics = try Dictionary(grouping: local.fetch(FetchDescriptor<MatchHealthRecord>()), by: \.matchKey)
        var copied = try Dictionary(grouping: local.fetch(FetchDescriptor<WorkoutSessionRecord>()), by: \.legacyKey)
        for match in matches {
            let key = match.id
            let record = metrics[key]?.first ?? MatchHealthRecord(matchKey: key)
            record.caloriesBurned = match.caloriesBurned
            record.totalCaloriesBurned = match.totalCaloriesBurned
            record.workoutElapsedSeconds = match.workoutElapsedSeconds
            record.workoutCaloriesBurned = match.workoutCaloriesBurned
            record.workoutTotalCaloriesBurned = match.workoutTotalCaloriesBurned
            record.averageHeartRate = match.averageHeartRate
            if record.modelContext == nil { local.insert(record) }
            metrics[key] = [record]
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        for session in sessions {
            let key = try encoder.encode(session.persistentModelID).base64EncodedString()
            let record = copied[key]?.first ?? WorkoutSessionRecord()
            record.legacyKey = key
            record.workoutSessionId = session.workoutSessionId
            record.healthKitUUID = session.healthKitUUID
            record.startedAt = session.startedAt
            record.endedAt = session.endedAt
            record.elapsedSeconds = session.elapsedSeconds
            record.activeCalories = session.activeCalories
            record.totalCalories = session.totalCalories
            record.averageHeartRate = session.averageHeartRate
            if record.modelContext == nil { local.insert(record) }
            copied[key] = [record]
        }
        try local.save()
        try verify(matches: matches, sessions: sessions, in: ModelContext(destination), encoder: encoder)
    }

    private static func verify(matches: [RalliLegacySchema.Match], sessions: [RalliLegacySchema.WorkoutSessionRecord],
                               in verify: ModelContext, encoder: JSONEncoder) throws
    {
        let savedMatches = try Dictionary(grouping: verify.fetch(FetchDescriptor<MatchHealthRecord>()), by: \.matchKey)
        for match in matches {
            guard let row = savedMatches[match.id]?.first,
                  row.caloriesBurned == match.caloriesBurned, row.totalCaloriesBurned == match.totalCaloriesBurned,
                  row.workoutElapsedSeconds == match.workoutElapsedSeconds, row.workoutCaloriesBurned == match.workoutCaloriesBurned,
                  row.workoutTotalCaloriesBurned == match.workoutTotalCaloriesBurned,
                  row.averageHeartRate == match.averageHeartRate else { throw CocoaError(.fileWriteUnknown) }
        }
        let savedSessions = try Dictionary(grouping: verify.fetch(FetchDescriptor<WorkoutSessionRecord>()), by: \.legacyKey)
        for session in sessions {
            let key = try encoder.encode(session.persistentModelID).base64EncodedString()
            guard let row = savedSessions[key]?.first, row.workoutSessionId == session.workoutSessionId,
                  row.healthKitUUID == session.healthKitUUID, row.startedAt == session.startedAt, row.endedAt == session.endedAt,
                  row.elapsedSeconds == session.elapsedSeconds, row.activeCalories == session.activeCalories,
                  row.totalCalories == session.totalCalories, row.averageHeartRate == session.averageHeartRate
            else {
                throw CocoaError(.fileWriteUnknown)
            }
        }
    }
}
