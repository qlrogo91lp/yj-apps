import ConnectivityCore
import Foundation

/// 워치 → 폰 워크아웃 메트릭 브로드캐스트 겸 경과시간 앵커.
/// 와이어 키는 앱에 있던 시절 포맷을 그대로 유지한다 (구버전 앱과 호환).
public struct WorkoutMetricsMessage: ConnectivityMessage {
    public static let messageType = "metrics"

    public let metrics: WorkoutMetrics
    /// 앵커 시점의 일시정지 여부. 구버전 워치는 이 키를 안 보내 false(진행 중)로 떨어진다.
    public let isPaused: Bool
    /// 심박·칼로리를 실제로 쟀는지. false 면 0 은 "0을 쟀다"가 아니라 "재지 못했다"는 뜻이다.
    /// 구버전 워치는 이 키를 안 보내 true 로 떨어진다.
    public let isMeasured: Bool
    /// 지금 재고 있는지. 도중에 멈춘 뒤에는 `isMeasured` 가 true 여도 false 다. 이 키가 없으면 `isMeasured` 와 같다.
    public let isMeasuring: Bool
    /// 발신 시각(Unix epoch). ConnectivityService가 스탬프하므로 발신 시엔 nil이고,
    /// 수신 시에만 값이 채워진다. 폰의 경과시간 보간(WorkoutAnchor)에 쓰인다.
    public let sentAt: TimeInterval?

    public init(metrics: WorkoutMetrics, isPaused: Bool = false, isMeasured: Bool = true, isMeasuring: Bool = true) {
        self.metrics = metrics
        self.isPaused = isPaused
        self.isMeasured = isMeasured
        self.isMeasuring = isMeasured && isMeasuring
        sentAt = nil
    }

    public init?(from dictionary: [String: Any]) {
        guard let elapsed = dictionary["elapsed"] as? TimeInterval else { return nil }
        let active = dictionary["calories"] as? Double ?? 0
        // 구버전 워치는 totalCalories를 안 보낸다 — 활동 칼로리로 폴백.
        let total = dictionary["totalCalories"] as? Double ?? active
        metrics = WorkoutMetrics(elapsedSeconds: elapsed,
                                 activeCalories: active,
                                 totalCalories: total,
                                 heartRate: dictionary["heartRate"] as? Double ?? 0)
        isPaused = dictionary["isPaused"] as? Bool ?? false
        let measured = dictionary["isMeasured"] as? Bool ?? true
        isMeasured = measured
        isMeasuring = dictionary["isMeasuring"] as? Bool ?? measured
        sentAt = dictionary["sentAt"] as? Double
    }

    public func toDictionary() -> [String: Any] {
        var dictionary: [String: Any] = ["elapsed": metrics.elapsedSeconds,
                                         "calories": metrics.activeCalories,
                                         "totalCalories": metrics.totalCalories,
                                         "heartRate": metrics.heartRate,
                                         "isPaused": isPaused]
        if !isMeasured { dictionary["isMeasured"] = false }
        if isMeasured, !isMeasuring { dictionary["isMeasuring"] = false }
        return dictionary
    }
}
