import Foundation
import SwiftData
@testable import TennisCounter
import Testing
import WorkoutCore

private actor WorkoutDeleterSpy: WorkoutDeleting {
    private let outcome: WorkoutDeletionOutcome
    private var calls: [[UUID]] = []

    init(outcome: WorkoutDeletionOutcome) {
        self.outcome = outcome
    }

    func deleteWorkouts(uuids: [UUID]) async -> WorkoutDeletionOutcome {
        calls.append(uuids)
        return outcome
    }

    func receivedUUIDs() -> [[UUID]] {
        calls
    }
}

extension HistoryViewModelTests {
    private struct Fixture {
        let persistence: TestPersistence
        let viewModel: HistoryViewModel
        let session: MatchSessionGroup
    }

    private func makeFixture(
        healthKitUUID: UUID?,
        matchCount: Int = 1,
        workoutDeleter: any WorkoutDeleting
    ) throws -> Fixture {
        let persistence = try TestPersistence.make()
        let context = persistence.newContext()
        let sessionID = UUID()
        for index in 0 ..< matchCount {
            let match = Match()
            match.workoutSessionId = sessionID
            match.startedAt = Date().addingTimeInterval(Double(index * 60))
            context.insert(match)
        }
        try context.save()

        let record = WorkoutSessionRecord()
        record.workoutSessionId = sessionID
        record.healthKitUUID = healthKitUUID
        try persistence.sessions.upsert(record)

        let viewModel = HistoryViewModel(persistence: persistence, workoutDeleter: workoutDeleter)
        viewModel.configure(modelContext: context)
        viewModel.loadInitial()
        let session = try #require(viewModel.listSessions.first { $0.id == sessionID })
        return Fixture(persistence: persistence, viewModel: viewModel, session: session)
    }

    @Test func deleteWithHealthKitUUIDPassesUUIDToDeleter() async throws {
        let uuid = UUID()
        let spy = WorkoutDeleterSpy(outcome: .deleted)
        let fixture = try makeFixture(healthKitUUID: uuid, workoutDeleter: spy)

        let task = try #require(fixture.viewModel.delete(fixture.session))
        await task.value

        #expect(await spy.receivedUUIDs() == [[uuid]])
    }

    /// 도중에 다시 시작한 운동은 건강 앱에 여러 개로 남는다. 앞 구간은 Ralli 에서 숨겨져 있어 여기서 지우지 않으면 지울 길이 없다.
    @Test func deletingRestartedSessionPassesEveryPart() async throws {
        let last = UUID(), first = UUID(), second = UUID()
        let spy = WorkoutDeleterSpy(outcome: .deleted)
        let fixture = try makeFixture(healthKitUUID: nil, workoutDeleter: spy)
        let recorder = WorkoutSessionRecorder(persistence: fixture.persistence.sessions)
        recorder.record(WorkoutEndMessage(sessionId: fixture.session.id, elapsedSeconds: 600, healthKitUUID: last,
                                          otherHealthKitUUIDs: [first, second]))
        fixture.viewModel.loadInitial()
        let session = try #require(fixture.viewModel.listSessions.first { $0.id == fixture.session.id })

        let task = try #require(fixture.viewModel.delete(session))
        await task.value

        let calls = await spy.receivedUUIDs()
        #expect(calls.count == 1)
        #expect(Set(calls.joined()) == [last, first, second])
    }

    @Test func deleteWithoutHealthKitUUIDDoesNotCallDeleter() async throws {
        let spy = WorkoutDeleterSpy(outcome: .failed)
        let fixture = try makeFixture(healthKitUUID: nil, workoutDeleter: spy)

        let task = fixture.viewModel.delete(fixture.session)

        #expect(task == nil)
        #expect(await spy.receivedUUIDs().isEmpty)
        #expect(fixture.viewModel.deletionFailure == nil)
    }

    @Test func deleteMultiMatchSessionPassesOneUUID() async throws {
        let uuid = UUID()
        let spy = WorkoutDeleterSpy(outcome: .deleted)
        let fixture = try makeFixture(healthKitUUID: uuid, matchCount: 3, workoutDeleter: spy)

        let task = try #require(fixture.viewModel.delete(fixture.session))
        await task.value

        #expect(await spy.receivedUUIDs() == [[uuid]])
    }

    @Test func deleteWhenHealthKitDeletionFailsStillDeletesSwiftData() async throws {
        let spy = WorkoutDeleterSpy(outcome: .failed)
        let fixture = try makeFixture(healthKitUUID: UUID(), workoutDeleter: spy)

        let task = try #require(fixture.viewModel.delete(fixture.session))
        await task.value

        let reloaded = fixture.persistence.relaunched()
        #expect(try reloaded.newContext().fetch(FetchDescriptor<Match>()).isEmpty)
        #expect(try reloaded.sessions.fetchAll().isEmpty)
    }

    @Test(arguments: [WorkoutDeletionOutcome.failed, .notAuthorized])
    func deleteWithFailureOutcomePublishesFailure(outcome: WorkoutDeletionOutcome) async throws {
        let spy = WorkoutDeleterSpy(outcome: outcome)
        let fixture = try makeFixture(healthKitUUID: UUID(), workoutDeleter: spy)

        let task = try #require(fixture.viewModel.delete(fixture.session))
        await task.value

        #expect(fixture.viewModel.deletionFailure == outcome)
    }

    @Test(arguments: [WorkoutDeletionOutcome.deleted, .nothingToDelete])
    func deleteWithSuccessfulOutcomeLeavesFailureNil(outcome: WorkoutDeletionOutcome) async throws {
        let spy = WorkoutDeleterSpy(outcome: outcome)
        let fixture = try makeFixture(healthKitUUID: UUID(), workoutDeleter: spy)

        let task = try #require(fixture.viewModel.delete(fixture.session))
        await task.value

        #expect(fixture.viewModel.deletionFailure == nil)
    }
}
