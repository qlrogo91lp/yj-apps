import Combine
import ConnectivityCore
import Foundation
import WorkoutCore

/// ConnectivityCore 위의 앱 레이어. 코어의 1회성 핸들러 배달을 기존 sticky @Published 시맨틱으로
/// 복원하고(소비자가 nil 대입으로 소비), 테니스 메시지별 send/receive 표면을 제공한다.
/// init에서 모든 onReceive 등록을 마치므로 콜드런치 컨텍스트 배달 제약(같은 main turn 등록)을 만족한다.
final class MatchConnectivity: ObservableObject {
    static let shared = MatchConnectivity(service: ConnectivityService())

    @Published var isWatchReachable: Bool = false
    /// WCSession 활성화 여부. 활성화 전에 보낸 저장 요청은 나가지 않으므로 워치 보관함이 이 값이
    /// true 가 될 때 다시 보낸다.
    @Published var isActivated: Bool = false
    @Published var receivedSessionStart: SessionStartMessage?
    @Published var receivedScoreState: ScoreState?
    @Published var receivedMatchEnd: MatchEndMessage?
    @Published var receivedMatchSave: MatchEndMessage?
    @Published var receivedMatchSaveResult: MatchSaveResultMessage?
    @Published var receivedMetrics: WorkoutMetricsMessage?
    @Published var receivedWorkoutEnd: WorkoutEndMessage?
    /// 발신 시각 제한 없이 배달되는 종료 결과. 레코더가 저장하고, iOS 화면은 같은 세션의 종료만 반영한다.
    @Published var receivedSessionResult: WorkoutEndMessage?
    @Published var receivedMatchReset: UUID?
    @Published var receivedPauseCommand: WorkoutPauseMessage?

    private let service: ConnectivityService

    private init(service: ConnectivityService) {
        self.service = service

        service.$isCounterpartReachable
            .receive(on: DispatchQueue.main)
            .assign(to: &$isWatchReachable)

        service.$isActivated
            .receive(on: DispatchQueue.main)
            .assign(to: &$isActivated)

        service.onReceive(SessionStartMessage.self) { [weak self] msg in
            // 죽은 세션 채택 방지: workoutStartDate가 비현실적으로 오래된 sessionStart는 버린다.
            // (기존에는 콜드런치 컨텍스트 읽기에서만 걸렀으나 모든 수신 경로로 일반화)
            guard !Self.isSessionStartStale(workoutStartDate: msg.workoutStartDate.timeIntervalSince1970) else { return }
            #if os(iOS)
                guard self?.hasEnded(msg.sessionId) == false else { return }
            #endif
            self?.receivedSessionStart = msg
        }
        service.onReceive(ScoreState.self) { [weak self] in self?.receivedScoreState = $0 }
        service.onReceive(MatchEndMessage.self) { [weak self] in self?.receivedMatchEnd = $0 }
        service.onReceive(MatchSaveMessage.self) { [weak self] in self?.receivedMatchSave = $0.base }
        service.onReceive(MatchSaveResultMessage.self) { [weak self] in self?.receivedMatchSaveResult = $0 }
        service.onReceive(WorkoutMetricsMessage.self) { [weak self] in self?.receivedMetrics = $0 }
        // 세션 ID가 아직 동기화되지 않았을 때의 종료 명령은 최근 것만 적용한다.
        service.onReceive(WorkoutEndMessage.self, maxAge: Self.workoutEndStalenessThreshold) { [weak self] in
            self?.receivedWorkoutEnd = $0
        }
        service.onReceive(WorkoutEndMessage.self) { [weak self] in
            self?.receiveWorkoutResult($0)
        }
        service.onReceive(MatchResetMessage.self) { [weak self] in self?.receivedMatchReset = $0.sessionId }
        service.onReceive(WorkoutPauseMessage.self) { [weak self] in self?.receivedPauseCommand = $0 }
    }

    #if os(iOS)
        private static let endedWorkoutsKey = "recentlyEndedWorkoutSessions"

        /// 앱 재실행 후에도 워치의 마지막 시작 메시지가 다시 배달될 수 있다.
        /// 시작을 받아 주는 6시간 동안만 종료 ID를 기억하면 된다.
        private var recentEnds: [String: Double] {
            let cutoff = Date().timeIntervalSince1970 - Self.sessionStartStalenessThreshold
            let saved = UserDefaults.standard.dictionary(forKey: Self.endedWorkoutsKey) as? [String: Double] ?? [:]
            return saved.filter { $0.value >= cutoff }
        }

        func hasEnded(_ id: UUID) -> Bool {
            recentEnds[id.uuidString] != nil
        }

        private func rememberWorkoutEnd(_ id: UUID) {
            var ends = recentEnds
            ends[id.uuidString] = Date().timeIntervalSince1970
            UserDefaults.standard.set(ends, forKey: Self.endedWorkoutsKey)
            if receivedSessionStart?.sessionId == id { receivedSessionStart = nil }
        }

        func canAdoptSession(_ start: SessionStartMessage) -> Bool {
            !Self.isSessionStartStale(workoutStartDate: start.workoutStartDate.timeIntervalSince1970) && !hasEnded(start.sessionId)
        }
    #endif

    func receiveWorkoutResult(_ message: WorkoutEndMessage) {
        #if os(iOS)
            rememberWorkoutEnd(message.sessionId)
        #endif
        receivedSessionResult = message
    }

    // MARK: - Send

    func sendSessionStart(_ msg: SessionStartMessage) {
        service.send(msg, via: .context)
    }

