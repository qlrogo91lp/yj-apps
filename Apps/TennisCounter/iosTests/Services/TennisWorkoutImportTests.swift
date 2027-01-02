import Foundation
import SwiftData
@testable import TennisCounter
import Testing
import WorkoutCore

@MainActor
struct TennisWorkoutImportTests {
    private let start = Date(timeIntervalSince1970: 1000)

    private func workout(uuid: UUID = UUID(), ralli: Bool = true) -> TennisWorkout {
        TennisWorkout(uuid: uuid, start: start, end: start.addingTimeInterval(900), duration: 800,
                      activeCalories: 64, totalCalories: 71, heartRate: 125, fromRalli: ralli)
    }

    private func match(session: UUID, offset: Double = 0) -> Match {
        let match = Match()
        match.workoutSessionId = session
        match.startedAt = start.addingTimeInterval(offset)
        match.endedAt = match.startedAt.addingTimeInterval(100)
        return match
    }

    @Test func repeatedImportKeepsOneScorelessWorkoutAndSticker() throws {
        let fixture = try TestPersistence.make()
        let sample = workout(ralli: false)
        for _ in 0 ..< 2 {
            try fixture.sessions.importWorkouts([sample], matches: [])
        }
        let sessions = try MatchSessionGroup.group([], records: fixture.sessions.fetchAll())
        #expect(sessions.count == 1)
        #expect(sessions.first?.matches.isEmpty == true)
        #expect(sessions.first?.activeCalories == 64)
        let latest = try #require(try fixture.sessions.fetchLatestEnded())
        #expect(SessionShareData(record: latest)?.result.durationSeconds == 800)
    }

    @Test func scoresArrivingAfterImportKeepMultipleMatchesAndSingleWorkout() throws {
        let fixture = try TestPersistence.make()
        let sample = workout(), sid = UUID()
        let matches = [match(session: sid), match(session: sid, offset: 200)]
        try fixture.sessions.importWorkouts([sample], matches: [])
        try fixture.sessions.importWorkouts([sample], matches: matches)
        let records = try fixture.sessions.fetchAll()
        let groups = MatchSessionGroup.group(matches, records: records)
        #expect(groups.count == 1)
        #expect(groups.first?.record?.workoutSessionId == sid)
        #expect(groups.first?.matchCount == 2)
        let stats = SummaryViewModel()
        stats.selectedPeriod = .all
        #expect(stats.stats(from: matches, records: records).totalCalories == 64)
    }

    @Test(arguments: [true, false]) func watchAndHealthArrivalOrderKeepsBestValues(watchFirst: Bool) throws {
        let fixture = try TestPersistence.make()
        let sid = UUID(), sample = workout()
        let watch = WorkoutSessionRecord()
        watch.startedAt = start
        watch.workoutSessionId = sid
        watch.healthKitUUID = sample.uuid
        watch.activeCalories = 72
        if watchFirst { try fixture.sessions.upsert(watch) }
        try fixture.sessions.importWorkouts([sample], matches: [])
        if !watchFirst { try fixture.sessions.upsert(watch) }
        let records = try fixture.sessions.fetchAll()
        #expect(records.count == 1)
        #expect(records.first?.workoutSessionId == sid)
        #expect(records.first?.activeCalories == 72)
        #expect(records.first?.averageHeartRate == 125)
    }

    @Test func ambiguousIntervalsAndOtherSourcesKeepSeparateScores() throws {
        let fixture = try TestPersistence.make()
        let sample = workout(), external = workout(ralli: false)
        let a = match(session: UUID()), b = match(session: UUID())
        try fixture.sessions.importWorkouts([sample, external], matches: [a])
        try fixture.sessions.importWorkouts([sample, external], matches: [a, b])
        #expect(try Set(fixture.sessions.fetchAll().compactMap(\.workoutSessionId)) == [sample.uuid, external.uuid])
        #expect(TennisWorkoutLinks.resolve([sample, workout()], matches: [a], records: []).isEmpty)
    }

