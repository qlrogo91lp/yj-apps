import Combine
import Foundation
import WorkoutCore

/// `WorkoutRecording` 이 건강 앱에 닿는 지점. 테스트는 권한 창과 실제 운동 세션 없이 이 값만 바꾼다.
struct WorkoutRecordingAccess {
    var requestAuthorization: () async -> Void
    var isAuthorized: () -> Bool
    var start: () -> Void
    var pause: () -> Void
    var resume: () -> Void
    var stop: () async -> WorkoutResult?

    static func live(_ healthKit: WorkoutSessionService) -> Self {
        Self(requestAuthorization: { _ = await healthKit.requestAuthorization() },
             isAuthorized: { healthKit.isRecordingAuthorized },
             start: { healthKit.startWorkout() },
             pause: { healthKit.pauseWorkout() },
             resume: { healthKit.resumeWorkout() },
             stop: { await healthKit.stopWorkout() })
    }
}

/// 끝난 운동 한 번의 최종값. 도중에 다시 시작했으면 모든 구간을 합친 값이다.
struct WorkoutRecordingSummary {
    let result: WorkoutResult
    let elapsedSeconds: Int
    let isMeasured: Bool
    let otherHealthKitUUIDs: [UUID]
}

/// 워치 운동 하나의 기록을 맡는다 — 권한, 시작 실패, 안내, 그리고 기록이 없어도 흐르는 시계.
///
/// 점수 세기는 여기에 기대지 않는다. 경기를 시작하는 곳이 늘어도 `start()` 하나만 부르면 같은 안내가 나온다.
///
/// 운동을 다시 시작하면 서비스의 시간과 칼로리는 0부터다. 화면과 기록은 처음부터 이어져야 하므로
/// 앞 구간의 값을 여기서 더한다. 처음부터 정상으로 기록된 운동은 서비스의 값과 같다.
@MainActor
final class WorkoutRecording: ObservableObject {
    @Published private(set) var state: WorkoutRecordingState = .preparing
    @Published var notice: WorkoutRecordingNotice?
    @Published private(set) var clock: WorkoutElapsedDisplay?
    @Published private(set) var isPaused = false

    private(set) var startedAt: Date?

    private let healthKit: WorkoutSessionService
    private let access: WorkoutRecordingAccess
    private let noticeStore: RecordingOffNoticeStore
    private var cancellables = Set<AnyCancellable>()

    /// 권한 창이 끝나기 전에는 nil.
    private var isAuthorized: Bool?
    private var endRequestedAt: Date?
    private var restartTask: Task<Void, Never>?
    /// 정지한 채 다시 시작했다. 세션은 멈춘 채로 시작할 수 없어 시작 결과가 나온 뒤에 멈춘다.
    private var pausesAfterRestart = false

    /// 서비스에 시계가 없는 동안(세션을 만들지 못했거나 다시 시작하는 중) 쓰는 시계.
    private var ownClock: WorkoutElapsedDisplay?
    /// 지금 세션이 시작되기 전까지 흐른 시간.
    private var earlierElapsed: TimeInterval = 0
    private var earlierActiveCalories = 0.0
    private var earlierBasalCalories = 0.0
    private var earlierHealthKitUUIDs: [UUID] = []
    private var hasMeasured = false
    /// 지금 경기가 시작된 뒤 한 번이라도 쟀는지. 앞 경기를 쟀더라도 기록이 멈춘 뒤에 시작한 경기는 점수만 센 경기다.
    private(set) var hasMeasuredMatch = false

    init(healthKit: WorkoutSessionService, access: WorkoutRecordingAccess? = nil, noticeStore: RecordingOffNoticeStore = .init()) {
        self.healthKit = healthKit
        self.access = access ?? .live(healthKit)
        self.noticeStore = noticeStore

        healthKit.$collectionState
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)

