import Foundation

nonisolated struct ToastSetting: Codable, Equatable, Sendable { let every: Int?; let changedAt: Date }
/// 짠 모드 동그라미. `filled` 는 이번 주기에서 마시지 않고 짠만 한 횟수이고, 다 차면 다음 누르기가 마실 차례다.
nonisolated struct ToastProgress: Codable, Equatable, Sendable {
    let filled: Int
    let total: Int
    var isDrinkTurn: Bool {
        filled == total
    }
}

nonisolated struct LiveSession: Identifiable, Codable, Equatable, Sendable {
    static let autoEndInterval: TimeInterval = 10800

    let id: UUID
    let startedAt: Date
    var endedAt: Date?
    var limit: Double
    var currentKindId: UUID
    var toast: ToastSetting
    var latitude: Double?
    var longitude: Double?
    var ledger: DrinkLedger
    /// absorbing 으로 이 세션에 합쳐진 다른 세션 id. 그 id 로 늦게 오는 메시지도 이 세션 것이다.
    var mergedSessionIds: Set<UUID>
    init(
        id: UUID,
        startedAt: Date,
        endedAt: Date? = nil,
        limit: Double,
        currentKindId: UUID,
        toast: ToastSetting? = nil,
        latitude: Double? = nil,
        longitude: Double? = nil,
        ledger: DrinkLedger = DrinkLedger(),
        mergedSessionIds: Set<UUID> = []
    ) {
        self.mergedSessionIds = mergedSessionIds
        self.id = id; self.startedAt = startedAt; self.endedAt = endedAt; self.limit = limit; self.currentKindId = currentKindId
        self.toast = toast ?? ToastSetting(every: nil, changedAt: startedAt); self.latitude = latitude; self.longitude = longitude; self
            .ledger = ledger
    }

    mutating func setToast(every: Int?, at: Date) {
        toast = ToastSetting(every: every, changedAt: at)
    }

    var toastProgress: ToastProgress? {
        guard let every = toast.every, every > 0 else { return nil }
        return ToastProgress(filled: ledger.activeEntries.count(where: { $0.loggedAt > toast.changedAt }) % every, total: every - 1)
    }

    func makeEntry(id: UUID, at: Date, kind: DrinkKind, source: DrinkEntry.Source) -> DrinkEntry {
        DrinkEntry(
            id: id,
            sessionId: self.id,
            kindId: kind.id,
            kindName: kind.name,
            alcoholGrams: kind.alcoholGrams,
            loggedAt: at,
            source: source,
            isToastOnly: toastProgress.map { !$0.isDrinkTurn } ?? false
        )
    }

    /// 이 세션 id 이거나 이 세션에 합쳐진 세션 id 면 true.
    func owns(sessionId: UUID) -> Bool {
        sessionId == id || mergedSessionIds.contains(sessionId)
    }

    var lastActivityAt: Date {
        ledger.last?.loggedAt ?? startedAt
    }

    var allIds: Set<UUID> {
        mergedSessionIds.union([id])
    }

    /// 열려 있었던 것이 확인된 마지막 시각.
    var lastOpenAt: Date {
        max(lastActivityAt, endedAt ?? lastActivityAt)
    }

    /// 둘 중 하나가 다른 하나를 이미 합쳤으면 true.
    func isSameSession(as other: LiveSession) -> Bool {
        owns(sessionId: other.id) || other.owns(sessionId: id)
    }

    /// 이 술자리가, 진행 중인 `current` 가 시작한 뒤에도 열려 있었던 것이 확인되면 true. 같은 술자리를 두 기기에서 각각 시작한 경우다.
    /// 시작 · 잔 · 종료 시각 중 하나라도 `current` 의 시작 이후여야 한다. 먼저 시작한 술자리는 이미 끝났는데 종료가 아직 안 왔을 수 있다.
    func wasOpen(alongside current: LiveSession) -> Bool {
        lastOpenAt >= current.startedAt &&
            current.lastActivityAt.addingTimeInterval(Self.autoEndInterval) >= startedAt
    }

    func shouldAutoEnd(now: Date) -> Bool {
        now.timeIntervalSince(lastActivityAt) >= Self.autoEndInterval
    }

    func merging(_ other: LiveSession) -> LiveSession {
        var result = self; result.ledger.merge(other.ledger); result.endedAt = endedAt ?? other.endedAt
        result.latitude = latitude ?? other.latitude; result.longitude = longitude ?? other.longitude
        if other.toast.changedAt > toast.changedAt { result.toast = other.toast }
        result.mergedSessionIds.formUnion(other.mergedSessionIds)
        if other.id != id { result.mergedSessionIds.insert(other.id) }
        return result
    }

    func absorbing(_ other: LiveSession) -> LiveSession {
        let earlier = startedAt <= other.startedAt ? self : other
        let later = startedAt <= other.startedAt ? other : self
        return earlier.merging(later)
    }

    /// 상대 기기가 보낸 같은 술자리를 합친다. 두 기기가 같은 id 와 시작 시각을 쓰도록, 처음 합칠 때는 먼저 시작한 쪽을 남긴다.
    func joining(_ incoming: LiveSession) -> LiveSession {
        owns(sessionId: incoming.id) ? merging(incoming) : absorbing(incoming)
    }
}
