import Foundation
import MonitoringCore
@testable import TennisCounter_Watch_App
import Testing
import WorkoutCore

struct WorkoutSessionViewModelTests {
    @Test @MainActor func manualDrawResultShowsFiveAll() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))
        vm.scoreVM.myGameScore = 5
        vm.scoreVM.yourGameScore = 5

        vm.scoreVM.finishAsDraw()

        guard case let .finished(session) = vm.phase else {
            Issue.record("Expected draw result screen")
            return
        }
        #expect(session.result == .draw)
        #expect(session.resultScore.my == 5)
        #expect(session.resultScore.your == 5)
        #expect(session.mySetScore == 0)
    }

    @Test @MainActor func phoneEndFinishesMirrorOnceAndPreservesItsMatchIdentity() {
        let vm = WorkoutSessionViewModel()
        let sid = UUID()
        let mid = UUID()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false), sessionId: sid, matchId: mid, isRemote: true)
        let message = phoneEnd(sessionId: sid, matchId: mid)

        #expect(vm.handleIncomingMatchEnd(message))

        guard case let .finished(session) = vm.phase else {
            Issue.record("Expected mirrored draw result")
            return
        }
        #expect(session.id == mid)
        #expect(session.startedAt == message.startedAt)
        #expect(session.endedAt == message.endedAt)
        #expect(session.result == .draw)
        #expect(session.resultScore.my == 5)
        #expect(session.resultScore.your == 5)
        #expect(session.elapsedAtEnd == 1200)
        #expect(session.elapsedAtStart == 600)
        #expect(session.kcalAtStart == 100)
        #expect(session.kcalAtEnd == 160)
        #expect(session.totalKcalAtStart == 120)
        #expect(session.totalKcalAtEnd == 190)
        #expect(vm.saveAckState == .idle)
        #expect(!vm.handleIncomingMatchEnd(message))
    }

    @Test(arguments: [(true, false, false), (false, true, false), (false, false, true)])
    @MainActor func phoneEndRejectsDriverAndUnrelatedMatches(driver: Bool, wrongSession: Bool, wrongMatch: Bool) {
        let vm = WorkoutSessionViewModel()
        let sid = UUID()
        let mid = UUID()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false), sessionId: sid, matchId: mid, isRemote: !driver)
        let message = phoneEnd(sessionId: wrongSession ? UUID() : sid, matchId: wrongMatch ? UUID() : mid)

        #expect(!vm.handleIncomingMatchEnd(message))
        guard case .playing = vm.phase else {
            Issue.record("Unrelated match end must not finish the active match")
            return
        }
    }

    @Test @MainActor func phoneEndRejectsMalformedSetScores() {
        let vm = WorkoutSessionViewModel()
        let sid = UUID()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false), sessionId: sid, isRemote: true)

        #expect(!vm.handleIncomingMatchEnd(phoneEnd(sessionId: sid, matchId: nil, sets: [[]])))
    }

    @Test @MainActor func legacyPhoneEndWithoutMatchIdFinishesCurrentMirror() {
        let vm = WorkoutSessionViewModel()
        let sid = UUID()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false), sessionId: sid, isRemote: true)

        #expect(vm.handleIncomingMatchEnd(phoneEnd(sessionId: sid, matchId: nil)))
    }

    @Test @MainActor func publishedPhoneEndReachesTheMirroredResult() async throws {
        let vm = WorkoutSessionViewModel()
        let sid = UUID()
        let mid = UUID()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false), sessionId: sid, matchId: mid, isRemote: true)
        MatchConnectivity.shared.receivedMatchEnd = phoneEnd(sessionId: sid, matchId: mid)
        defer { MatchConnectivity.shared.receivedMatchEnd = nil }

        try await Task.sleep(for: .milliseconds(50))

        guard case let .finished(session) = vm.phase else {
            Issue.record("Expected receivedMatchEnd subscription to finish the mirror")
            return
        }
        #expect(session.id == mid)
        #expect(session.result == .draw)
    }

    private func phoneEnd(sessionId: UUID, matchId: UUID?, sets: [[Int]] = [[5, 5]]) -> MatchEndMessage {
        MatchEndMessage(
            sessionId: sessionId, result: "draw", completedSets: sets,
            startedAt: Date(timeIntervalSince1970: 1_000_000), endedAt: Date(timeIntervalSince1970: 1_000_600),
            durationSeconds: 600, calories: 60, averageHeartRate: 130,
            mode: MatchFormat.oneSet.rawValue, noAdRule: true, totalCalories: 70,
            matchId: matchId, workoutElapsedSeconds: 1200, workoutCalories: 160, workoutTotalCalories: 190
        )
    }

    @Test @MainActor func finishMatchSetsPhaseImmediately() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))
        vm.finishMatch(result: .draw, completedSets: [])

        guard case .finished = vm.phase else {
            Issue.record("Expected .finished phase immediately after finishMatch")
            return
        }
    }

    @Test @MainActor func finishMatchPopulatesSetScores() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .bestOfThree, noAdRule: true, noTieRule: false))

        let sets = [
            SetScore(my: 6, your: 3),
            SetScore(my: 2, your: 6),
        ]
        vm.finishMatch(result: .draw, completedSets: sets)

        guard case let .finished(session) = vm.phase else {
            Issue.record("Expected .finished phase")
            return
        }
        #expect(session.mySetScore == 1)
        #expect(session.yourSetScore == 1)
    }

    @Test @MainActor func restartMatchReusesOptions() {
        let vm = WorkoutSessionViewModel()
        let options = MatchOptions(mode: .bestOfThree, noAdRule: false, noTieRule: true)
        vm.startMatch(options: options)
        vm.finishMatch(result: .win, completedSets: [SetScore(my: 6, your: 3)])

        vm.restartMatch()

        guard case let .playing(newOptions) = vm.phase else {
            Issue.record("Expected .playing phase after restartMatch")
            return
        }
        #expect(newOptions.mode == .bestOfThree)
        #expect(newOptions.noAdRule == false)
        #expect(newOptions.noTieRule == true)
    }

    @Test @MainActor func endWorkoutClearsCurrentSession() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))
        #expect(vm.currentSession() != nil)
        vm.endWorkout()
        #expect(vm.currentSession() == nil)
    }

    @Test @MainActor func endWorkoutDuringMatchInProgressClearsSession() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .bestOfThree, noAdRule: false, noTieRule: true))
        vm.endWorkout()
        #expect(vm.currentSession() == nil)
    }

    @Test @MainActor func endWorkoutTwiceIsIdempotent() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))
        vm.endWorkout()
        vm.endWorkout()
        #expect(vm.currentSession() == nil)
        #expect(vm.isPaused == false)
    }

    @Test @MainActor func endWorkoutDoesNotResetPhase() {
        // Watch의 endWorkout은 HealthKit 세션만 종료하고 phase는 변경하지 않음
        // startNewMatch()가 phase를 .modeSelection으로 리셋하는 역할
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))
        vm.endWorkout()
        guard case .playing = vm.phase else {
            Issue.record("endWorkout should not reset phase — phase should remain .playing")
            return
        }
    }

    @Test @MainActor func startOwnMatchClearsStaleRemoteScoreState() {
        let service = MatchConnectivity.shared
        service.receivedScoreState = ScoreState(
            myScore: 15, yourScore: 0,
            myGameScore: 3, yourGameScore: 2,
            mySetScore: 1, yourSetScore: 0,
            completedSets: [], isTieBreak: false
        )
        defer { service.receivedScoreState = nil }

        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false), isRemote: false)

        #expect(service.receivedScoreState == nil)
    }

    @Test @MainActor func remoteMatchStartDoesNotClearScoreState() {
        let service = MatchConnectivity.shared
        let existing = ScoreState(
            myScore: 15, yourScore: 0,
            myGameScore: 3, yourGameScore: 2,
            mySetScore: 1, yourSetScore: 0,
            completedSets: [], isTieBreak: false
        )
        service.receivedScoreState = existing
        defer { service.receivedScoreState = nil }

        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false), isRemote: true)

        #expect(service.receivedScoreState != nil)
    }

    @Test @MainActor func remoteWorkoutEndedDefaultsFalse() {
        let vm = WorkoutSessionViewModel()
        #expect(vm.remoteWorkoutEnded == false)
    }

    // MARK: - Metrics Broadcast

    /// 경기 중이 아니어도 브로드캐스트한다 — 폰이 모드 선택·결과 화면에서도 수치를 유지하도록.
    @Test @MainActor func metricsBroadcastEvenWhenNotPlaying() {
        let vm = WorkoutSessionViewModel()
        vm.broadcastMetrics()
        #expect(vm.lastMetrics != nil)
    }

    @Test @MainActor func metricsBroadcastWhenPlaying() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))
        vm.broadcastMetrics()
        #expect(vm.lastMetrics != nil)
    }

    @Test @MainActor func metricsHeartRateReflectsHealthKit() {
        let healthKit = WorkoutSessionService(configuration: .tennis)
        healthKit.setLiveMetricsForTesting(heartRate: 140)
        let vm = WorkoutSessionViewModel(healthKit: healthKit)
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))
        vm.broadcastMetrics()
        #expect(vm.lastMetrics?.heartRate == 140)
    }

    /// 칼로리는 경기 구간 델타가 아니라 워크아웃 누적값을 그대로 싣는다.
    /// 경기 구간 값은 저장 시점에 종료값 - 시작값으로 만든다.
    @Test @MainActor func metricsCaloriesAreWorkoutCumulative() {
        let healthKit = WorkoutSessionService(configuration: .tennis)
        healthKit.setLiveMetricsForTesting(calories: 100)
        let vm = WorkoutSessionViewModel(healthKit: healthKit)
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))
        healthKit.setLiveMetricsForTesting(calories: 150)
        vm.broadcastMetrics()
        #expect(vm.lastMetrics?.activeCalories == 150)
    }

    @MainActor
    @Test func currentMetricsReflectsHealthKitValues() async throws {
        let healthKit = WorkoutSessionService(configuration: .tennis)
        let viewModel = WorkoutSessionViewModel(healthKit: healthKit)

        healthKit.setLiveMetricsForTesting(heartRate: 142, calories: 245, basalCalories: 58, elapsedSeconds: 1523)
        try await Task.sleep(for: .milliseconds(50))

        #expect(viewModel.currentMetrics.elapsedSeconds == 1523)
        #expect(viewModel.currentMetrics.activeCalories == 245)
        #expect(viewModel.currentMetrics.totalCalories == 303)
        #expect(viewModel.currentMetrics.heartRate == 142)
    }

    /// 총 칼로리 = 활동 + 휴식, 역시 누적값.
    @Test @MainActor func metricsTotalCaloriesIncludeBasalCumulative() {
        let healthKit = WorkoutSessionService(configuration: .tennis)
        healthKit.setLiveMetricsForTesting(calories: 100, basalCalories: 20)
        let vm = WorkoutSessionViewModel(healthKit: healthKit)
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))
        healthKit.setLiveMetricsForTesting(calories: 150, basalCalories: 40)
        vm.broadcastMetrics()
        #expect(vm.lastMetrics?.totalCalories == 190)
    }

    @Test @MainActor func restartMatchResetsScoreVM() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))
        vm.scoreVM.myGameScore = 3
        vm.scoreVM.mySetScore = 1
        vm.scoreVM.completedSets = [SetScore(my: 6, your: 4)]

        vm.restartMatch()

        #expect(vm.scoreVM.myGameScore == 0)
        #expect(vm.scoreVM.mySetScore == 0)
        #expect(vm.scoreVM.completedSets.isEmpty)
    }

    /// 경기가 끝난 뒤에도 워크아웃이 살아있으면 계속 브로드캐스트한다.
    @Test @MainActor func metricsBroadcastAfterMatchFinished() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))
        vm.finishMatch(result: .win, completedSets: [SetScore(my: 6, your: 3)])
        vm.broadcastMetrics()
        #expect(vm.lastMetrics != nil)
    }

    @Test @MainActor func driverIgnoresRemoteScoreState() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))
        vm.scoreVM.myGameScore = 2
        vm.applyIncomingScoreStateForTest(ScoreState(
            myScore: 0, yourScore: 0, myGameScore: 5, yourGameScore: 5,
            mySetScore: 0, yourSetScore: 0, completedSets: [], isTieBreak: false
        ))
        #expect(vm.scoreVM.myGameScore == 2)
    }

    @Test @MainActor func mirrorAppliesRemoteScoreState() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false), isRemote: true)
        vm.applyIncomingScoreStateForTest(ScoreState(
            myScore: 30, yourScore: 15, myGameScore: 3, yourGameScore: 2,
            mySetScore: 0, yourSetScore: 0, completedSets: [], isTieBreak: false
        ))
        #expect(vm.scoreVM.myGameScore == 3)
        #expect(vm.scoreVM.score.myScore == 30)
    }

    @Test @MainActor func restartMatchPreservesMirrorRole() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false), isRemote: true) // mirror
        vm.finishMatch(result: .win, completedSets: [SetScore(my: 6, your: 4)])
        vm.restartMatch()
        vm.applyIncomingScoreStateForTest(ScoreState(
            myScore: 30, yourScore: 15, myGameScore: 3, yourGameScore: 2,
            mySetScore: 0, yourSetScore: 0, completedSets: [], isTieBreak: false
        ))
        #expect(vm.scoreVM.myGameScore == 3) // restartMatch 후에도 mirror 역할이 유지되어 원격 상태를 적용
    }

    @Test @MainActor func mirrorIgnoresScoreStateAfterMatchFinished() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false), isRemote: true) // mirror
        vm.finishMatch(result: .win, completedSets: [SetScore(my: 6, your: 4)])
        vm.applyIncomingScoreStateForTest(ScoreState(
            myScore: 30, yourScore: 15, myGameScore: 3, yourGameScore: 2,
            mySetScore: 0, yourSetScore: 0, completedSets: [], isTieBreak: false
        ))
        #expect(vm.scoreVM.myGameScore == 0) // 경기 종료 후 늦게 도착한 상태는 무시
    }

    @Test @MainActor func driverYieldsToSmallerSessionIdOnSimultaneousStart() throws {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false)) // driver, workoutSessionId는 init에서 랜덤 생성
        let smallerId = try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000000"))
        vm.applyIncomingSessionStartForTest(SessionStartMessage(
            sessionId: smallerId,
            options: MatchOptions(mode: .bestOfThree, noAdRule: false, noTieRule: false),
            workoutStartDate: Date()
        ))
        #expect(vm.scoreVM.options.mode == .bestOfThree) // 더 작은 sessionId가 우선해 mirror로 전환
    }

    @Test @MainActor func driverKeepsDrivingAgainstLargerSessionIdOnSimultaneousStart() throws {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false)) // driver
        let largerId = try #require(UUID(uuidString: "FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF"))
        vm.applyIncomingSessionStartForTest(SessionStartMessage(
            sessionId: largerId,
            options: MatchOptions(mode: .bestOfThree, noAdRule: false, noTieRule: false),
            workoutStartDate: Date()
        ))
        #expect(vm.scoreVM.options.mode == .oneSet) // 더 큰 sessionId는 우선권이 없어 무시되고 driver 유지
    }

    @Test @MainActor func workoutEndIgnoredWhenSessionIdMismatch() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))
        vm.handleIncomingWorkoutEndForTest(UUID())
        #expect(vm.remoteWorkoutEnded == false)
    }

    @Test @MainActor func workoutEndAppliedWhenSessionIdMatches() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))
        vm.handleIncomingWorkoutEndForTest(vm.activeSessionIdForTest)
        #expect(vm.remoteWorkoutEnded == true)
    }

    /// 폰이 지시한 종료도 로컬 종료와 **같은** endWorkout() 을 탄다. 예전에는 수신 경로만
    /// notifyRemote: false 로 최종값 전송을 건너뛰어, 폰에서 끝낸 워크아웃의 세션 레코드가
    /// 비어 있었다 (워크아웃 전체 평균 심박을 아는 쪽은 워치뿐이다).
    @Test @MainActor func remoteWorkoutEndTakesSameEndPathAsLocal() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))
        #expect(vm.currentSession() != nil)

        vm.handleIncomingWorkoutEndForTest(vm.activeSessionIdForTest)

        #expect(vm.currentSession() == nil)
        #expect(vm.remoteWorkoutEnded == true)
    }

    @Test @MainActor func workoutEndAppliedBeforeAnyMatchStarted() {
        // 매치를 한 번도 시작하지 않으면 sessionId가 상대와 동기화되지 않으므로, 어떤 id가 와도 종료를 수용해야 한다.
        let vm = WorkoutSessionViewModel()
        vm.handleIncomingWorkoutEndForTest(UUID())
        #expect(vm.remoteWorkoutEnded == true)
    }

    @Test @MainActor func restartMatchAsMirrorPreservesActiveSessionIdForWorkoutEnd() {
        // mirror가 Rematch를 직접 눌러도 driver의 sessionId를 잃지 않아야 한다 (회귀 방지).
        let vm = WorkoutSessionViewModel()
        let driverSessionId = UUID()
        vm.startMatch(
            options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false),
            sessionId: driverSessionId,
            isRemote: true
        ) // mirror
        vm.finishMatch(result: .win, completedSets: [SetScore(my: 6, your: 4)])
        vm.restartMatch()
        #expect(vm.activeSessionIdForTest == driverSessionId)
        vm.handleIncomingWorkoutEndForTest(driverSessionId)
        #expect(vm.remoteWorkoutEnded == true)
    }

    // MARK: - Save Ack State Reset

    @Test @MainActor func startNewMatchResetsSaveAckState() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))
        vm.saveCurrentMatch()
        vm.handleMatchSaveResultForTest(MatchSaveResultMessage(sessionId: vm.activeSessionId, success: true))
        #expect(vm.saveAckState == .succeeded)

        vm.startNewMatch()
        #expect(vm.saveAckState == .idle)
    }

    @Test @MainActor func restartMatchResetsSaveAckState() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))
        vm.finishMatch(result: .win, completedSets: [SetScore(my: 6, your: 3)])
        vm.saveCurrentMatch()
        vm.handleMatchSaveResultForTest(MatchSaveResultMessage(sessionId: vm.activeSessionId, success: false))
        #expect(vm.saveAckState == .failed)

        vm.restartMatch()
        #expect(vm.saveAckState == .idle)
    }

    @Test @MainActor func staleAckIgnoredWhenSaveAckStateIsIdle() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))
        vm.saveCurrentMatch()
        vm.handleMatchSaveResultForTest(MatchSaveResultMessage(sessionId: vm.activeSessionId, success: true))
        vm.restartMatch() // saveAckState → .idle

        // 이전 경기의 delayed ack가 동일 sessionId로 도착 — 무시해야 한다
        vm.handleMatchSaveResultForTest(MatchSaveResultMessage(sessionId: vm.activeSessionId, success: true))
        #expect(vm.saveAckState == .idle)
    }

    @Test @MainActor func staleTimeoutDoesNotFireAfterStartNewMatch() async throws {
        let vm = WorkoutSessionViewModel(ackTimeoutSeconds: 0.05)
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))
        vm.saveCurrentMatch() // token=1, .pending

        vm.startNewMatch() // saveAckState → .idle, token invalidated
        #expect(vm.saveAckState == .idle)

        try await Task.sleep(nanoseconds: 150_000_000) // 0.15s > 0.05s 타임아웃
        #expect(vm.saveAckState == .idle) // 고아 타임아웃이 .idle을 .failed로 덮으면 안 된다
    }

    // MARK: - Save Outbox

    /// 저장은 보관함을 거친다 — 폰 ACK 가 올 때까지 워치가 기록을 갖고 있어야 다시 보낼 수 있다.
    @Test @MainActor func saveCurrentMatchEnqueuesToOutbox() {
        let spy = OutboxSpy()
        let vm = WorkoutSessionViewModel(saveOutbox: spy)
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))
        vm.finishMatch(result: .win, completedSets: [SetScore(my: 6, your: 3)])

        vm.saveCurrentMatch()

        #expect(spy.enqueued.count == 1)
        #expect(spy.enqueued.first?.matchId == vm.currentSession()?.id)
        #expect(vm.saveAckState == .pending)
    }

    /// 재시도 버튼은 같은 경기를 다시 넣는다 — 보관함이 matchId 로 교체한다.
    @Test @MainActor func retryAfterFailureEnqueuesSameMatchIdAgain() {
        let spy = OutboxSpy()
        let vm = WorkoutSessionViewModel(saveOutbox: spy)
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))
        vm.finishMatch(result: .win, completedSets: [SetScore(my: 6, your: 3)])
        vm.saveCurrentMatch()
        vm.handleMatchSaveResultForTest(MatchSaveResultMessage(sessionId: vm.activeSessionId, success: false))
        #expect(vm.saveAckState == .failed)

        vm.saveCurrentMatch()

        #expect(spy.enqueued.count == 2)
        #expect(spy.enqueued[0].matchId != nil)
        #expect(spy.enqueued[0].matchId == spy.enqueued[1].matchId)
    }

    // MARK: - Save Ack

    @Test @MainActor func saveCurrentMatchStartsPending() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))
        vm.saveCurrentMatch()
        #expect(vm.saveAckState == .pending)
    }

    @Test @MainActor func handleMatchSaveResultSucceeds() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))
        vm.saveCurrentMatch()
        vm.handleMatchSaveResultForTest(MatchSaveResultMessage(sessionId: vm.activeSessionId, success: true))
        #expect(vm.saveAckState == .succeeded)
    }

    @Test @MainActor func handleMatchSaveResultIgnoredForMismatchedSession() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))
        vm.saveCurrentMatch()
        vm.handleMatchSaveResultForTest(MatchSaveResultMessage(sessionId: UUID(), success: true))
        #expect(vm.saveAckState == .pending) // 다른 세션의 ack는 무시
    }

    /// 기록은 큐로 가므로 폰 앱이 꺼져 있으면 ACK 가 늦다 — 실패가 아니라 폰 대기다.
    @Test @MainActor func ackTimeoutShowsWaiting() async throws {
        let vm = WorkoutSessionViewModel(ackTimeoutSeconds: 0.05)
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))
        vm.saveCurrentMatch()
        #expect(vm.saveAckState == .pending)

        try await Task.sleep(nanoseconds: 150_000_000) // 0.15s > 0.05s 타임아웃
        #expect(vm.saveAckState == .waiting)
    }

    @Test @MainActor func lateAckAfterTimeoutShowsSucceeded() async throws {
        let vm = WorkoutSessionViewModel(ackTimeoutSeconds: 0.05)
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))
        vm.saveCurrentMatch()
        try await Task.sleep(nanoseconds: 150_000_000)
        #expect(vm.saveAckState == .waiting)

        vm.handleMatchSaveResultForTest(MatchSaveResultMessage(sessionId: vm.activeSessionId, success: true))
        #expect(vm.saveAckState == .succeeded)
    }

    @Test @MainActor func failureAckShowsFailed() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))
        vm.saveCurrentMatch()
        vm.handleMatchSaveResultForTest(MatchSaveResultMessage(sessionId: vm.activeSessionId, success: false))
        #expect(vm.saveAckState == .failed)
    }

    @Test @MainActor func retryAfterTimeoutIgnoresStaleTimeout() async throws {
        let vm = WorkoutSessionViewModel(ackTimeoutSeconds: 0.05)
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))

        vm.saveCurrentMatch() // 시도 1
        try await Task.sleep(nanoseconds: 70_000_000) // 시도 1의 타임아웃 발동 (0.05s 경과)
        #expect(vm.saveAckState == .waiting)

        vm.saveCurrentMatch() // 시도 2 (재시도) — pending으로 전환
        #expect(vm.saveAckState == .pending)
        vm.handleMatchSaveResultForTest(MatchSaveResultMessage(sessionId: vm.activeSessionId, success: true))
        #expect(vm.saveAckState == .succeeded)

        // 시도 1의 지연된 타임아웃 클로저가 혹시 아직 안 끝났더라도, 토큰이 달라 succeeded를 덮어쓰지 않아야 한다.
        try await Task.sleep(nanoseconds: 70_000_000)
        #expect(vm.saveAckState == .succeeded)
    }

    // MARK: - Pause 명령 수신

    /// 자기 세션의 명령이면 적용한다.
    @Test @MainActor func pauseCommandAppliedWhenSessionMatches() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))

        let applied = vm.handleIncomingPauseCommandForTest(
            WorkoutPauseMessage(sessionId: vm.activeSessionIdForTest, shouldPause: true)
        )

        #expect(applied == true)
    }

    /// 재개 명령도 같은 경로로 적용된다.
    @Test @MainActor func resumeCommandAppliedWhenSessionMatches() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))

        let applied = vm.handleIncomingPauseCommandForTest(
            WorkoutPauseMessage(sessionId: vm.activeSessionIdForTest, shouldPause: false)
        )

        #expect(applied == true)
    }

    /// 다른 세션의 pause 명령은 무시한다 (죽은 세션·경합 방지).
    @Test @MainActor func pauseCommandIgnoredWhenSessionIdMismatch() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))

        let applied = vm.handleIncomingPauseCommandForTest(
            WorkoutPauseMessage(sessionId: UUID(), shouldPause: true)
        )

        #expect(applied == false)
    }

    /// mirror는 진행 중인 매치를 끝낼 권한이 없다. 로컬로 리셋해버리면 driver는 계속 경기 중인데
    /// mirror만 모드선택으로 빠져 두 기기가 어긋난다 (sendMatchReset은 isDriver 가드에 막혀 나가지도 않는다).
    @Test @MainActor func mirrorCannotResetPlayingMatchLocally() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false), isRemote: true) // mirror
        vm.startNewMatch()
        guard case .playing = vm.phase else {
            Issue.record("mirror의 로컬 리셋은 무시되고 playing이 유지되어야 함")
            return
        }
    }

    /// 위 가드가 driver의 정상 리셋까지 막으면 안 된다.
    @Test @MainActor func driverCanResetPlayingMatchLocally() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false)) // driver
        vm.startNewMatch()
        guard case .modeSelection = vm.phase else {
            Issue.record("driver는 진행 중인 매치를 끝낼 수 있어야 함")
            return
        }
    }

    /// driver가 보낸 matchReset 수신 경로(notifyRemote: false)는 mirror에도 그대로 적용되어야 한다.
    @Test @MainActor func mirrorAppliesIncomingMatchReset() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false), isRemote: true) // mirror
        vm.startNewMatch(notifyRemote: false) // handleIncomingMatchReset이 타는 경로
        guard case .modeSelection = vm.phase else {
            Issue.record("driver의 matchReset을 받으면 mirror도 모드선택으로 돌아가야 함")
            return
        }
    }

    /// 종료된 매치의 결과 화면은 mirror도 스스로 닫을 수 있다 — 진행 중인 매치가 아니라 어긋날 상태가 없다.
    /// (가드를 .playing으로 한정한 이유. 여기까지 막으면 mirror가 결과 화면에 갇힌다.)
    @Test @MainActor func mirrorCanLeaveFinishedResultScreen() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false), isRemote: true) // mirror
        vm.finishMatch(result: .win, completedSets: [SetScore(my: 6, your: 4)])
        vm.startNewMatch()
        guard case .modeSelection = vm.phase else {
            Issue.record("mirror도 결과 화면에서는 빠져나올 수 있어야 함")
            return
        }
    }

    // MARK: - 워크아웃 id 유지 + matchId

    /// 스펙 1-4 재현: 폰이 driver로 1경기를 진행한 뒤 워치에서 2경기를 시작하면,
    /// 워치가 폰에서 채택한 워크아웃 id를 버리고 자기 것으로 되돌아갔다.
    /// 이 id는 Summary의 워크아웃 그룹핑 키라 갈리면 누적 지표가 과대 집계된다.
    @Test @MainActor func startMatchAfterRemoteDrivenMatchKeepsActiveSessionId() {
        let vm = WorkoutSessionViewModel()
        let phoneSessionId = UUID()
        let options = MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false)

        vm.startMatch(options: options, sessionId: phoneSessionId, isRemote: true)
        #expect(vm.activeSessionIdForTest == phoneSessionId)

        vm.startNewMatch(notifyRemote: false)
        vm.startMatch(options: options)

        #expect(vm.activeSessionIdForTest == phoneSessionId)
    }

    @Test @MainActor func startNewMatchIssuesNewMatchId() {
        let vm = WorkoutSessionViewModel()
        let options = MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false)

        vm.startMatch(options: options)
        let first = vm.currentSession()?.id

        vm.startNewMatch(notifyRemote: false)
        vm.startMatch(options: options)
        let second = vm.currentSession()?.id

        #expect(first != nil)
        #expect(second != nil)
        #expect(first != second)
    }

    @Test @MainActor func restartMatchIssuesNewMatchIdButKeepsSessionId() {
        let vm = WorkoutSessionViewModel()
        let options = MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false)

        vm.startMatch(options: options)
        let firstMatchId = vm.currentSession()?.id
        let sessionId = vm.activeSessionIdForTest
        vm.finishMatch(result: .win, completedSets: [SetScore(my: 6, your: 4)])

        vm.restartMatch()

        #expect(vm.currentSession()?.id != firstMatchId)
        #expect(vm.activeSessionIdForTest == sessionId)
    }

    @Test @MainActor func startMatchAdoptsRemoteMatchId() {
        let vm = WorkoutSessionViewModel()
        let remoteMatchId = UUID()

        vm.startMatch(
            options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false),
            sessionId: UUID(),
            matchId: remoteMatchId,
            isRemote: true
        )

        #expect(vm.currentSession()?.id == remoteMatchId)
    }

    /// 최종 리뷰 Finding 2 재현: race 가드가 activeSessionId가 아니라 workoutSessionId와 비교하고 있었다.
    /// 상대 id를 채택한 뒤에는 두 기기가 같은 activeSessionId를 주고받는데, 가드는 이 기기의
    /// 최초(전송된 적 없는) workoutSessionId와 비교해 임의로 판정 → 양쪽 다 driver로 남는 split-brain.
    /// 같은 워크아웃의 새 경기 시작 메시지는 레이스 대상이 아니라 항상 수용해야 한다.
    @Test @MainActor func acceptsNewMatchFromPeerInSameAdoptedWorkout() throws {
        let vm = WorkoutSessionViewModel()
        let options = MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false)
        // 랜덤 UUID는 항상 이 값보다 작다 → 수정 전 가드라면 반드시 거절되는 조건.
        let peerSessionId = try #require(UUID(uuidString: "FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF"))

        // 1) 상대(peer)의 워크아웃 id를 채택한다 → activeSessionId != workoutSessionId
        vm.startMatch(options: options, sessionId: peerSessionId, isRemote: true)
        // 2) 이 기기가 다음 경기의 driver가 된다 (워크아웃 id는 채택한 값 유지)
        vm.startNewMatch(notifyRemote: false)
        vm.startMatch(options: options)
        #expect(vm.isDriver)
        #expect(vm.activeSessionIdForTest == peerSessionId)
        #expect(vm.activeSessionIdForTest != vm.workoutSessionId)

        // 3) 같은 워크아웃 안에서 상대가 다음 경기를 시작한다
        let peerMatchId = UUID()
        vm.applyIncomingSessionStartForTest(SessionStartMessage(
            sessionId: peerSessionId,
            matchId: peerMatchId,
            options: MatchOptions(mode: .bestOfThree, noAdRule: false, noTieRule: false),
            workoutStartDate: Date()
        ))

        #expect(vm.currentSession()?.id == peerMatchId) // 거절되지 않고 수용
        #expect(vm.scoreVM.options.mode == .bestOfThree)
        #expect(!vm.isDriver) // 한쪽이 mirror로 양보 → split-brain 아님
        #expect(vm.activeSessionIdForTest == peerSessionId)
    }

    @Test @MainActor func matchEndMessageCarriesMatchIntervalAndCumulativeMetrics() {
        let vm = WorkoutSessionViewModel()
        vm.healthKit.setCollectionStateForTesting(.collecting)
        vm.healthKit.setLiveMetricsForTesting(calories: 350, basalCalories: 70, elapsedSeconds: 600)
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))

        vm.healthKit.setLiveMetricsForTesting(calories: 600, basalCalories: 130, elapsedSeconds: 1500)
        vm.finishMatch(result: .win, completedSets: [SetScore(my: 6, your: 4)])

        guard let session = vm.currentSession() else {
            Issue.record("currentSession이 없음")
            return
        }
        #expect(session.elapsedAtStart == 600)
        #expect(session.elapsedAtEnd == 1500)
        #expect(session.kcalAtEnd == 600)
        #expect(session.totalKcalAtEnd == 730)
    }

    // MARK: - Haptics

    private var oneSet: MatchOptions {
        MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false)
    }

    @Test @MainActor func saveAckSuccessPlaysSaveSucceeded() {
        let spy = HapticsSpy()
        let vm = WorkoutSessionViewModel(haptics: spy)
        vm.startMatch(options: oneSet)
        vm.saveCurrentMatch()

        vm.handleMatchSaveResultForTest(MatchSaveResultMessage(sessionId: vm.activeSessionId, success: true))

        #expect(spy.played.last == .saveSucceeded)
    }

    @Test @MainActor func saveAckFailurePlaysSaveFailed() {
        let spy = HapticsSpy()
        let vm = WorkoutSessionViewModel(haptics: spy)
        vm.startMatch(options: oneSet)
        vm.saveCurrentMatch()

        vm.handleMatchSaveResultForTest(MatchSaveResultMessage(sessionId: vm.activeSessionId, success: false))

        #expect(spy.played.last == .saveFailed)
    }

    /// 타임아웃은 실패가 아니다 — 기록은 큐에 있고 늦은 ACK 가 성공으로 바꾼다. 실패 촉각을 울리지 않는다.
    @Test @MainActor func saveAckTimeoutDoesNotPlaySaveFailed() async throws {
        let spy = HapticsSpy()
        let vm = WorkoutSessionViewModel(ackTimeoutSeconds: 0.05, haptics: spy)
        vm.startMatch(options: oneSet)
        vm.saveCurrentMatch()

        try await Task.sleep(nanoseconds: 150_000_000)

        #expect(!spy.played.contains(.saveFailed))
    }

    @Test @MainActor func mismatchedSaveAckStaysSilent() {
        let spy = HapticsSpy()
        let vm = WorkoutSessionViewModel(haptics: spy)
        vm.startMatch(options: oneSet)
        vm.saveCurrentMatch()

        vm.handleMatchSaveResultForTest(MatchSaveResultMessage(sessionId: UUID(), success: true))

        #expect(!spy.played.contains(.saveSucceeded))
    }

    @Test @MainActor func remotePauseAndResumeCommandsPlayStopAndStart() {
        let spy = HapticsSpy()
        let vm = WorkoutSessionViewModel(haptics: spy)
        vm.startMatch(options: oneSet)

        _ = vm.handleIncomingPauseCommandForTest(
            WorkoutPauseMessage(sessionId: vm.activeSessionId, shouldPause: true)
        )
        _ = vm.handleIncomingPauseCommandForTest(
            WorkoutPauseMessage(sessionId: vm.activeSessionId, shouldPause: false)
        )

        #expect(Array(spy.played.suffix(2)) == [.paused, .resumed])
    }

    @Test @MainActor func mismatchedPauseCommandStaysSilent() {
        let spy = HapticsSpy()
        let vm = WorkoutSessionViewModel(haptics: spy)
        vm.startMatch(options: oneSet)

        _ = vm.handleIncomingPauseCommandForTest(WorkoutPauseMessage(sessionId: UUID(), shouldPause: true))

        #expect(!spy.played.contains(.paused))
    }

    // MARK: - Crash reporting

    /// 브레드크럼을 뺀 non-fatal 기록만.
    private func nonFatals(_ spy: CrashReportingSpy) -> [(domain: String, code: Int, context: [String: String])] {
        spy.calls.compactMap { call in
            if case let .record(domain, code, context) = call { return (domain, code, context) }
            return nil
        }
    }

    @Test @MainActor func saveAckTimeoutIsRecordedAsNonFatal() async throws {
        let spy = CrashReportingSpy()
        let vm = WorkoutSessionViewModel(ackTimeoutSeconds: 0.05, crashReporter: spy)
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))
        vm.saveCurrentMatch()

        try await Task.sleep(nanoseconds: 150_000_000) // 0.15s > 0.05s 타임아웃

        let recorded = nonFatals(spy)
        #expect(recorded.count == 1)
        #expect(recorded.first?.domain == "Ralli.Save")
        #expect(recorded.first?.code == 3)
        #expect(recorded.first?.context["sessionId"] == vm.activeSessionId.uuidString)
    }

    @Test @MainActor func successfulAckIsNotRecordedAsNonFatal() async throws {
        let spy = CrashReportingSpy()
        let vm = WorkoutSessionViewModel(ackTimeoutSeconds: 0.05, crashReporter: spy)
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))
        vm.saveCurrentMatch()
        vm.handleMatchSaveResultForTest(MatchSaveResultMessage(sessionId: vm.activeSessionId, success: true))

        try await Task.sleep(nanoseconds: 150_000_000) // 낡은 타임아웃이 뒤늦게 돌아도

        #expect(nonFatals(spy).isEmpty)
    }

    @Test @MainActor func staleTimeoutIsNotRecordedAfterStartNewMatch() async throws {
        let spy = CrashReportingSpy()
        let vm = WorkoutSessionViewModel(ackTimeoutSeconds: 0.05, crashReporter: spy)
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))
        vm.saveCurrentMatch()
        vm.startNewMatch() // 토큰이 무효화된다 — 저장 실패가 아니라 사용자가 넘어간 것

        try await Task.sleep(nanoseconds: 150_000_000)

        #expect(nonFatals(spy).isEmpty)
    }

    @Test @MainActor func matchLifecycleLeavesBreadcrumbs() {
        let spy = CrashReportingSpy()
        let vm = WorkoutSessionViewModel(crashReporter: spy)
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))
        vm.finishMatch(result: .win, completedSets: [SetScore(my: 6, your: 4)])
        vm.saveCurrentMatch()

        #expect(spy.calls == [.log("match started"), .log("match finished"), .log("save attempted")])
    }

    // MARK: - elapsedDisplay (Task 4b — 표시·폰 앵커·저장이 같은 기준을 쓴다)

    @Test @MainActor func snapshot_usesElapsedDisplayWhenAvailable() {
        let vm = WorkoutSessionViewModel()
        vm.healthKit.setLiveMetricsForTesting(elapsedSeconds: 7) // 틱 — 쓰이면 안 된다
        vm.healthKit.setElapsedDisplayForTesting(WorkoutElapsedDisplay(
            referenceDate: Date(timeIntervalSince1970: 0),
            pausedAt: Date(timeIntervalSince1970: 100)
        ))

        vm.broadcastMetrics()

        #expect(vm.lastMetrics?.elapsedSeconds == 100)
    }

    @Test @MainActor func snapshot_fallsBackToTickWhenDisplayNil() {
        let vm = WorkoutSessionViewModel()
        vm.healthKit.setLiveMetricsForTesting(elapsedSeconds: 7)

        vm.broadcastMetrics()

        #expect(vm.lastMetrics?.elapsedSeconds == 7)
    }

    @Test @MainActor func startMatch_elapsedAtStart_usesDisplay() {
        let vm = WorkoutSessionViewModel()
        vm.healthKit.setLiveMetricsForTesting(elapsedSeconds: 7)
        vm.healthKit.setElapsedDisplayForTesting(WorkoutElapsedDisplay(
            referenceDate: Date(timeIntervalSince1970: 0),
            pausedAt: Date(timeIntervalSince1970: 300)
        ))

        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))

        #expect(vm.currentSession()?.elapsedAtStart == 300)
    }

    @Test @MainActor func finishMatch_elapsedAtEnd_usesDisplay() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false))
        vm.healthKit.setLiveMetricsForTesting(elapsedSeconds: 7)
        vm.healthKit.setElapsedDisplayForTesting(WorkoutElapsedDisplay(
            referenceDate: Date(timeIntervalSince1970: 0),
            pausedAt: Date(timeIntervalSince1970: 500)
        ))

        vm.finishMatch(result: .win, completedSets: [SetScore(my: 6, your: 3)])

        #expect(vm.currentSession()?.elapsedAtEnd == 500)
    }

    // MARK: - 운동 기록이 꺼진 경기

    @MainActor private func makeRecordingVM(_ fake: FakeRecordingAccess) throws -> WorkoutSessionViewModel {
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        return WorkoutSessionViewModel(
            healthKit: fake.healthKit,
            recording: WorkoutRecording(healthKit: fake.healthKit, access: fake.access,
                                        noticeStore: RecordingOffNoticeStore(defaults: defaults))
        )
    }

    /// 폰에서 시작한 경기는 워치 첫 화면을 건너뛴다. 권한 창이 끝나기 전에 경기가 먼저 시작돼도 안내가 나와야 한다.
    @Test(arguments: [true, false])
    @MainActor func recordingOffIsAnnouncedAndScoreStillCounts(isRemote: Bool) async throws {
        let vm = try makeRecordingVM(FakeRecordingAccess(isAuthorized: false, outcome: .fails))
        vm.startWorkout()
        vm.startMatch(options: oneSet, sessionId: UUID(), isRemote: isRemote)
        try await Task.sleep(for: .milliseconds(80))

        #expect(vm.recordingState == .permissionOff)
        #expect(vm.recordingNotice == .permissionOff)
        guard case .playing = vm.phase else {
            Issue.record("권한이 없어도 경기는 진행되어야 함")
            return
        }
    }

    @Test @MainActor func scoreOnlyMatchHasTimeAndNoCalories() async throws {
        let fake = FakeRecordingAccess(isAuthorized: false, outcome: .fails)
        let vm = try makeRecordingVM(fake)
        vm.startWorkout()
        try await Task.sleep(for: .milliseconds(80))
        vm.startMatch(options: oneSet)
        let reference = Date().addingTimeInterval(-600.5)
        fake.healthKit.setElapsedDisplayForTesting(WorkoutElapsedDisplay(referenceDate: reference))

        vm.finishMatch(result: .win, completedSets: [SetScore(my: 6, your: 3)])

        let session = try #require(vm.currentSession())
        #expect((600 ... Int(Date().timeIntervalSince(reference))).contains(session.elapsedAtEnd ?? 0))
        #expect(session.kcalAtEnd == nil)
        #expect(session.totalKcalAtEnd == nil)
        #expect(MatchEndMessage(session: session).calories == nil)
    }

    @Test @MainActor func recordedMatchWithZeroCaloriesKeepsZero() async throws {
        let vm = try makeRecordingVM(FakeRecordingAccess())
        vm.startWorkout()
        try await Task.sleep(for: .milliseconds(80))
        vm.startMatch(options: oneSet)
        vm.finishMatch(result: .win, completedSets: [SetScore(my: 6, your: 3)])
        #expect(vm.currentSession()?.kcalAtEnd == 0)
    }

    /// 앞 경기를 쟀더라도 기록이 멈춘 뒤에 시작한 경기는 점수만 센 경기다. 0 이 아니라 비어 있어야 한다.
    @Test @MainActor func matchStartedAfterInterruptionHasNoCalories() async throws {
        let fake = FakeRecordingAccess()
        let vm = try makeRecordingVM(fake)
        vm.startWorkout()
        try await Task.sleep(for: .milliseconds(80))
        vm.startMatch(options: oneSet)
        fake.healthKit.setLiveMetricsForTesting(calories: 30)
        fake.healthKit.setCollectionStateForTesting(.interrupted)
        try await Task.sleep(for: .milliseconds(80))
        vm.finishMatch(result: .win, completedSets: [SetScore(my: 6, your: 3)])
        #expect(vm.currentSession()?.kcalAtEnd == 30)

        vm.startMatch(options: oneSet)
        vm.finishMatch(result: .win, completedSets: [SetScore(my: 6, your: 3)])
        #expect(vm.currentSession()?.kcalAtEnd == nil)

        vm.startMatch(options: oneSet)
        vm.recording.retry()
        try await Task.sleep(for: .milliseconds(80))
        vm.finishMatch(result: .win, completedSets: [SetScore(my: 6, your: 3)])
        #expect(vm.currentSession()?.kcalAtEnd == 30)
    }

    /// 다른 운동에 밀려 멈췄다고 알린 뒤에도 워치가 값을 계속 주는 때가 있다. 실제로 늘었으면 버리지 않는다.
    @Test @MainActor func matchAfterInterruptionKeepsCaloriesThatKeepComing() async throws {
        let fake = FakeRecordingAccess()
        let vm = try makeRecordingVM(fake)
        vm.startWorkout()
        try await Task.sleep(for: .milliseconds(80))
        fake.healthKit.setLiveMetricsForTesting(calories: 30)
        fake.healthKit.setCollectionStateForTesting(.interrupted)
        try await Task.sleep(for: .milliseconds(80))

        vm.startMatch(options: oneSet)
        fake.healthKit.setLiveMetricsForTesting(calories: 42)
        vm.finishMatch(result: .win, completedSets: [SetScore(my: 6, your: 3)])
        #expect(vm.currentSession()?.kcalAtEnd == 42)
    }

    /// 경기 사이에 권한을 끄면 수집 상태는 그대로여도 재지 못한다.
    @Test @MainActor func matchStartedAfterPermissionTurnedOffHasNoCalories() async throws {
        let fake = FakeRecordingAccess()
        let vm = try makeRecordingVM(fake)
        vm.startWorkout()
        try await Task.sleep(for: .milliseconds(80))
        vm.startMatch(options: oneSet)
        fake.healthKit.setLiveMetricsForTesting(calories: 30)
        vm.finishMatch(result: .win, completedSets: [SetScore(my: 6, your: 3)])
        #expect(vm.currentSession()?.kcalAtEnd == 30)

        fake.isAuthorized = false
        vm.recording.appBecameActive()
        try await Task.sleep(for: .milliseconds(80))
        #expect(vm.recordingState == .permissionOff)

        vm.startMatch(options: oneSet)
        vm.finishMatch(result: .win, completedSets: [SetScore(my: 6, your: 3)])
        #expect(vm.currentSession()?.kcalAtEnd == nil)
    }

    /// 멈췄다는 알림은 연결이 끊긴 사이에 사라진다. 연결이 돌아오면 다시 알려야 폰이 그 뒤의 경기를 비워 둔다.
    @Test @MainActor func reconnectingAnnouncesInterruptionAgain() async throws {
        let fake = FakeRecordingAccess()
        let vm = try makeRecordingVM(fake)
        vm.startWorkout()
        try await Task.sleep(for: .milliseconds(80))
        fake.healthKit.setCollectionStateForTesting(.interrupted)
        try await Task.sleep(for: .milliseconds(80))
        fake.healthKit.setLiveMetricsForTesting(calories: 42)
        #expect(vm.lastMetrics?.activeCalories == 0)

        MatchConnectivity.shared.isWatchReachable = true
        defer { MatchConnectivity.shared.isWatchReachable = false }
        try await Task.sleep(for: .milliseconds(80))
        #expect(vm.lastMetrics?.activeCalories == 42)
    }

    /// 폰이 받는 메시지에 쟀는지가 실제로 실려야 폰에서 입력한 경기도 0 이 아니라 비어 있다.
    @Test @MainActor func metricsMessageTellsPhoneWhetherItMeasured() async throws {
        let off = try makeRecordingVM(FakeRecordingAccess(isAuthorized: false, outcome: .fails))
        off.startWorkout()
        try await Task.sleep(for: .milliseconds(80))
        #expect(!off.makeMetricsMessage().isMeasured)
        #expect(!off.makeMetricsMessage().isMeasuring)

        let fake = FakeRecordingAccess()
        let on = try makeRecordingVM(fake)
        on.startWorkout()
        try await Task.sleep(for: .milliseconds(80))
        #expect(on.makeMetricsMessage().isMeasuring)
        fake.healthKit.setCollectionStateForTesting(.interrupted)
        try await Task.sleep(for: .milliseconds(80))
        #expect(on.makeMetricsMessage().isMeasured)
        #expect(!on.makeMetricsMessage().isMeasuring)
    }

    /// 시작에 실패한 뒤 폰에서 새 경기를 시작하면 운동도 다시 시도한다. 잘 돌고 있는 운동은 건드리지 않는다.
    @Test @MainActor func newMatchFromPhoneRetriesFailedWorkout() async throws {
        let fake = FakeRecordingAccess(outcome: .fails)
        let vm = try makeRecordingVM(fake)
        let sid = UUID()
        vm.applyIncomingSessionStartForTest(SessionStartMessage(sessionId: sid, options: oneSet))
        try await Task.sleep(for: .milliseconds(80))
        #expect(vm.recordingState == .startFailed)

        fake.outcome = .collects
        vm.applyIncomingSessionStartForTest(SessionStartMessage(sessionId: sid, options: oneSet))
        try await Task.sleep(for: .milliseconds(80))
        #expect(fake.startCount == 2)
        #expect(vm.recordingState == .recording)
        #expect(vm.recordingNotice == nil)

        vm.applyIncomingSessionStartForTest(SessionStartMessage(sessionId: sid, options: oneSet))
        try await Task.sleep(for: .milliseconds(80))
        #expect(fake.startCount == 2)
    }

    /// 다시 연결되면 폰이 같은 경기의 시작을 또 보낸다. 손목을 들 때마다 다시 시도하고 안내로 점수를 가리면 안 된다.
    @Test @MainActor func reconnectingDoesNotRetryFailedWorkout() async throws {
        let fake = FakeRecordingAccess(outcome: .fails)
        let vm = try makeRecordingVM(fake)
        let start = SessionStartMessage(sessionId: UUID(), matchId: UUID(), options: oneSet)
        vm.applyIncomingSessionStartForTest(start)
        try await Task.sleep(for: .milliseconds(80))
        #expect(vm.recordingState == .startFailed)

        vm.applyIncomingSessionStartForTest(start)
        try await Task.sleep(for: .milliseconds(80))
        #expect(fake.startCount == 1)
    }

    /// "점수만 세기"를 고른 뒤에는 폰에서 새 경기를 시작해도 저절로 다시 시도하지 않는다.
    @Test @MainActor func newMatchDoesNotRetryAfterChoosingScoreOnly() async throws {
        let fake = FakeRecordingAccess(outcome: .fails)
        let vm = try makeRecordingVM(fake)
        let sid = UUID()
        vm.applyIncomingSessionStartForTest(SessionStartMessage(sessionId: sid, matchId: UUID(), options: oneSet))
        try await Task.sleep(for: .milliseconds(80))
        #expect(vm.recordingNotice == .startFailed)
        vm.recording.dismissNotice()

        vm.applyIncomingSessionStartForTest(SessionStartMessage(sessionId: sid, matchId: UUID(), options: oneSet))
        try await Task.sleep(for: .milliseconds(80))
        #expect(fake.startCount == 1)
        #expect(vm.recordingNotice == nil)
        #expect(vm.recordingState == .startFailed)
    }

    /// 경기 중에 권한을 켜고 돌아와도 점수와 경기 시간은 이어진다.
    @Test @MainActor func turningOnMidMatchKeepsScoreAndMatchTime() async throws {
        let fake = FakeRecordingAccess(isAuthorized: false, outcome: .fails)
        let vm = try makeRecordingVM(fake)
        vm.startWorkout()
        try await Task.sleep(for: .milliseconds(80))
        vm.startMatch(options: oneSet)
        vm.scoreVM.addPoint(.me)
        let reference = Date().addingTimeInterval(-600.5)
        fake.healthKit.setElapsedDisplayForTesting(WorkoutElapsedDisplay(referenceDate: reference))

        fake.isAuthorized = true
        fake.outcome = .collects
        vm.recording.appBecameActive()
        try await Task.sleep(for: .milliseconds(80))
        fake.healthKit.setLiveMetricsForTesting(calories: 30)
        #expect(vm.scoreVM.score.myScore == 15)
        vm.finishMatch(result: .win, completedSets: [SetScore(my: 6, your: 3)])

        let session = try #require(vm.currentSession())
        #expect((600 ... Int(Date().timeIntervalSince(reference))).contains(session.elapsedAtEnd ?? 0))
        #expect(session.kcalAtEnd == 30)
    }

    @Test @MainActor func beforeFirstPointFollowsTheScoreOnBothSides() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: oneSet, isRemote: true)
        #expect(vm.scoreVM.isBeforeFirstPoint)
        vm.applyIncomingScoreStateForTest(ScoreState(
            myScore: 15, yourScore: 0, myGameScore: 0, yourGameScore: 0,
            mySetScore: 0, yourSetScore: 0, completedSets: [], isTieBreak: false
        ))
        #expect(!vm.scoreVM.isBeforeFirstPoint)
    }
}

@MainActor final class OutboxSpy: MatchSaveEnqueuing {
    private(set) var enqueued: [MatchEndMessage] = []

    func enqueue(_ message: MatchEndMessage) {
        enqueued.append(message)
    }
}
