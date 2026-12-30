import Foundation
@testable import TennisCounter_Watch_App
import Testing
import WorkoutCore

/// 건강 앱 대신 쓰는 가짜. `start` 가 부를 때마다 `outcome` 대로 수집 결과를 낸다.
@MainActor
final class FakeRecordingAccess {
    enum Outcome { case collects, fails, sessionNotCreated }

    let healthKit = WorkoutSessionService(configuration: .tennis)
    var isAuthorized: Bool
    var outcome: Outcome
    private(set) var startCount = 0
    private(set) var stopCount = 0
    /// true 면 `stop` 이 `releaseStop()` 까지 기다린다.
    var holdsStop = false
    private var stopContinuation: CheckedContinuation<Void, Never>?
    private var hasSession = false
    var savedUUIDs: [UUID] = []

    init(isAuthorized: Bool = true, outcome: Outcome = .collects) {
        self.isAuthorized = isAuthorized
        self.outcome = outcome
    }

    var access: WorkoutRecordingAccess {
        WorkoutRecordingAccess(
            requestAuthorization: {},
            isAuthorized: { [self] in MainActor.assumeIsolated { self.isAuthorized } },
            start: { [self] in MainActor.assumeIsolated { self.start() } },
            pause: { [self] in MainActor.assumeIsolated {
                self.healthKit.setElapsedDisplayForTesting(self.healthKit.elapsedDisplay?.pausing(at: Date()))
            } },
            resume: { [self] in MainActor.assumeIsolated {
                self.healthKit.setElapsedDisplayForTesting(self.healthKit.elapsedDisplay?.resuming(at: Date()))
            } },
            stop: { [self] in await stop() }
        )
    }

    private func start() {
        startCount += 1
        guard outcome != .sessionNotCreated else {
            healthKit.setCollectionStateForTesting(.failedToStart)
            return
        }
        hasSession = true
        healthKit.setElapsedDisplayForTesting(WorkoutElapsedDisplay(referenceDate: Date()))
        healthKit.setCollectionStateForTesting(outcome == .collects ? .collecting : .failedToStart)
    }

    private func stop() async -> WorkoutResult? {
        stopCount += 1
        guard hasSession else { return nil }
        hasSession = false
        if holdsStop { await withCheckedContinuation { stopContinuation = $0 } }
        let collected = healthKit.collectionState != .failedToStart
        healthKit.setCollectionStateForTesting(.idle)
        healthKit.setElapsedDisplayForTesting(healthKit.elapsedDisplay?.pausing(at: Date()))
        let uuid = collected ? UUID() : nil
        if let uuid { savedUUIDs.append(uuid) }
        return WorkoutResult(durationSeconds: 0, caloriesBurned: healthKit.currentCalories, averageHeartRate: nil,
                             totalCaloriesBurned: healthKit.currentCalories + healthKit.currentBasalCalories,
                             healthKitUUID: uuid, endedAt: Date())
    }

    func releaseStop() {
        stopContinuation?.resume()
        stopContinuation = nil
    }
}

@MainActor
struct WorkoutRecordingTests {
    private func make(_ fake: FakeRecordingAccess, defaults: UserDefaults? = nil) throws -> WorkoutRecording {
        let defaults = try defaults ?? #require(UserDefaults(suiteName: UUID().uuidString))
        return WorkoutRecording(healthKit: fake.healthKit, access: fake.access, noticeStore: RecordingOffNoticeStore(defaults: defaults))
    }

    private func settle() async throws {
        try await Task.sleep(for: .milliseconds(80))
    }

    private func isNear(_ value: TimeInterval, _ expected: TimeInterval) -> Bool {
        abs(value - expected) < 2
    }

    // MARK: - 안내

    @Test func authorizedWorkoutShowsNothing() async throws {
        let recording = try make(FakeRecordingAccess())
        recording.start()
        try await settle()

        #expect(recording.state == .recording)
        #expect(recording.notice == nil)
        #expect(recording.isMeasured)
    }

    @Test func permissionOffIsAnnouncedOnlyTheFirstTime() async throws {
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        let first = try make(FakeRecordingAccess(isAuthorized: false, outcome: .fails), defaults: defaults)
        first.start()
        try await settle()
        #expect(first.state == .permissionOff)
        #expect(first.notice == .permissionOff)

        let second = try make(FakeRecordingAccess(isAuthorized: false, outcome: .fails), defaults: defaults)
        second.start()
        try await settle()
        #expect(second.state == .permissionOff)
        #expect(second.notice == nil)
    }