    @Test func emptyOrDeniedReadPreservesLocalRecordsAndSets() throws {
        let fixture = try TestPersistence.make()
        let sid = UUID(), saved = match(session: sid)
        saved.sets = [SetRecord(myGames: 6, yourGames: 4, setNumber: 1)]
        saved.caloriesBurned = 14
        try fixture.matches.upsert(saved)
        try fixture.sessions.importWorkouts([workout()], matches: [saved])
        try fixture.sessions.importWorkouts([], matches: [saved])
        let loaded = try #require(fixture.relaunched().matches.fetchAll().first)
        #expect(loaded.sets?.first?.myGames == 6)
        #expect(loaded.caloriesBurned == 14)
        #expect(try fixture.sessions.fetchAll().count == 1)
    }

    @Test func workoutRemainingInHealthStaysDeletedFromHistory() throws {
        let fixture = try TestPersistence.make()
        let sample = workout()
        try fixture.sessions.importWorkouts([sample], matches: [])
        try fixture.sessions.delete(sessionId: sample.uuid)
        try fixture.sessions.importWorkouts([sample], matches: [])
        #expect(try fixture.sessions.fetchAll().isEmpty)
    }

    @Test func lateAmbiguityRemovesOnlyInferredSegmentValues() throws {
        let fixture = try TestPersistence.make()
        let sample = workout(), first = match(session: UUID())
        first.caloriesBurned = 13
        try fixture.matches.upsert(first)
        try fixture.sessions.importWorkouts([sample], matches: [first])
        try fixture.matches.restore(id: first.id, from: sample.uuid, metrics: TennisSegmentMetrics(active: 15, total: 22, heart: 130))
        let another = match(session: UUID())
        try fixture.matches.upsert(another)
        try fixture.sessions.importWorkouts([sample], matches: [first, another])
        let restored = try #require(fixture.relaunched().matches.fetchAll().first { $0.id == first.id })
        #expect(restored.caloriesBurned == 13)
        #expect(restored.averageHeartRate == nil)
        #expect(restored.totalCaloriesBurned == nil)
    }

    @Test func segmentRestoreOnlyFillsMissingValuesOfExistingScore() throws {
        let fixture = try TestPersistence.make(), saved = match(session: UUID())
        saved.caloriesBurned = 12
        try fixture.matches.upsert(saved)
        let segment = TennisSegmentMetrics(active: 30, total: 35, heart: 131)
        try fixture.matches.restore(id: saved.id, from: UUID(), metrics: segment)
        let result = try #require(fixture.matches.fetchAll().first)
        #expect(result.caloriesBurned == 12)
        #expect(result.totalCaloriesBurned == 35)
        #expect(result.averageHeartRate == 131)
        let deletedID = result.id
        try fixture.matches.delete(result)
        try fixture.matches.restore(id: deletedID, from: UUID(), metrics: segment)
        #expect(try fixture.newContext().fetch(FetchDescriptor<MatchHealthRecord>()).isEmpty)
    }

    /// 도중에 멈췄다 다시 시작하면 건강 앱에 운동이 둘 생긴다. 세션 레코드 하나가 둘을 합친 값이라
    /// 앞 구간이 따로 보이면 시간과 칼로리가 두 번 세진다. 동기화가 먼저 온 경우도 같다.
    @Test(arguments: [true, false]) func earlierPartOfRestartedWorkoutIsNotShownSeparately(importedFirst: Bool) throws {
        let fixture = try TestPersistence.make()
        let part = workout()
        if importedFirst { try fixture.sessions.importWorkouts([part], matches: []) }

        let merged = WorkoutSessionRecord()
        merged.workoutSessionId = UUID()
        merged.healthKitUUID = UUID()
        merged.activeCalories = 200
        try fixture.sessions.upsert(merged, hiding: [part.uuid])
        try fixture.sessions.importWorkouts([part], matches: [])

        #expect(try fixture.sessions.fetchAll().map(\.activeCalories) == [200])
    }

    /// 앞 구간을 숨길 때 지우는 것은 건강 앱에서 가져온 사본뿐이다. 워치가 보낸 세션 기록은 남는다.
    @Test func hidingEarlierPartKeepsRecordedSession() throws {
        let fixture = try TestPersistence.make(), uuid = UUID()
        let recorded = WorkoutSessionRecord()
        recorded.workoutSessionId = UUID()
        recorded.healthKitUUID = uuid
        try fixture.sessions.upsert(recorded)

        let merged = WorkoutSessionRecord()
        merged.workoutSessionId = UUID()
        try fixture.sessions.upsert(merged, hiding: [uuid])

        #expect(try fixture.sessions.fetchAll().count == 2)
    }
}
