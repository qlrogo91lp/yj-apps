import Combine
import Foundation
import MonitoringCore
import WorkoutCore

@MainActor
class WorkoutSessionViewModel: ObservableObject {
    @Published var phase: MatchPhase = .modeSelection
    @Published var elapsedSeconds: Int = 0
    @Published var metrics: WorkoutMetrics = .init()
    @Published var watchConnected: Bool = false
    @Published var isPaused: Bool = false
    @Published var remoteWorkoutEnded: Bool = false

    private var startedAt: Date?
    private var anchor: WorkoutMetricsMessage?
    /// 이 경기 동안 워치가 한 번이라도 쟀는지. 워치 소식을 하나도 못 받으면 true 로 둔다.
    private var isMatchMeasured = true
    private var sessionId: UUID = .init()
    private var hasSyncedSession = false
    private var _currentSession: MatchSession?
    let scoreVM = ScoreViewModel()
    private var timer: Timer?
    private var cancellables = Set<AnyCancellable>()
    private let connectivity = MatchConnectivity.shared
    private let liveActivity: LiveActivityControlling
    private let crashReporter: CrashReporting
    private let matchStore: MatchUpserting
    private let sendMatchEnd: (MatchEndMessage) -> Void
    private(set) var isDriver = false

    /// 워치가 reachable하다는 것만으로는 pause 명령을 받아줄 워크아웃이 있다는 보장이 없다 —
    /// 워치로부터 앵커를 한 번이라도 받았어야(즉 실제로 브로드캐스트 중인 워크아웃이 있어야) 가용하다고 본다.
    var isPauseAvailable: Bool {
        watchConnected && anchor != nil
    }

    init(liveActivity: LiveActivityControlling = LiveActivityService.shared,
         crashReporter: CrashReporting = AppCrashReporter.current,
         matchStore: MatchUpserting = MatchPersistenceService.shared,
         sendMatchEnd: @escaping (MatchEndMessage) -> Void = { MatchConnectivity.shared.sendMatchEnd($0) })
    {
        self.liveActivity = liveActivity
        self.crashReporter = crashReporter
        self.matchStore = matchStore
        self.sendMatchEnd = sendMatchEnd
        setupScoreSync()
        setupConnectivityBindings()
    }

    private func setupScoreSync() {
        connectivity.$isWatchReachable
            .filter(\.self)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, isDriver, case let .playing(options) = phase else { return }
                connectivity.sendSessionStart(SessionStartMessage(
                    sessionId: sessionId,
                    matchId: _currentSession?.id,
                    options: options,
                    workoutStartDate: startedAt ?? Date()
                ))
                connectivity.sendScoreState(scoreVM.makeScoreState())
            }
            .store(in: &cancellables)

        scoreVM.onStateChanged = { [weak self] in
            guard let self else { return }
            let state = scoreVM.makeScoreState()
            liveActivity.update(from: state, score: scoreVM.score)
            guard isDriver else { return }
            connectivity.sendScoreState(state)
        }