    @Test func turningOnThenOffAnnouncesOnceMore() async throws {
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        for (isAuthorized, expected) in [(false, WorkoutRecordingNotice.permissionOff), (true, nil), (false, .permissionOff)] {
            let recording = try make(FakeRecordingAccess(isAuthorized: isAuthorized, outcome: isAuthorized ? .collects : .fails), defaults: defaults)
            recording.start()
            try await settle()
            #expect(recording.notice == expected)
        }
    }

    @Test func startFailureIsAnnouncedEveryTime() async throws {
        let fake = FakeRecordingAccess(outcome: .fails)
        let recording = try make(fake)
        recording.start()
        try await settle()
        #expect(recording.notice == .startFailed)

        recording.retry()
        #expect(recording.notice == nil)
        try await settle()
        #expect(fake.startCount == 2)
        #expect(recording.notice == .startFailed)

        fake.outcome = .collects
        recording.retry()
        try await settle()
        #expect(recording.state == .recording)
        #expect(recording.notice == nil)
    }

    @Test func interruptionDoesNotCoverTheScore() async throws {
        let fake = FakeRecordingAccess()
        let recording = try make(fake)
        recording.start()
        try await settle()

        fake.healthKit.setCollectionStateForTesting(.interrupted)
        try await settle()

        #expect(recording.state == .interrupted)
        #expect(recording.notice == nil)
    }

    @Test func startingTwiceKeepsOneWorkout() async throws {
        let fake = FakeRecordingAccess()
        let recording = try make(fake)
        recording.start()
        recording.start()
        try await settle()
        #expect(fake.startCount == 1)
    }

    // MARK: - 켜고 돌아오기

    @Test func turningOnStartsRecordingAndKeepsTheClock() async throws {
        let fake = FakeRecordingAccess(isAuthorized: false, outcome: .fails)
        let recording = try make(fake)
        recording.start()
        try await settle()
        let reference = Date().addingTimeInterval(-756)
        fake.healthKit.setElapsedDisplayForTesting(WorkoutElapsedDisplay(referenceDate: reference))

        fake.isAuthorized = true
        fake.outcome = .collects
        recording.appBecameActive()
        #expect(recording.state == .preparing) // "시작하지 못했어요"를 거치지 않는다
        #expect(recording.notice == nil)
        try await settle()

        #expect(recording.state == .recording)
        #expect(fake.startCount == 2)
        let now = Date()
        #expect(isNear(recording.elapsedSeconds(at: now), now.timeIntervalSince(reference)))
        #expect(recording.isMeasured)
    }

    @Test func comingBackWithoutTurningOnChangesNothing() async throws {
        let fake = FakeRecordingAccess(isAuthorized: false, outcome: .fails)
        let recording = try make(fake)
        recording.start()
        try await settle()
        recording.appBecameActive()
        try await settle()
        #expect(fake.startCount == 1)
        #expect(recording.state == .permissionOff)
    }

    /// 화면이 켜질 때마다 불린다. 기록 중이거나 사용자가 "점수만 세기"를 고른 실패를 건드리면 안 된다.
    @Test(arguments: [FakeRecordingAccess.Outcome.collects, .fails])
    func becomingActiveDoesNotRestartWhenPermissionDidNotChange(_ outcome: FakeRecordingAccess.Outcome) async throws {
        let fake = FakeRecordingAccess(outcome: outcome)
        let recording = try make(fake)
        recording.start()
        try await settle()
        recording.dismissNotice()
        recording.appBecameActive()
        try await settle()
        #expect(fake.startCount == 1)
        #expect(recording.notice == nil)
    }

    @Test func turningOnWhilePausedStaysPaused() async throws {
        let fake = FakeRecordingAccess(isAuthorized: false, outcome: .sessionNotCreated)
        let recording = try make(fake)
        recording.start()
        try await settle()
        recording.pause()
        #expect(recording.isPaused)
        let paused = recording.elapsedSeconds(at: Date().addingTimeInterval(100))

        fake.isAuthorized = true
        fake.outcome = .collects
        recording.appBecameActive()
        try await settle()

        #expect(recording.state == .recording)
        #expect(recording.clock?.pausedAt != nil)
        #expect(isNear(recording.elapsedSeconds(at: Date().addingTimeInterval(100)), paused))
    }

