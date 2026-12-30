/// 운동 기록을 실제로 모으고 있는지. `isWorkoutActive` 는 세션 상태만 따라가므로
/// 쓰기 권한이 없어 수집이 실패해도 true 가 된다 — 실패를 알려면 이 값을 본다.
public enum WorkoutCollectionState: Equatable, Sendable {
    /// 시작한 적이 없거나 종료했다.
    case idle
    /// 세션을 만들고 수집 시작의 결과를 기다린다.
    case starting
    case collecting
    /// 수집을 시작하지 못했다 (세션 생성 실패, 권한 없음 등).
    case failedToStart
    /// 모으던 중에 앱이 요청하지 않았는데 멈췄다.
    case interrupted

    /// 실패를 받았을 때의 다음 상태. 이미 끝난 운동의 늦은 실패는 무시한다.
    func failing() -> Self {
        switch self {
        case .starting: .failedToStart
        case .collecting: .interrupted
        case .idle, .failedToStart, .interrupted: self
        }
    }
}