        connectivity.$receivedScoreState
            .compactMap(\.self)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in self?.handleIncomingScoreState(state) }
            .store(in: &cancellables)
    }

    private func setupConnectivityBindings() {
        connectivity.$isWatchReachable
            .receive(on: DispatchQueue.main)
            .assign(to: &$watchConnected)

        // 알려진 좁은 레이스: WorkoutMetricsMessage에는 세션 식별자가 없다. 워크아웃 경계 전환
        // (endSession()으로 이전 워크아웃이 완전히 끝난 뒤, 이어서 startSession()으로 새 워크아웃이
        // 시작되는 사이) — 이전(방금 끝난) 워크아웃에서 이미 인플라이트였던 메시지가
        // .receive(on: .main) 홉을 거쳐 두 리셋 이후에 도착하면 새 워크아웃의 anchor가 잠깐 이전
        // 워크아웃 값으로 덮어써질 수 있다 — elapsedSeconds가 그 이전 워크아웃의 경과시간(분 단위일 수도
        // 있음, 상한 없음)으로 튈 수 있다. 새 워치 브로드캐스트(주기 ~5s, metricsThrottle)가 도착하면
        // 즉시 올바른 anchor로 덮어써지므로 자가 치유되며, 지금까지 관측된 영향은 없다. 메시지에 세션
        // 식별자를 실어 이 메시지가 어느 세션 소속인지 판별하는 근본 수정은 WorkoutMetricsMessage
        // 와이어 포맷 변경(ralli-kit, 별도 태스크)이 필요해 이 태스크 범위 밖이다.
        // 같은 근본 원인(세션 식별자 부재)이 isPauseAvailable에도 좁게 걸쳐 있다: 워치 워크아웃이
        // 실행 중이지만 세션 동기화 전이면 pause 명령이 워치의 세션 가드에 막힌다 — 이 역시 별도 범위.
        // (2026-08-06 코드리뷰 finding, 문서화로 수용)
        connectivity.$receivedMetrics
            .compactMap(\.self)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] received in self?.applyIncomingMetrics(received) }
            .store(in: &cancellables)

        setupMatchLifecycleBindings()
    }

    private func setupMatchLifecycleBindings() {
        connectivity.$receivedSessionStart
            .compactMap(\.self)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] msg in self?.handleIncomingSessionStart(msg) }
            .store(in: &cancellables)

        connectivity.$receivedMatchEnd
            .compactMap(\.self)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] msg in _ = self?.handleIncomingMatchEnd(msg) }
            .store(in: &cancellables)

        connectivity.$receivedSessionResult
            .compactMap(\.self)
            .sink { [weak self] message in
                guard let self, hasSyncedSession, sessionId == message.sessionId else { return }
                finishRemoteWorkout()
            }
            .store(in: &cancellables)

        connectivity.$receivedWorkoutEnd
            .compactMap(\.self)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] message in self?.handleIncomingWorkoutEnd(message) }
            .store(in: &cancellables)

        connectivity.$receivedMatchReset
            .compactMap(\.self)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] id in self?.handleIncomingMatchReset(id) }
            .store(in: &cancellables)
    }

    private func handleIncomingMatchReset(_ id: UUID) {
        guard !isDriver else { return }
        if hasSyncedSession, id != sessionId { return }
        connectivity.receivedMatchReset = nil
        startNewMatch(notifyRemote: false)
    }

    private func handleIncomingWorkoutEnd(_ message: WorkoutEndMessage) {
        if hasSyncedSession {
            guard message.sessionId == sessionId else { return }
        } else if let startedAt, let endedAt = message.endedAt, endedAt < startedAt {
            // ID를 교환하기 전이라도 새 운동을 열기 전에 끝난 워크아웃은 구별할 수 있다.
            return
        }
        connectivity.receivedWorkoutEnd = nil
        finishRemoteWorkout()
    }

    private func finishRemoteWorkout() {
        guard !remoteWorkoutEnded else { return }
        // 레코드 저장은 WorkoutSessionRecorder 가 별도 채널로 맡는다 — 이 화면이 떠 있지 않은
        // 워크아웃(경기 없이 운동만 한 경우)도 기록이 남아야 하기 때문이다.
        endSession(notifyRemote: false)
        remoteWorkoutEnded = true
    }

    deinit { timer?.invalidate() }

    func startSession(startDate: Date = Date()) {
        startedAt = startDate
        anchor = nil
        startTimer()
    }

    /// 폰에는 워크아웃 세션이 없다 — 워치에 명령만 보낸다.
    /// isPaused는 워치가 보낸 앵커(ack)로만 바뀐다. 명령을 모르는 구버전 워치면 아무 일도 안 일어난다.
    func requestPause() {
        connectivity.sendPauseCommand(sessionId: sessionId, shouldPause: true)
    }

    func requestResume() {
        connectivity.sendPauseCommand(sessionId: sessionId, shouldPause: false)
    }

    func startMatch(options: MatchOptions, sessionId: UUID? = nil, matchId: UUID? = nil, isRemote: Bool = false) {
        if isRemote, connectivity.hasEnded(sessionId ?? self.sessionId) {
            finishRemoteWorkout()
            return
        }
        crashReporter.log("match started")
        isDriver = !isRemote
        hasSyncedSession = true
        // 원격 채택 시 자기 sessionId를 상대 것으로 맞춘다. 안 그러면 workoutEnd·matchReset
        // 같은 sessionId 가드가 걸린 신호를 init UUID와 불일치로 모두 무시해버린다.
        if let sessionId { self.sessionId = sessionId }
        let mid = matchId ?? UUID()
        _currentSession = MatchSession(
            id: mid,
            workoutSessionId: self.sessionId,
            options: options,
            // 워크아웃 시작 시각(self.startedAt)이 아니라 경기 시작 시각이다.
            // mirror 경로에서도 수신 시각이 driver의 경기 시작 시각에 근사한다.
            startedAt: Date(),
            kcalAtStart: metrics.activeCalories,
            totalKcalAtStart: metrics.totalCalories,
            elapsedAtStart: elapsedSeconds
        )
        isMatchMeasured = anchor?.isMeasuring ?? true

        if !isRemote {
            connectivity.receivedScoreState = nil
        }

        scoreVM.resetAll(options: options)
        phase = .playing(options)
        liveActivity.start(mode: options.mode)

        if !isRemote {
            connectivity.sendSessionStart(SessionStartMessage(
                sessionId: self.sessionId,
                matchId: mid,
                options: options,
                workoutStartDate: startedAt ?? Date()
            ))
        }
    }

    func finishMatch(result: MatchResult, completedSets: [(my: Int, your: Int)]) {
        guard let session = _currentSession else { return }
        session.endedAt = Date()
        session.result = result
        let setScores = completedSets.map { SetScore(my: $0.my, your: $0.your) }
        session.completedSets = setScores
        session.mySetScore = setScores.count(where: { $0.my > $0.your })
        session.yourSetScore = setScores.count(where: { $0.your > $0.my })
        // 워치가 재지 못했다고 알리면(건강 권한이 꺼져 점수만 센 경기) 0 대신 비워 둔다.
        // 기록이 멈췄다고 알린 뒤에도 값이 계속 들어올 수 있다. 1kcal 이상 늘었으면 잰 경기다.
        let isMeasured = isMatchMeasured || metrics.activeCalories - session.kcalAtStart >= 1
        session.kcalAtEnd = isMeasured ? metrics.activeCalories : nil
        // metrics.totalCalories는 WorkoutMetrics.totalCalories를 그대로 읽는데, 이 값은 워치로부터
        // totalCalories 키를 포함한 메트릭을 한 번도 못 받았을 때(구버전 워치 또는 폰 드라이버 경로에서
        // 워치 미연결) calories로 폴백한다. 이 경우 저장되는 Match.totalCaloriesBurned가 nil이 아니라
        // caloriesBurned와 같은 값이 되어, 워치발 MatchEndMessage.totalCalories 경로(정상적으로 nil 유지)와
        // 다르게 동작한다. 기존의 "메트릭 없을 때 caloriesBurned가 0으로 폴백"하는 동작과 대칭적인 accepted
        // limitation으로 현재 동작을 유지한다.
        session.totalKcalAtEnd = isMeasured ? metrics.totalCalories : nil
        session.elapsedAtEnd = elapsedSeconds
        phase = .finished(session)
        crashReporter.log("match finished")
        liveActivity.end()
        if isDriver { sendMatchEnd(MatchEndMessage(session: session)) }
    }

    /// 저장에 성공하면 저장된 `Match` 를 돌려준다. 결과 화면이 이 인스턴스로 공유 버튼을 켠다.
    /// 세션이 없거나 upsert 가 실패하면 nil.
    @discardableResult
    func saveCurrentMatch() -> Match? {
        guard let session = _currentSession else { return nil }
        let match = buildMatchFromSession(session)
        crashReporter.log("save attempted (local)")
        do {
            try matchStore.upsert(match)
            return match
        } catch {
            crashReporter.record(
                MonitoringError(domain: "Ralli.Save", code: 1, message: "\(error)"),
                context: ["source": "local", "matchId": match.matchId?.uuidString ?? "nil"]
            )
            return nil
        }
    }

    func restartMatch() {
        guard let options = _currentSession?.options else { return }
        startMatch(options: options, isRemote: !isDriver)
    }

    func startNewMatch(notifyRemote: Bool = true) {
        if notifyRemote, case .playing = phase {
            // 진행 중인 매치를 끝낼 권한은 driver에게만 있다. mirror가 로컬로 리셋하면
            // sendMatchReset이 나가지 않아 driver는 계속 경기 중인데 mirror만 모드선택으로 빠진다.
            // 수신 경로(notifyRemote: false)는 이 가드를 타지 않는다 — mirror가 driver의 리셋을 받는 유일한 통로다.
            guard isDriver else { return }
            connectivity.sendMatchReset(sessionId: sessionId)
        }
        _currentSession = nil
        phase = .modeSelection
    }

    func endSession(notifyRemote: Bool = true) {
        timer?.invalidate()
        timer = nil
        elapsedSeconds = 0
        anchor = nil
        metrics = .init()
        _currentSession = nil
        phase = .modeSelection
        liveActivity.end()
        connectivity.clearSessionContext()
        if notifyRemote { connectivity.sendWorkoutEnd(sessionId: sessionId) }
    }

    // MARK: - Private

    private func applyIncomingMetrics(_ msg: WorkoutMetricsMessage) {
        // 경기가 시작된 뒤의 첫 값이면 시작할 때의 짐작 대신 워치가 알린 대로 본다.
        isMatchMeasured = (anchor != nil && isMatchMeasured) || msg.isMeasuring
        anchor = msg
        metrics = msg.metrics
        isPaused = msg.isPaused
        recomputeElapsed()
    }

    private func handleIncomingSessionStart(_ msg: SessionStartMessage) {
        guard connectivity.canAdoptSession(msg) else { return }
        if case .playing = phase {
            // 동시 시작 race: 이미 driver로 진행 중이면 더 작은 sessionId 쪽이 우선권을 가진다.
            guard isDriver, msg.sessionId.uuidString < sessionId.uuidString else { return }
        }
        sessionId = msg.sessionId
        startSession(startDate: msg.workoutStartDate)
        startMatch(options: msg.options, matchId: msg.matchId, isRemote: true)
    }

    private func handleIncomingScoreState(_ state: ScoreState) {
        guard !isDriver, case .playing = phase else { return }
        scoreVM.applyRemoteState(state)
        liveActivity.update(from: state, score: scoreVM.score)
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.recomputeElapsed() }
        }
    }

    /// 워치 앵커가 있으면 그 기준으로 보간하고, 없으면(폰 단독) 로컬 시작 시각으로 센다.
    private func recomputeElapsed(now: TimeInterval = Date().timeIntervalSince1970) {
        let seconds: TimeInterval = if let anchor {
            WorkoutAnchor.interpolatedElapsed(
                anchorElapsed: anchor.metrics.elapsedSeconds,
                isPaused: anchor.isPaused,
                sentAt: anchor.sentAt,
                now: now
            )
        } else if let startedAt {
            now - startedAt.timeIntervalSince1970
        } else {
            0
        }
        elapsedSeconds = Int(seconds)
        metrics = WorkoutMetrics(elapsedSeconds: seconds,
                                 activeCalories: metrics.activeCalories,
                                 totalCalories: metrics.totalCalories,
                                 heartRate: metrics.heartRate)
    }
}