    // MARK: - 점수만 셀 때의 시간

    @Test func clockRunsEvenWhenNoSessionWasCreated() async throws {
        let recording = try make(FakeRecordingAccess(isAuthorized: false, outcome: .sessionNotCreated))
        recording.start()
        try await settle()

        #expect(recording.clock != nil)
        let now = Date()
        #expect(isNear(recording.elapsedSeconds(at: now.addingTimeInterval(600)), recording.elapsedSeconds(at: now) + 600))
        #expect(!recording.isMeasured)
    }

    @Test func scoreOnlyClockPausesAndResumes() async throws {
        let recording = try make(FakeRecordingAccess(isAuthorized: false, outcome: .sessionNotCreated))
        recording.start()
        try await settle()

        recording.pause()
        let paused = recording.elapsedSeconds()
        #expect(isNear(recording.elapsedSeconds(at: Date().addingTimeInterval(600)), paused))
        recording.resume()
        #expect(!recording.isPaused)
        let now = Date()
        #expect(isNear(recording.elapsedSeconds(at: now.addingTimeInterval(600)), recording.elapsedSeconds(at: now) + 600))
    }

    // MARK: - 다시 시작

    @Test func restartKeepsEarlierCaloriesOnce() async throws {
        let fake = FakeRecordingAccess()
        let recording = try make(fake)
        recording.start()
        try await settle()
        fake.healthKit.setLiveMetricsForTesting(calories: 200, basalCalories: 40)
        fake.healthKit.setCollectionStateForTesting(.interrupted)
        try await settle()

        recording.retry()
        try await settle()
        #expect(recording.activeCalories == 200)
        #expect(recording.totalCalories == 240)

        fake.healthKit.setLiveMetricsForTesting(calories: 10, basalCalories: 5)
        #expect(recording.activeCalories == 210)
        #expect(recording.totalCalories == 255)

        recording.requestEnd()
        let summary = try #require(await recording.finish())
        #expect(summary.isMeasured)
        #expect(summary.result.caloriesBurned == 210)
        #expect(summary.result.totalCaloriesBurned == 255)
        #expect(summary.result.healthKitUUID == fake.savedUUIDs.last)
        #expect(summary.otherHealthKitUUIDs == Array(fake.savedUUIDs.dropLast()))
    }

    // MARK: - 종료

    @Test func scoreOnlyWorkoutEndsWithTimeButNoMeasurement() async throws {
        let recording = try make(FakeRecordingAccess(isAuthorized: false, outcome: .sessionNotCreated))
        let started = Date()
        recording.start()
        try await settle()
        recording.requestEnd()
        let summary = try #require(await recording.finish())
        #expect(!summary.isMeasured)
        #expect((0 ... Int(Date().timeIntervalSince(started))).contains(summary.elapsedSeconds))
        #expect(summary.result.endedAt != nil)
        #expect(await recording.finish() == nil) // 두 번 끝내도 빈 기록을 보내지 않는다
    }

    @Test func endingBeforeStartingHasNoSummary() async throws {
        let recording = try make(FakeRecordingAccess())
        recording.requestEnd()
        #expect(await recording.finish() == nil)
    }

    /// 다시 시작하는 동안 운동을 끝내면 새 세션이 남아 워치가 계속 운동 중이 된다.
    @Test func endingDuringRestartDoesNotLeaveAWorkoutRunning() async throws {
        let fake = FakeRecordingAccess()
        let recording = try make(fake)
        recording.start()
        try await settle()
        fake.healthKit.setLiveMetricsForTesting(calories: 50)
        fake.healthKit.setCollectionStateForTesting(.interrupted)
        fake.holdsStop = true
        recording.retry()
        try await settle()

        recording.requestEnd()
        async let summary = recording.finish()
        try await settle()
        fake.releaseStop()

        let ended = try #require(await summary)
        #expect(fake.startCount == 1)
        #expect(ended.result.caloriesBurned == 50)
        #expect(ended.result.healthKitUUID == fake.savedUUIDs.first)
        #expect(ended.otherHealthKitUUIDs.isEmpty)
    }

    @Test func endingClosesTheNotice() async throws {
        let recording = try make(FakeRecordingAccess(isAuthorized: false, outcome: .fails))
        recording.start()
        try await settle()
        #expect(recording.notice != nil)
        recording.requestEnd()
        #expect(recording.notice == nil)
    }
}
