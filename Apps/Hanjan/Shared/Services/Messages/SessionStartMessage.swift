import ConnectivityCore
import Foundation

nonisolated struct SessionStartMessage: ConnectivityMessage, Codable, Equatable, Sendable {
    static let messageType = "hanjan.SessionStartMessage"
    let session: LiveSession
    /// 보낸 기기가 최근에 끝낸 술자리(`RecentEnds`). 종료 메시지보다 이 메시지가 먼저 와도 앞 술자리와 섞지 않게 한다. 예전 빌드가 보낸 값에는 없다.
    let recentEnds: [LiveSession]?
    init(session: LiveSession, recentEnds: [LiveSession]? = nil) {
        self.session = session; self.recentEnds = recentEnds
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
