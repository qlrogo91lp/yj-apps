import Foundation
import SwiftData
@testable import TennisCounter
import Testing

@MainActor
struct RalliStorageTests {
    @Test func newScoreAndRetransmissionPersistOnlyScoreFieldsInMirrorStore() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let storage = try RalliStorage(scoreURL: folder.appending(path: "scores.store"), cloud: false)
        let service = MatchPersistenceService()
        service.configure(with: ModelContext(storage.scores), health: ModelContext(storage.health))
        let sid = UUID(), mid = UUID()
        for heart in [132.0, nil] {
            let match = Match()
            match.matchId = mid
            match.workoutSessionId = sid
            match.durationSeconds = 600
            match.averageHeartRate = heart
            match.caloriesBurned = 90
            match.sets = [SetRecord(myGames: 6, yourGames: 2, setNumber: 1)]
            try service.upsert(match)
        }
        let raw = try ModelContext(storage.scores).fetch(FetchDescriptor<Match>())
        #expect(raw.count == 1)
        #expect(raw.first?.durationSeconds == 600)
        #expect(raw.first?.sets?.first?.myGames == 6)
        #expect(raw.first?.workoutSessionId == sid)
        #expect(raw.first?.averageHeartRate == nil)
        #expect(raw.first?.caloriesBurned == nil)
        let rows = try ModelContext(storage.health).fetch(FetchDescriptor<MatchHealthRecord>())
        #expect(rows.count == 1)
        #expect(rows.first?.matchKey == raw.first?.id)
        #expect(rows.first?.averageHeartRate == 132)
        #expect(rows.first?.caloriesBurned == 90)
    }

    @Test func retryAfterCopyBeforeScoreTransitionKeepsOriginalRows() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let sourceSchema = Schema(RalliLegacySchema.models)
        let source = try ModelContainer(for: sourceSchema, configurations: ModelConfiguration(schema: sourceSchema,
                                                                                              url: folder.appending(path: "legacy.store"),
                                                                                              cloudKitDatabase: .none))
        let context = ModelContext(source)
        let match = RalliLegacySchema.Match()
        match.workoutTotalCaloriesBurned = 404
        context.insert(match)
        // Two old records can both lack a session ID; each has its own persistent row identity.
        for energy in [11.0, 22.0] {
            let record = RalliLegacySchema.WorkoutSessionRecord()
            record.activeCalories = energy
            context.insert(record)
        }
        try context.save()
        let storage = try RalliStorage(scoreURL: folder.appending(path: "scores.store"), cloud: false)
        for _ in 0 ..< 2 {
            try LegacyHealthCopy.copy(from: ModelContext(source), to: storage.health)
        }
        let health = ModelContext(storage.health)
        let rows = try health.fetch(FetchDescriptor<MatchHealthRecord>())
        #expect(rows.count == 1)
        #expect(rows.first?.workoutTotalCaloriesBurned == 404)
        #expect(try health.fetch(FetchDescriptor<WorkoutSessionRecord>()).compactMap(\.activeCalories).sorted() == [11, 22])
        #expect(try context.fetchCount(FetchDescriptor<RalliLegacySchema.WorkoutSessionRecord>()) == 2)
    }

    @Test func olderStoreWithoutSessionEntityCanSkipReleases() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "default.store")
        try autoreleasepool {
            let schema = Schema([RalliLegacySchema.Match.self, RalliLegacySchema.SetRecord.self])
            let config = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
            let container = try ModelContainer(for: schema, configurations: config)
            let context = ModelContext(container)
            let match = RalliLegacySchema.Match()
            match.caloriesBurned = 55
            context.insert(match)
            try context.save()
        }
        let storage = try RalliStorage(scoreURL: url, cloud: false)
        #expect(try ModelContext(storage.scores).fetchCount(FetchDescriptor<Match>()) == 1)
        #expect(try ModelContext(storage.health).fetch(FetchDescriptor<MatchHealthRecord>()).first?.caloriesBurned == 55)
    }

    @Test func upgradeRetainsScoresAndHealthAcrossReopen() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "default.store")
        let matchID = UUID(), sessionID = UUID(), workoutID = UUID()

        try autoreleasepool {
            let schema = Schema(RalliLegacySchema.models)
            let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none))
            let context = ModelContext(container)
            let match = RalliLegacySchema.Match()
            match.id = matchID
            match.workoutSessionId = sessionID
            match.caloriesBurned = 41
            match.averageHeartRate = 122
            let set = RalliLegacySchema.SetRecord(myGames: 6, yourGames: 2, setNumber: 1)
            match.sets = [set]
            context.insert(match)
            let record = RalliLegacySchema.WorkoutSessionRecord()
            record.workoutSessionId = sessionID
            record.healthKitUUID = workoutID
            record.activeCalories = 70
            context.insert(record)
            try context.save()
        }

        // A failed local write must leave the original store openable on retry.
        let healthFolder = folder.appending(path: "Health")
        try Data().write(to: healthFolder)
        #expect(throws: (any Error).self) { try RalliStorage(scoreURL: url, cloud: false) }
        try FileManager.default.removeItem(at: healthFolder)
        for _ in 0 ..< 2 {
            try autoreleasepool {
                let storage = try RalliStorage(scoreURL: url, cloud: false)
                let scores = ModelContext(storage.scores)
                let local = ModelContext(storage.health)
                let matches = try scores.fetch(FetchDescriptor<Match>())
                #expect(matches.count == 1)
                #expect(matches.first?.id == matchID)
                #expect(matches.first?.sets?.first?.myGames == 6)
                #expect(matches.first?.workoutSessionId == sessionID)
                #expect(matches.first?.averageHeartRate == nil)
                let metrics = try local.fetch(FetchDescriptor<MatchHealthRecord>())
                #expect(metrics.count == 1)
                #expect(metrics.first?.matchKey == matchID)
                #expect(metrics.first?.averageHeartRate == 122)
                #expect(metrics.first?.caloriesBurned == 41)
                let sessions = try local.fetch(FetchDescriptor<WorkoutSessionRecord>())
                #expect(sessions.count == 1)
                #expect(sessions.first?.activeCalories == 70)
                #expect(sessions.first?.healthKitUUID == workoutID)
            }
        }
    }
}
