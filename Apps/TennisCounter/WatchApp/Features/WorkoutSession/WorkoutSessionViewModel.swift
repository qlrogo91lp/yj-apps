import Combine
import Foundation
import MonitoringCore
import WidgetKit
import WorkoutCore

@MainActor
class WorkoutSessionViewModel: ObservableObject {
    @Published var phase: MatchPhase = .modeSelection
    @Published var isPaused: Bool = false
    @Published var remoteWorkoutEnded: Bool = false

    let healthKit: WorkoutSessionService
    /// 권한·기록 상태와 안내, 이어지는 시간·칼로리. 이 뷰모델은 여기서 값을 읽기만 한다.
    let recording: WorkoutRecording
    @Published private(set) var recordingState: WorkoutRecordingState = .preparing
    @Published private(set) var recordingNotice: WorkoutRecordingNotice?
    let workoutSessionId: UUID = .init()
    @Published private(set) var lastMetrics: WorkoutMetrics?
    @Published private(set) var currentMetrics = WorkoutMetrics()
    /// `recording.clock` 을 그대로 다시 발행한다. 그쪽과 이 뷰모델은 서로 다른
    /// ObservableObject 라 감싸기만 하면 뷰가 갱신되지 않는다 — 구독해서 republish 해야 한다.
    @Published private(set) var elapsedDisplay: WorkoutElapsedDisplay?

    private let connectivity = MatchConnectivity.shared
    private let appGroupDefaults = UserDefaults(suiteName: "group.com.yj.TennisCounter")
    private let metricsThrottle: TimeInterval
    private var cancellables = Set<AnyCancellable>()
    private var _currentSession: MatchSession?
    let scoreVM: ScoreViewModel
    private let haptics: MatchHapticsPlaying
    private let crashReporter: CrashReporting
    private let saveOutbox: MatchSaveEnqueuing
    private(set) var isDriver = false
    /// 워크아웃 식별자. 상대 기기의 id를 채택하면 그 값으로 바뀌고, 워크아웃이 끝날 때까지 유지된다.
    /// handleIncomingSessionStart의 동시 시작 race 가드는 이 값(workoutSessionId 아님)과 비교한다 —
    /// 채택 이후에는 이 값이 실제로 주고받는 id이기 때문이다.
    private(set) lazy var activeSessionId: UUID = workoutSessionId
    private var hasSyncedSession = false

    enum SaveAckState: Equatable {
        /// `waiting`: ACK 시간 초과. 기록은 큐에 있어 폰 앱이 켜지면 저장된다 — 늦은 ACK 가 성공으로 바꾼다.
        case idle, pending, waiting, succeeded, failed
    }

    @Published var saveAckState: SaveAckState = .idle
    private var saveAttemptToken = 0
    private let ackTimeoutSeconds: TimeInterval

    init(healthKit: WorkoutSessionService = WorkoutSessionService(configuration: .tennis),
         metricsThrottle: TimeInterval = 5, ackTimeoutSeconds: TimeInterval = 8,
         haptics: MatchHapticsPlaying = MatchHaptics(),
         crashReporter: CrashReporting = AppCrashReporter.current,
         saveOutbox: MatchSaveEnqueuing = MatchSaveOutbox.shared,
         recording: WorkoutRecording? = nil)
    {
        self.healthKit = healthKit
        let recording = recording ?? WorkoutRecording(healthKit: healthKit)
        self.recording = recording
        self.metricsThrottle = metricsThrottle
        self.ackTimeoutSeconds = ackTimeoutSeconds
        self.haptics = haptics
        self.crashReporter = crashReporter
        self.saveOutbox = saveOutbox
        // 점수 햅틱도 같은 인스턴스를 타야 테스트 스파이가 한 곳에서 다 본다
        scoreVM = ScoreViewModel(
            options: MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false),
            haptics: haptics
        )
        recording.$isPaused.assign(to: &$isPaused)
        recording.$clock.assign(to: &$elapsedDisplay)
        recording.$state.assign(to: &$recordingState)
        recording.$notice.assign(to: &$recordingNotice)

