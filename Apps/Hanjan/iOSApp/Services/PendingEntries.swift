import Foundation

/// 술자리를 아직 모르거나, 진행 중인 술자리와 시간이 겹치는지 확인되지 않아 기다리는 메시지.
struct PendingEntries {
    /// 겹친다고 확인되지 않은 술자리. 시작만 와서는 정말 다른 자리인지, 언제 끝났는지 모르므로 종료가 올 때까지 둔다.
    private struct Held: Codable {
        var session: LiveSession
        var heldAt: Date
        /// 이 술자리보다 나중에 시작한, 그때 진행 중이던 술자리. 있으면 이미 끝났을 수 있으므로 진행 중인 술자리로 띄우지 않는다.
        var laterSessionId: UUID?
    }

    /// 종료 메시지가 오지 않을 때 기다리는 시간. 밀린 메시지는 한꺼번에 오므로 이만큼 조용하면 더 오지 않는다고 본다.
    static let holdInterval: TimeInterval = 600

    private let defaults: UserDefaults
    private let key = "pendingSessionEntries"
    private var ledgers: [UUID: DrinkLedger]
    private var endings: [UUID: Date]
    private var held: [Held]
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        ledgers = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([UUID: DrinkLedger].self, from: $0) } ?? [:]
        endings = defaults.data(forKey: "pendingSessionEndings").flatMap { try? JSONDecoder().decode([UUID: Date].self, from: $0) } ?? [:]
        held = defaults.data(forKey: "pendingSessions").flatMap { try? JSONDecoder().decode([Held].self, from: $0) } ?? []
    }

    mutating func hold(_ session: LiveSession, at date: Date, laterSessionId: UUID?) {
        held.append(Held(session: session, heldAt: date, laterSessionId: laterSessionId)); persist()
    }

    func session(owning id: UUID) -> LiveSession? {
        held.first { $0.session.owns(sessionId: id) }?.session
    }

    func laterSessionId(than id: UUID) -> UUID? {
        held.first { $0.session.owns(sessionId: id) }?.laterSessionId
    }

    /// 이제 처리할 술자리를 모두 꺼낸다. 끝났을 술자리는 한동안 조용했을 때, 아직 진행 중일 술자리는 `isFree` 일 때 나온다.
    mutating func takeReadySessions(now: Date, isFree: Bool) -> [LiveSession] {
        let ready = held.filter {
            $0.session.shouldAutoEnd(now: now) ? now.timeIntervalSince($0.heldAt) >= Self.holdInterval : isFree && $0.laterSessionId == nil
        }
        guard !ready.isEmpty else { return [] }
        held.removeAll { item in ready.contains { $0.session.id == item.session.id } }
        persist()
        return ready.map(\.session)
    }

    mutating func add(_ entry: DrinkEntry) {
        var ledger = ledgers[entry.sessionId] ?? DrinkLedger()
        ledger.add(entry); ledgers[entry.sessionId] = ledger; persist()
    }

    mutating func remove(_ id: UUID, sessionId: UUID) {
        var ledger = ledgers[sessionId] ?? DrinkLedger()
        ledger.remove(id: id); ledgers[sessionId] = ledger; persist()
    }

    mutating func end(sessionId: UUID, at date: Date) {
        endings[sessionId] = endings[sessionId] ?? date
        persist()
    }

    mutating func merge(into session: inout LiveSession) {
        for id in session.mergedSessionIds.union([session.id]) {
            if let ledger = ledgers.removeValue(forKey: id) { session.ledger.merge(ledger) }
            if let ended = endings.removeValue(forKey: id) { session.endedAt = session.endedAt ?? ended }
            while let index = held.firstIndex(where: { $0.session.owns(sessionId: id) }) {
                session = session.merging(held.remove(at: index).session)
            }
        }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(ledgers) { defaults.set(data, forKey: key) }
        if let data = try? JSONEncoder().encode(endings) { defaults.set(data, forKey: "pendingSessionEndings") }
        if let data = try? JSONEncoder().encode(held) { defaults.set(data, forKey: "pendingSessions") }
    }
}