        healthKit.$elapsedDisplay
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.publishClock() }
            .store(in: &cancellables)

        healthKit.$isPaused
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] paused in
                guard let self, ownClock == nil else { return }
                isPaused = paused
            }
            .store(in: &cancellables)
    }

    // MARK: - 값

    /// 이 운동에서 심박·칼로리를 한 번이라도 쟀는지. false 면 0 은 "재지 못했다"는 뜻이다.
    var isMeasured: Bool {
        hasMeasured || healthKit.collectionState == .collecting
    }

    /// 지금 재고 있는지. `isMeasured` 와 달리 도중에 멈추거나 권한이 꺼지면 false 로 돌아간다.
    var isMeasuring: Bool {
        restartTask == nil && isAuthorized == true && healthKit.collectionState == .collecting
    }

    var activeCalories: Double {
        earlierActiveCalories + healthKit.currentCalories
    }

    var totalCalories: Double {
        activeCalories + earlierBasalCalories + healthKit.currentBasalCalories
    }

    /// 정지를 뺀 경과시간. 시계가 없으면(구버전 경로·HK 이벤트 전) 서비스의 틱 카운터로 폴백한다.
    func elapsedSeconds(at date: Date = Date()) -> TimeInterval {
        currentClock?.elapsed(at: date) ?? TimeInterval(healthKit.elapsedSeconds)
    }

    // MARK: - 시작

    /// 운동을 시작한다. 이미 시작했으면 그대로 두고, 시작에 실패해 있었으면 다시 시도한다 — 폰에서 새 경기를 시작할 때마다 불린다.
    /// 실패 안내를 닫았으면("점수만 세기") 저절로 다시 시도하지 않는다. 그사이 다른 앱으로 재고 있는 운동을 끊을 수 있다.
    func start(onStarted: @escaping () -> Void = {}) {
        guard endRequestedAt == nil else { return }
        guard startedAt == nil else {
            if state == .startFailed, notice == .startFailed { restart() }
            return
        }
        startedAt = Date()
        Task {
            await access.requestAuthorization()
            // 권한 창이 떠 있는 동안 운동을 끝냈으면 시작하지 않는다.
            guard endRequestedAt == nil else { return }
            updateAuthorization()
            // 권한이 없어도 세션은 시작한다. 수집은 실패하지만 지금까지처럼 운동 세션 자체는 돌아간다.
            startSession()
            onStarted()
        }
    }

    /// 새 경기가 시작됐다. 잰 적이 있는지를 경기마다 따로 보려고 비운다.
    func matchStarted() {
        hasMeasuredMatch = isMeasuring
    }

    /// 앱이 앞으로 나왔다. 워치 설정에서 권한을 켜고 돌아왔으면 그때부터 기록한다.
    func appBecameActive() {
        guard let wasAuthorized = isAuthorized, endRequestedAt == nil else { return }
        if !wasAuthorized, access.isAuthorized(), healthKit.collectionState != .collecting {
            isAuthorized = true
            noticeStore.reset()
            restart()
        } else {
            updateAuthorization()
        }
    }

    /// "다시 시도" · "다시 시작"
    func retry() {
        restart()
    }

    func dismissNotice() {
        notice = nil
    }

    func showHowToTurnOn() {
        notice = .howToTurnOn
    }

    private func updateAuthorization() {
        let authorized = access.isAuthorized()
        isAuthorized = authorized
        if authorized { noticeStore.reset() }
        refresh()
    }

    private func restart() {
        guard startedAt != nil, endRequestedAt == nil, restartTask == nil else { return }
        noteMeasurement()
        pausesAfterRestart = isPaused
        // 앞 세션을 정리하는 몇 초 동안에도 시간은 흘러야 한다.
        ownClock = currentClock ?? WorkoutElapsedDisplay(referenceDate: Date())
        restartTask = Task {
            let part = await access.stop()
            // 정리가 끝난 앞 구간을 더하고 서비스의 값을 비우는 일은 한 번에 한다. 사이에 끊기면 두 번 더해진다.
            earlierActiveCalories += healthKit.currentCalories
            earlierBasalCalories += healthKit.currentBasalCalories
            if let uuid = part?.healthKitUUID { earlierHealthKitUUIDs.append(uuid) }
            healthKit.resetLiveMetrics()
            restartTask = nil
            guard endRequestedAt == nil else { return }
            startSession()
        }
        notice = nil
        refresh()
    }

    private func startSession() {
        let previous = healthKit.elapsedDisplay
        access.start()
        if let started = healthKit.elapsedDisplay, started != previous {
            earlierElapsed = ownClock?.elapsed(at: started.referenceDate) ?? 0
            ownClock = nil
        } else if ownClock == nil {
            ownClock = WorkoutElapsedDisplay(referenceDate: Date())
        }
        publishClock()
        refresh()
    }

    // MARK: - 정지

    func pause() {
        if let ownClock {
            self.ownClock = ownClock.pausing(at: Date())
            pausesAfterRestart = true
            isPaused = true
            publishClock()
        } else {
            access.pause()
        }
    }

    func resume() {
        pausesAfterRestart = false
        if let ownClock {
            self.ownClock = ownClock.resuming(at: Date())
            isPaused = false
            publishClock()
        } else {
            access.resume()
        }
    }

    // MARK: - 종료

    /// 종료를 알린다. 마무리(`finish`)를 기다리는 동안 새 세션이 시작되지 않게 먼저 부른다.
    func requestEnd() {
        guard endRequestedAt == nil else { return }
        endRequestedAt = Date()
        notice = nil
    }

    /// 운동을 마무리하고 최종값을 돌려준다. 시작한 적이 없거나 이미 끝냈으면 nil.
    func finish() async -> WorkoutRecordingSummary? {
        await restartTask?.value
        noteMeasurement()
        let result = await access.stop()
        let endedAt = result?.endedAt ?? endRequestedAt ?? Date()
        // 서비스의 시계는 stop() 이 종료 시각에 멈춘다.
        guard let clock = ownClock ?? (result == nil ? nil : currentClock) else { return nil }
        ownClock = nil

        let uuid = result?.healthKitUUID ?? earlierHealthKitUUIDs.last
        let active = earlierActiveCalories + (result?.caloriesBurned ?? 0)
        let elapsed = Int(clock.elapsed(at: endedAt))
        return await WorkoutRecordingSummary(
            result: WorkoutResult(
                durationSeconds: result?.durationSeconds ?? elapsed,
                caloriesBurned: active,
                averageHeartRate: averageHeartRate(of: result, until: endedAt),
                totalCaloriesBurned: active + earlierBasalCalories + (result.map { $0.totalCaloriesBurned - $0.caloriesBurned } ?? 0),
                healthKitUUID: uuid,
                endedAt: endedAt
            ),
            elapsedSeconds: elapsed,
            isMeasured: hasMeasured,
            otherHealthKitUUIDs: earlierHealthKitUUIDs.filter { $0 != uuid }
        )
    }

    /// 구간이 하나면 그 운동의 평균 그대로, 나뉘었으면 전체 시간의 평균을 다시 구한다.
    private func averageHeartRate(of result: WorkoutResult?, until end: Date) async -> Double? {
        guard !earlierHealthKitUUIDs.isEmpty, let startedAt else { return result?.averageHeartRate }
        return await healthKit.averageHeartRate(from: startedAt, to: end)
    }

    // MARK: - 상태

    private var currentClock: WorkoutElapsedDisplay? {
        if let ownClock { return ownClock }
        guard earlierElapsed > 0, let display = healthKit.elapsedDisplay else { return healthKit.elapsedDisplay }
        return WorkoutElapsedDisplay(referenceDate: display.referenceDate.addingTimeInterval(-earlierElapsed), pausedAt: display.pausedAt)
    }

    private func publishClock() {
        clock = currentClock
    }

    private func noteMeasurement() {
        if [.collecting, .interrupted].contains(healthKit.collectionState) { hasMeasured = true }
        if isMeasuring { hasMeasuredMatch = true }
    }

    private func refresh() {
        noteMeasurement()
        guard endRequestedAt == nil else { return }
        let collection = restartTask == nil ? healthKit.collectionState : .starting
        applyPauseAfterRestart(collection)

        let new = WorkoutRecordingState.resolve(isAuthorized: isAuthorized, collection: collection)
        guard new != state else { return }
        state = new
        switch new {
        case .permissionOff:
            if noticeStore.consume() { notice = .permissionOff }
        case .startFailed:
            notice = .startFailed
        case .recording:
            notice = nil
        case .preparing, .interrupted:
            break // 도중에 멈춘 것은 점수 화면을 막지 않고 옆 화면에서만 알린다.
        }
    }

    private func applyPauseAfterRestart(_ collection: WorkoutCollectionState) {
        guard pausesAfterRestart, ownClock == nil, collection != .idle, collection != .starting else { return }
        pausesAfterRestart = false
        access.pause()
    }
}