    func sendScoreState(_ state: ScoreState) {
        service.send(state, via: .reliable)
    }

    func sendMatchEnd(_ msg: MatchEndMessage) {
        service.send(msg, via: .reliable)
    }

    /// 저장 버튼 전용. iOS가 이 메시지를 받을 때만 히스토리에 persist 한다. 기록이라 항상 큐로 보낸다.
    /// - Returns: WCSession 에 실제로 넘겼으면 true (활성화 전이면 false). 배달 확인은 폰의 ACK 다.
    @discardableResult
    func sendMatchSave(_ msg: MatchEndMessage) -> Bool {
        service.send(MatchSaveMessage(base: msg), via: .queued)
    }

    /// iOS가 저장 요청을 처리한 뒤 실제 persist 성공/실패를 Watch에 회신한다.
    func sendMatchSaveResult(_ msg: MatchSaveResultMessage) {
        service.send(msg, via: .reliable)
    }

    func sendMetrics(_ metrics: WorkoutMetrics, isPaused: Bool, isMeasured: Bool = true) {
        service.send(WorkoutMetricsMessage(metrics: metrics, isPaused: isPaused, isMeasured: isMeasured), via: .realtimeOnly)
    }

    /// - Parameter totalElapsedSeconds: 정지 제외 표시 기준(`WorkoutElapsedDisplay`) 총시간. 있으면
    ///   정지를 포함한 `result.durationSeconds`(벽시계) 대신 이 값을 싣는다 — 워치 화면·폰 앵커·저장
    ///   기록이 같은 기준을 쓰게 한다 (신규 운동만. 과거 기록은 건드리지 않는다).
    /// - Parameter isMeasured: 심박·칼로리를 실제로 쟀는지. false 면 0 대신 값을 싣지 않는다.
    func sendWorkoutEnd(sessionId: UUID, result: WorkoutResult? = nil, startedAt: Date? = nil, totalElapsedSeconds: Int? = nil,
                        isMeasured: Bool = true, otherHealthKitUUIDs: [UUID] = [])
    {
        // 워치 → 폰 종료 메시지는 세션 기록의 유일한 운반체라 큐로 보낸다. 폰 → 워치는 "끝내라"는
        // 명령이라 늦게 도착하면 안 되므로 .reliable 을 유지한다.
        #if os(watchOS)
            let delivery = Delivery.queued
        #else
            let delivery = Delivery.reliable
        #endif
        let message = Self.workoutEndMessage(sessionId: sessionId, result: result, startedAt: startedAt, totalElapsedSeconds: totalElapsedSeconds,
                                             isMeasured: isMeasured, otherHealthKitUUIDs: otherHealthKitUUIDs)
        service.send(message, via: delivery)
    }

    static func workoutEndMessage(sessionId: UUID, result: WorkoutResult?, startedAt: Date?, totalElapsedSeconds: Int? = nil,
                                  isMeasured: Bool = true, otherHealthKitUUIDs: [UUID] = []) -> WorkoutEndMessage
    {
        WorkoutEndMessage(
            sessionId: sessionId,
            startedAt: startedAt,
            endedAt: result?.endedAt,
            // result가 nil이면(이미 멈춘 세션 등) 유효한 종료가 아니었다는 뜻이다. totalElapsedSeconds가
            // 이전 세션의 고정값을 들고 있어도 여기선 무시한다 — 안 그러면 "값이 하나라도 있으면 저장"
            // 가드(WorkoutSessionRecorder)를 통과해 빈 레코드가 기존 레코드를 덮어쓴다 (코드 리뷰 finding).
            elapsedSeconds: result == nil ? nil : (totalElapsedSeconds ?? result?.durationSeconds),
            activeCalories: isMeasured ? result?.caloriesBurned : nil,
            totalCalories: isMeasured ? result?.totalCaloriesBurned : nil,
            averageHeartRate: isMeasured ? result?.averageHeartRate : nil,
            healthKitUUID: result?.healthKitUUID,
            otherHealthKitUUIDs: otherHealthKitUUIDs
        )
    }

    func sendMatchReset(sessionId: UUID) {
        service.send(MatchResetMessage(sessionId: sessionId), via: .reliable)
    }

    /// 폰에는 워크아웃 세션이 없다 — 워치에 pause/resume을 명령하고 결과는 앵커로 되돌아온다.
    func sendPauseCommand(sessionId: UUID, shouldPause: Bool) {
        service.send(WorkoutPauseMessage(sessionId: sessionId, shouldPause: shouldPause), via: .reliable)
    }

    func clearSessionContext() {
        service.clearSessionContext()
    }

    // MARK: - Staleness (구 폰↔워치 통신 서비스에서 이동)

    static let workoutEndStalenessThreshold: TimeInterval = 60

    /// applicationContext는 마지막 값을 계속 보관하므로, 운동 종료 시 비우지 못한 채(워치 크래시 등)
    /// 한참 뒤 수신하면 죽은 세션을 채택할 수 있다. workoutStartDate가 비현실적으로 오래된
    /// sessionStart는 채택에서 제외한다. (정상 종료는 clearSessionContext가 비운다)
    static let sessionStartStalenessThreshold: TimeInterval = 6 * 3600

    static func isSessionStartStale(workoutStartDate: Double?, now: Double = Date().timeIntervalSince1970) -> Bool {
        guard let workoutStartDate else { return false }
        return now - workoutStartDate > sessionStartStalenessThreshold
    }
}