// MARK: - Match building

private extension WorkoutSessionViewModel {
    func buildMatchFromSession(_ session: MatchSession) -> Match {
        let match = Match()
        match.matchId = session.id
        match.workoutSessionId = session.workoutSessionId
        match.startedAt = session.startedAt
        match.endedAt = session.endedAt ?? Date()
        // 워크아웃 경계 앵커 레이스로 elapsedSeconds가 일시적으로 뒤로 갈 수 있다.
        // 음수 경과시간이 표시 포맷까지 흘러가지 않도록 0에서 바닥을 친다.
        match.durationSeconds = Swift.max(0, (session.elapsedAtEnd ?? session.elapsedAtStart) - session.elapsedAtStart)
        match.workoutElapsedSeconds = session.elapsedAtEnd
        match.caloriesBurned = session.kcalAtEnd.map { $0 - session.kcalAtStart }
        match.workoutCaloriesBurned = session.kcalAtEnd
        match.totalCaloriesBurned = session.totalKcalAtEnd.map { $0 - session.totalKcalAtStart }
        match.workoutTotalCaloriesBurned = session.totalKcalAtEnd
        match.mode = session.options.mode.rawValue
        match.noAdRule = session.options.noAdRule
        match.resultRaw = session.result?.rawValue ?? "win"
        match.myTotalSets = session.mySetScore
        match.yourTotalSets = session.yourSetScore
        match.sets = session.completedSets.enumerated().map {
            SetRecord(myGames: $0.element.my, yourGames: $0.element.your, setNumber: $0.offset + 1)
        }
        return match
    }

}

