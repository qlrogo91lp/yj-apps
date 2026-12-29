import ConnectivityCore
import Foundation

nonisolated struct SessionStateMessage: ConnectivityMessage, Codable, Equatable, Sendable {
    static let messageType = "hanjan.SessionStateMessage"
    let session: LiveSession?
    /// `session` 이 없을 때 어느 술자리가 끝났는지(합쳐진 id 포함). 예전 빌드가 보낸 값에는 없다.
    let endedSessionIds: Set<UUID>?
    /// `SessionStartMessage.recentEnds` 와 같다.
    let recentEnds: [LiveSession]?
    init(session: LiveSession?, endedSessionIds: Set<UUID>? = nil, recentEnds: [LiveSession]? = nil) {
        self.session = session; self.endedSessionIds = endedSessionIds; self.recentEnds = recentEnds
    }

    static func ended(_ value: LiveSession) -> Self {
        Self(session: nil, endedSessionIds: value.mergedSessionIds.union([value.id]))
    }

    init?(from dictionary: [String: Any]) {
        guard let data = dictionary["payload"] as? Data, let value = try? JSONDecoder().decode(Self.self, from: data) else { return nil }
        self = value
    }

    func toDictionary() -> [String: Any] {
        guard let data = try? JSONEncoder().encode(self) else { return [:] }
        return ["type": Self.messageType, "payload": data]
    }
}