        recording.$isPaused
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.broadcastMetrics() }
            .store(in: &cancellables)

        // 심박이 오지 않으면 폰에 값이 가지 않는다. 기록이 안 되는 것도 폰이 알아야 칼로리를 0으로 저장하지 않는다.
        recording.$state
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.broadcastMetrics() }
            .store(in: &cancellables)

        Publishers.CombineLatest4(
            healthKit.$elapsedSeconds,
            healthKit.$currentCalories,
            healthKit.$currentBasalCalories,
            healthKit.$currentHeartRate
        )
        .receive(on: DispatchQueue.main)
        .map { [recording, healthKit] _, _, _, _ in Self.snapshot(of: recording, heartRate: healthKit.currentHeartRate) }
        .assign(to: &$currentMetrics)

        setupConnectivityBindings()
        setupScoreSync()

        healthKit.$currentHeartRate
            .dropFirst()
            .throttle(for: .seconds(metricsThrottle), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] _ in self?.broadcastMetrics() }
            .store(in: &cancellables)
    }

    private func setupConnectivityBindings() {
        connectivity.$receivedSessionStart
            .compactMap(\.self)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] msg in self?.handleIncomingSessionStart(msg) }
            .store(in: &cancellables)

        connectivity.$receivedWorkoutEnd
            .compactMap(\.self)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] message in self?.handleIncomingWorkoutEnd(message) }
            .store(in: &cancellables)

        connectivity.$receivedMatchEnd
            .compactMap(\.self)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] message in _ = self?.handleIncomingMatchEnd(message) }
            .store(in: &cancellables)

        connectivity.$receivedMatchReset
            .compactMap(\.self)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] id in self?.handleIncomingMatchReset(id) }
            .store(in: &cancellables)

        connectivity.$receivedMatchSaveResult
            .compactMap(\.self)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] result in self?.handleMatchSaveResult(result) }
            .store(in: &cancellables)

        connectivity.$receivedPauseCommand
            .compactMap(\.self)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] msg in self?.handleIncomingPauseCommand(msg) }
            .store(in: &cancellables)
    }

    private func handleMatchSaveResult(_ result: MatchSaveResultMessage) {
        guard result.sessionId == activeSessionId else { return }
        guard saveAckState == .pending || saveAckState == .waiting || saveAckState == .failed else { return }
        connectivity.receivedMatchSaveResult = nil
        saveAckState = result.success ? .succeeded : .failed
        haptics.play(result.success ? .saveSucceeded : .saveFailed)
    }

    private func handleIncomingWorkoutEnd(_ message: WorkoutEndMessage) {
        // 매치가 한 번도 시작되지 않았으면 sessionId가 아직 상대와 동기화되지 않았으므로 무조건 수용한다.
        if hasSyncedSession, message.sessionId != activeSessionId { return }
        connectivity.receivedWorkoutEnd = nil
        endWorkout()
        remoteWorkoutEnded = true
    }

    private func handleIncomingMatchReset(_ id: UUID) {
        guard !isDriver else { return }
        if hasSyncedSession, id != activeSessionId { return }
        connectivity.receivedMatchReset = nil
        startNewMatch(notifyRemote: false)
    }

    /// - Returns: 명령을 적용했으면 true, 다른 세션 것이라 무시했으면 false.
    @discardableResult
    private func handleIncomingPauseCommand(_ msg: WorkoutPauseMessage) -> Bool {
        guard msg.sessionId == activeSessionId else { return false }
        connectivity.receivedPauseCommand = nil
        // 폰에서 눌렀는데 워치가 조용하면 멈춘 줄 모른다. 워치 자체 버튼은 눈으로 보고 누르므로 제외한다.
        if msg.shouldPause {
            recording.pause()
            haptics.play(.paused)
        } else {
            recording.resume()
            haptics.play(.resumed)
        }
        return true
    }

    private func setupScoreSync() {
        scoreVM.onMatchFinished = { [weak self] result, sets in
            self?.finishMatch(result: result, completedSets: sets)
        }

        scoreVM.onStateChanged = { [weak self] in
            guard let self, isDriver else { return }
            connectivity.sendScoreState(scoreVM.makeScoreState())
        }

        connectivity.$receivedScoreState
            .compactMap(\.self)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in self?.handleIncomingScoreState(state) }
            .store(in: &cancellables)

        connectivity.$isWatchReachable
            .filter(\.self)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                if recording.startedAt != nil, !recording.isMeasuring { broadcastMetrics() }
                guard isDriver, case .playing = phase else { return }
                connectivity.sendScoreState(scoreVM.makeScoreState())
            }
            .store(in: &cancellables)
    }

    /// 화면이 다시 나타나도 운동은 한 번만 시작한다.
    func startWorkout() {
        recording.start { [appGroupDefaults] in
            appGroupDefaults?.set(true, forKey: "isWorkoutActive")
            WidgetCenter.shared.reloadTimelines(ofKind: "ComplicationApp")
        }
    }

    func startMatch(options: MatchOptions, sessionId: UUID? = nil, matchId: UUID? = nil, isRemote: Bool = false) {
        crashReporter.log("match started")
        isDriver = !isRemote
        hasSyncedSession = true
        saveAckState = .idle
        saveAttemptToken += 1
        // 워크아웃 도중에는 id가 바뀌면 안 된다 — Summary가 이 값으로 워크아웃을 그룹핑한다.
        // workoutSessionId로 되돌아가면 폰이 driver였던 워크아웃이 두 그룹으로 갈린다.
        let id = sessionId ?? activeSessionId
        activeSessionId = id
        let mid = matchId ?? UUID()
        let session = MatchSession(
            id: mid,
            workoutSessionId: id,
            options: options,
            kcalAtStart: recording.activeCalories,
            totalKcalAtStart: recording.totalCalories,
            elapsedAtStart: Int(recording.elapsedSeconds())
        )
        _currentSession = session
        recording.matchStarted()

        if !isRemote {
            connectivity.receivedScoreState = nil
        }

        scoreVM.resetAll(options: options)
        phase = .playing(options)

        if !isRemote {
            connectivity.sendSessionStart(SessionStartMessage(
                sessionId: id,
                matchId: mid,
                options: options,
                workoutStartDate: healthKit.startDate ?? Date()
            ))
        }
    }

    func currentSession() -> MatchSession? {
        _currentSession
    }

    func finishMatch(result: MatchResult, completedSets: [SetScore]) {
        guard let session = _currentSession else { return }
        session.endedAt = Date()
        session.result = result
        session.completedSets = completedSets
        // 재지 못했으면 비워 둔다. 0 을 넣으면 폰 기록에서 "0을 썼다"로 보인다.
        // 기록이 멈췄다고 알린 뒤에도 값이 계속 들어올 수 있다. 1kcal 이상 늘었으면 잰 경기다.
        let isMeasured = recording.hasMeasuredMatch || recording.activeCalories - session.kcalAtStart >= 1
        session.kcalAtEnd = isMeasured ? recording.activeCalories : nil
        session.totalKcalAtEnd = isMeasured ? recording.totalCalories : nil
        session.elapsedAtEnd = Int(recording.elapsedSeconds())
        session.mySetScore = completedSets.count(where: { $0.my > $0.your })
        session.yourSetScore = completedSets.count(where: { $0.your > $0.my })

        phase = .finished(session)
        crashReporter.log("match finished")

        Task {
            if isMeasured {
                session.averageHeartRate = await healthKit.averageHeartRate(
                    from: session.startedAt,
                    to: session.endedAt ?? Date()
                )
            }
            sendMatchEndToiOS(session: session)
        }
    }

    /// Watch엔 로컬 저장소가 없다. 저장 버튼 → iOS에 저장 요청을 보내고 iOS가 히스토리에 persist 한다.
    /// 요청은 보관함(`MatchSaveOutbox`)에 먼저 적힌 뒤 큐(`transferUserInfo`)로 가고, 폰의 ack 가 올 때까지
    /// 보관함이 다시 보낸다. 폰 앱이 꺼져 있으면 ack 가 늦다.
    /// iOS의 ack(`matchSaveResult`)를 받아 실제 결과를 반영하며, ackTimeoutSeconds 안에 ack가
    /// 없으면 failed가 아니라 waiting(폰 대기)으로 전환한다 — 늦은 ack 도 받는다. saveAttemptToken은 재시도로 새 시도가 시작된 뒤 이전 시도의
    /// 지연된 타임아웃이 새 상태를 덮어쓰지 않게 막는 표식이다.
    func saveCurrentMatch() {
        guard let session = _currentSession else { return }
        saveAttemptToken += 1
        let token = saveAttemptToken
        crashReporter.log("save attempted")
        saveAckState = .pending
        saveOutbox.enqueue(makeMatchEndMessage(session: session))
        DispatchQueue.main.asyncAfter(deadline: .now() + ackTimeoutSeconds) { [weak self] in
            guard let self, saveAttemptToken == token, saveAckState == .pending else { return }
            saveAckState = .waiting
            recordSaveAckTimeout()
        }
    }

    func startNewMatch(notifyRemote: Bool = true) {
        if notifyRemote, case .playing = phase {
            // 진행 중인 매치를 끝낼 권한은 driver에게만 있다. mirror가 로컬로 리셋하면
            // sendMatchReset이 나가지 않아 driver는 계속 경기 중인데 mirror만 모드선택으로 빠진다.
            // 수신 경로(notifyRemote: false)는 이 가드를 타지 않는다 — mirror가 driver의 리셋을 받는 유일한 통로다.
            guard isDriver else { return }
            connectivity.sendMatchReset(sessionId: activeSessionId)
        }
        _currentSession = nil
        phase = .modeSelection
        saveAckState = .idle
        saveAttemptToken += 1
    }

    func restartMatch() {
        guard let options = _currentSession?.options else { return }
        startMatch(options: options, sessionId: activeSessionId, isRemote: !isDriver)
    }

    func pauseWorkout() {
        recording.pause()
    }

    func resumeWorkout() {
        recording.resume()
    }

    /// 워크아웃을 끝내고 최종값을 폰에 보낸다.
    ///
    /// **종료를 누가 지시했든 항상 보낸다.** 폰이 끝낸 경우에도 최종값(워크아웃 전체 평균 심박
    /// 포함)을 아는 쪽은 워치뿐이라, 예전처럼 수신 경로에서 전송을 생략하면 그 워크아웃의
    /// 세션 레코드가 통째로 비게 된다. 폰의 수신 경로는 되돌려 보내지 않으므로 핑퐁은 없다.
    func endWorkout() {
        let sessionId = activeSessionId
        let startedAt = recording.startedAt
        recording.requestEnd()
        _currentSession = nil
        appGroupDefaults?.set(false, forKey: "isWorkoutActive")
        WidgetCenter.shared.reloadTimelines(ofKind: "ComplicationApp")
        connectivity.clearSessionContext()

        Task {
            // 워크아웃 전체 평균 심박과 최종 시간·칼로리를 종료 메시지에 함께 보낸다.
            // 시간은 종료 요청 시각에 멈춘 값이라 HealthKit 마무리에 걸린 시간만큼 늘어나 있지 않다.
            let summary = await recording.finish()
            connectivity.sendWorkoutEnd(sessionId: sessionId, result: summary?.result, startedAt: startedAt,
                                        totalElapsedSeconds: summary?.elapsedSeconds, isMeasured: summary?.isMeasured ?? true,
                                        otherHealthKitUUIDs: summary?.otherHealthKitUUIDs ?? [])
        }
    }

    private func handleIncomingSessionStart(_ msg: SessionStartMessage) {
        if case .playing = phase {
            // 이미 같은 워크아웃(activeSessionId)의 상대라면 새 경기 시작으로 그냥 수용한다 —
            // 경쟁하는 다른 워크아웃이 아니므로 레이스 타이브레이크 대상이 아니다.
            // 다른 워크아웃이 경쟁 중일 때만 더 작은 id 쪽이 우선권을 가진다. workoutSessionId가
            // 아니라 activeSessionId와 비교해야 한다 — 상대로부터 채택한 뒤에는 이 값이 실제로
            // 주고받는 id이고, workoutSessionId는 최초 값에 고정된 채 더 이상 쓰이지 않는다.
            if msg.sessionId != activeSessionId {
                guard isDriver, msg.sessionId.uuidString < activeSessionId.uuidString else { return }
            }
        }
        // 다시 연결되면 폰이 같은 경기의 시작을 또 보낸다. 그때는 실패한 운동을 다시 시도하지 않는다.
        if msg.matchId == nil || msg.matchId != _currentSession?.id { startWorkout() }
        startMatch(options: msg.options, sessionId: msg.sessionId, matchId: msg.matchId, isRemote: true)
    }

    private func handleIncomingScoreState(_ state: ScoreState) {
        guard !isDriver, case .playing = phase else { return }
        scoreVM.applyRemoteState(state)
    }

    private func sendMatchEndToiOS(session: MatchSession) {
        connectivity.sendMatchEnd(makeMatchEndMessage(session: session))
    }
}