extension WorkoutSessionViewModel {
    /// 종료 통지는 결과 표시까지. 기록 저장은 기존 저장 버튼을 눌렀을 때만 한다.
    @discardableResult
    func handleIncomingMatchEnd(_ message: MatchEndMessage) -> Bool {
        guard !isDriver, case .playing = phase,
              let current = _currentSession,
              message.sessionId == current.workoutSessionId,
              message.matchId == nil || message.matchId == current.id,
              let session = message.makeSession(options: current.options, fallbackMatchId: current.id) else { return false }
        connectivity.receivedMatchEnd = nil
        _currentSession = session
        phase = .finished(session)
        liveActivity.end()
        return true
    }
}

#if DEBUG
    extension WorkoutSessionViewModel {
        func handleIncomingWorkoutEndForTest(_ id: UUID, endedAt: Date? = nil) {
            handleIncomingWorkoutEnd(WorkoutEndMessage(sessionId: id, endedAt: endedAt))
        }

        func handleIncomingMatchResetForTest(_ id: UUID) {
            handleIncomingMatchReset(id)
        }

        var currentSessionIdForTest: UUID {
            sessionId
        }

        func applyIncomingScoreStateForTest(_ state: ScoreState) {
            handleIncomingScoreState(state)
        }

        func applyIncomingSessionStartForTest(_ msg: SessionStartMessage) {
            handleIncomingSessionStart(msg)
        }

        var currentSessionForTest: MatchSession? {
            _currentSession
        }

        func buildMatchForTest(_ session: MatchSession) -> Match {
            buildMatchFromSession(session)
        }

        func applyIncomingMetricsForTest(_ msg: WorkoutMetricsMessage) {
            applyIncomingMetrics(msg)
        }

        func recomputeElapsedForTest(now: TimeInterval) {
            recomputeElapsed(now: now)
        }
    }
#endif
