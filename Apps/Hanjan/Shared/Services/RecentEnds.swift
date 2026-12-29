import Foundation

/// 이 기기에서 최근에 끝낸 술자리. 다음 술자리를 알릴 때 함께 보내, 앞 술자리의 소식이 늦어도 둘이 섞이지 않게 한다.
nonisolated struct RecentEnds {
    private static let limit = 5

    private let defaults: UserDefaults
    private let key: String

    init(defaults: UserDefaults, key: String) {
        self.defaults = defaults; self.key = key
    }

    var sessions: [LiveSession] {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([LiveSession].self, from: $0) } ?? []
    }

    /// 메시지가 커지지 않게 잔은 빼고 남긴다. 잔은 따로 보낸 메시지로 도착한다.
    func add(_ ended: LiveSession) {
        var value = ended
        value.ledger = DrinkLedger()
        let recent = sessions.filter { $0.id != value.id } + [value]
        if let data = try? JSONEncoder().encode(Array(recent.suffix(Self.limit))) { defaults.set(data, forKey: key) }
    }
}
