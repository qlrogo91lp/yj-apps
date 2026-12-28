import Foundation

/// 마신 잔이 0잔이라 기록에 남기지 않은 술자리. 끊겨 있던 워치의 잔이 나중에 오면 이 정보로 기록을 만든다. 최근 20개.
struct EmptySessions {
    private let defaults: UserDefaults
    private let key = "emptyEndedSessions"
    private var sessions: [LiveSession]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        sessions = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([LiveSession].self, from: $0) } ?? []
    }

    func session(owning id: UUID) -> LiveSession? {
        sessions.first { $0.owns(sessionId: id) }
    }

    mutating func keep(_ session: LiveSession) {
        sessions.removeAll { $0.id == session.id }
        sessions = Array((sessions + [session]).suffix(20))
        persist()
    }

    mutating func remove(_ id: UUID) {
        sessions.removeAll { $0.id == id }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(sessions) { defaults.set(data, forKey: key) }
    }
}