/// 본체 밖으로 뺀 helper 들. 클래스 본문 길이 제한(type_body_length)에 걸리지 않게 하려는 것이고,
/// 같은 파일이라 private 멤버에 닿는다.
private extension WorkoutSessionViewModel {
    /// 현재 값을 즉시 읽는 동기 스냅샷.
    /// currentMetrics 파이프라인(비동기)과 broadcastMetrics(동기)가 같은 매핑을 쓰도록 한 곳에 둔다.
    /// 화면·폰 앵커·경기 시간이 모두 `recording` 한 곳에서 경과시간과 칼로리를 읽는다.
    static func snapshot(of recording: WorkoutRecording, heartRate: Double) -> WorkoutMetrics {
        WorkoutMetrics(elapsedSeconds: recording.elapsedSeconds(),
                       activeCalories: recording.activeCalories,
                       totalCalories: recording.totalCalories,
                       heartRate: heartRate)
    }

    /// 저장 ACK 가 제한 시간 안에 오지 않았다 — 폰이 얼마나 자주 늦는지 보는 신호다.
    func recordSaveAckTimeout() {
        crashReporter.record(
            MonitoringError(domain: "Ralli.Save", code: 3, message: "ack timeout after \(ackTimeoutSeconds)s"),
            context: ["sessionId": activeSessionId.uuidString]
        )
    }

