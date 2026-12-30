import WorkoutCore

/// 운동 기록이 되고 있는지, 아니면 왜 안 되는지. 점수 세기는 이 값과 무관하게 된다.
enum WorkoutRecordingState: Equatable {
    /// 권한 창의 답이나 수집 시작의 결과를 기다린다.
    case preparing
    case recording
    /// 건강 권한에서 운동 쓰기가 꺼져 있다.
    case permissionOff
    /// 권한은 있는데 시작하지 못했다.
    case startFailed
    /// 기록하던 중에 멈췄다.
    case interrupted

    /// - Parameter isAuthorized: 권한 창이 끝나기 전에는 nil.
    static func resolve(isAuthorized: Bool?, collection: WorkoutCollectionState) -> Self {
        guard let isAuthorized else { return .preparing }
        // 권한이 없으면 수집은 어차피 실패한다. 결과를 기다리지 않고 까닭을 먼저 알린다.
        guard isAuthorized else { return .permissionOff }
        return switch collection {
        case .idle, .starting: .preparing
        case .collecting: .recording
        case .failedToStart: .startFailed
        case .interrupted: .interrupted
        }
    }
}

/// 기록이 안 될 때 화면 위에 띄우는 안내.
enum WorkoutRecordingNotice: String, Identifiable {
    case permissionOff
    case startFailed
    case howToTurnOn

    var id: String {
        rawValue
    }
}