    func makeMatchEndMessage(session: MatchSession) -> MatchEndMessage {
        MatchEndMessage(session: session)
    }
}

extension WorkoutSessionViewModel {
    /// 경기 고르는 화면에서 고른 경기를 시작한다. 빠르게 두 번 눌러도 경기는 하나만 시작한다.
    /// - Returns: 시작했으면 true. 고르는 화면이 아니면 아무 일도 하지 않고 false.
    @discardableResult
    func startSelectedMatch(options: MatchOptions) -> Bool {
        guard case .modeSelection = phase else { return false }
        startMatch(options: options)
        return true
    }

    func broadcastMetrics() {
        let message = makeMetricsMessage()
        lastMetrics = message.metrics
        connectivity.sendMetrics(message)
    }

    /// 폰에 보낼 지금 값. 재지 못한 0 과 정말 0 을 폰이 가릴 수 있게 잰 적이 있는지, 지금 재는지를 함께 싣는다.
    func makeMetricsMessage() -> WorkoutMetricsMessage {
        WorkoutMetricsMessage(metrics: Self.snapshot(of: recording, heartRate: healthKit.currentHeartRate), isPaused: recording.isPaused,
                              isMeasured: recording.isMeasured, isMeasuring: recording.isMeasuring)
    }

    /// 폰이 입력 담당인 경기를 끝낸다. 종료 통지를 되돌려 보내거나 기록을 자동 저장하지 않는다.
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
        return true
    }
}

// 테스트 훅. 본체 밖으로 빼 두면 클래스 본문 길이 제한에 걸리지 않고,
// 프로덕션 코드와 테스트 전용 표면이 눈으로 갈린다. 같은 파일이라 private 멤버에 닿는다.
#if DEBUG
    extension WorkoutSessionViewModel {
        var activeSessionIdForTest: UUID {
            activeSessionId
        }

        func handleIncomingWorkoutEndForTest(_ id: UUID) {
            handleIncomingWorkoutEnd(WorkoutEndMessage(sessionId: id))
        }

        func handleIncomingPauseCommandForTest(_ msg: WorkoutPauseMessage) -> Bool {
            handleIncomingPauseCommand(msg)
        }

        func applyIncomingScoreStateForTest(_ state: ScoreState) {
            handleIncomingScoreState(state)
        }

        func applyIncomingSessionStartForTest(_ msg: SessionStartMessage) {
            handleIncomingSessionStart(msg)
        }

        func handleMatchSaveResultForTest(_ result: MatchSaveResultMessage) {
            handleMatchSaveResult(result)
        }
    }
#endif
