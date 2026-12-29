import Combine
import ConnectivityCore
import Foundation
import WidgetKit

@MainActor final class WatchSessionStore: ObservableObject {
    @Published private(set) var session: LiveSession?
    @Published private(set) var kinds: [DrinkKind]
    @Published private(set) var limit: Double
    private let defaults: UserDefaults
    private let now: () -> Date
    private let send: (any ConnectivityMessage, Delivery) -> Void
    private let location: WatchLocationService?
    private let haptics: WatchHaptics?
    private let sessionKey = "hanjan.watch.session"
    /// 잔이나 취소를 마지막으로 누른 시각. 취소한 잔은 장부에 시각이 남지 않아 따로 적어 둔다.
    private let lastUsedKey = "hanjan.watch.lastUsedAt"
    private let configKey = "hanjan.watch.config"
    private let recentEnds: RecentEnds
    private let endedKey = "hanjan.watch.endedSessionIds"

    convenience init(connectivity: ConnectivityService, now: @escaping () -> Date = Date.init) {
        self.init(defaults: UserDefaults(suiteName: SessionSnapshotStore.appGroup) ?? .standard, now: now,
                  send: { message, delivery in connectivity.send(message, via: delivery) },
                  location: WatchLocationService(), haptics: WatchHaptics())
        connectivity.onReceive(SessionStartMessage.self) { [weak self] in self?.receive($0) }
        connectivity.onReceive(SessionEndMessage.self) { [weak self] in self?.receive($0) }
        connectivity.onReceive(EntryAddMessage.self) { [weak self] in self?.receive($0) }
        connectivity.onReceive(EntryRemoveMessage.self) { [weak self] in self?.receive($0) }
        connectivity.onReceive(SessionStateMessage.self) { [weak self] in self?.receive($0) }
        connectivity.onReceive(ConfigMessage.self) { [weak self] in self?.receive($0) }
    }

    init(defaults: UserDefaults, now: @escaping () -> Date = Date.init,
         send: @escaping (any ConnectivityMessage, Delivery) -> Void = { _, _ in },
         location: WatchLocationService? = nil, haptics: WatchHaptics? = nil)
    {
        self.defaults = defaults; self.now = now; self.send = send; self.location = location; self.haptics = haptics
        recentEnds = RecentEnds(defaults: defaults, key: "hanjan.watch.recentEnds")
        let decoder = JSONDecoder()
        let config = defaults.data(forKey: configKey).flatMap { try? decoder.decode(ConfigMessage.self, from: $0) }
        kinds = config?.kinds ?? DrinkPresets.all
        limit = config.map { max(1, $0.limit) } ?? 8
        session = defaults.data(forKey: sessionKey).flatMap { try? decoder.decode(LiveSession.self, from: $0) }
    }

    func start() {
        guard session == nil else { return }
        let current = LiveSession(id: UUID(), startedAt: now(), limit: limit, currentKindId: (kinds.first ?? DrinkPresets.soju).id)
        session = current
        publish(SessionStartMessage(session: current, recentEnds: recentEnds.sessions))
        let currentID = current.id
        location?.request { [weak self] latitude, longitude in
            guard let self, var current = session, current.id == currentID else { return }
            current.latitude = latitude; current.longitude = longitude; session = current
            publishState()
        }
    }

    func tapMain() {
        guard var current = session, let kind = kinds.first(where: { $0.id == current.currentKindId }) else { return }
        let previous = LimitLevel.of(equivalent: current.ledger.sojuEquivalent(), limit: current.limit)
        let entry = current.makeEntry(id: UUID(), at: now(), kind: kind, source: .watch)
        current.ledger.add(entry); session = current
        defaults.set(entry.loggedAt, forKey: lastUsedKey)
        haptics?.click()
        let next = LimitLevel.of(equivalent: current.ledger.sojuEquivalent(), limit: current.limit)
        if let crossed = LimitLevel.crossed(from: previous, to: next) { haptics?.alert(crossed) }
        publish(EntryAddMessage(entry: entry))
    }

    func undo() {
        guard var current = session, let last = current.ledger.last else { return }
        current.ledger.remove(id: last.id); session = current
        defaults.set(now(), forKey: lastUsedKey)
        publish(EntryRemoveMessage(sessionId: current.id, entryId: last.id))
    }

    func cycleToast() {
        guard var current = session else { return }
        let next: Int? = current.toast.every == nil ? 2 : nil
        current.setToast(every: next, at: now()); session = current; publishState()
    }

    func selectKind(_ id: UUID) {
        guard kinds.contains(where: { $0.id == id }), var current = session else { return }
        current.currentKindId = id; session = current; publishState()
    }

    func end() {
        finish(at: now())
    }

    func tick() {
        if let current = session, current.shouldAutoEnd(now: now()) { finish(at: current.lastActivityAt) }
    }

    private func finish(at date: Date) {
        guard var current = session else { return }
        current.endedAt = date
        for id in current.allIds {
            rememberEnded(id)
        }
        recentEnds.add(current)
        session = nil; publish(SessionEndMessage(sessionId: current.id, endedAt: date))
    }

    func receive(_ message: SessionStartMessage) {
        receiveRecentEnds(message.recentEnds); merge(message.session, phoneEnds: message.recentEnds)
    }

    func receive(_ message: SessionStateMessage) {
        receiveRecentEnds(message.recentEnds)
        guard let incoming = message.session else { endFinished(message.endedSessionIds ?? []); return }
        merge(incoming, phoneEnds: message.recentEnds)
    }

    func receive(_ message: SessionEndMessage) {
        endFinished([message.sessionId])
    }

    private func receiveRecentEnds(_ ended: [LiveSession]?) {
        let ids = Set((ended ?? []).flatMap(\.allIds)).subtracting(endedIds)
        if !ids.isEmpty { endFinished(ids) }
    }

    /// 끝났다고 알려 온 술자리일 때만 지운다. 워치가 켜질 때마다 예전 값을 다시 읽으므로, id 가 없거나 다른 술자리면 그대로 둔다.
    private func endFinished(_ ids: Set<UUID>) {
        for id in ids {
            rememberEnded(id)
        }
        guard let current = session, ids.contains(where: current.owns) else { return }
        for id in current.allIds {
            rememberEnded(id)
        }
        session = nil; persist()
    }

    func receive(_ message: EntryAddMessage) {
        guard var current = session, current.owns(sessionId: message.entry.sessionId) else { return }
        current.ledger.add(message.entry); session = current; persist()
    }

    func receive(_ message: EntryRemoveMessage) {
        guard var current = session, current.owns(sessionId: message.sessionId) else { return }
        current.ledger.remove(id: message.entryId); session = current; persist()
    }

    func receive(_ message: ConfigMessage) {
        kinds = message.kinds; limit = max(1, message.limit)
        if let data = try? JSONEncoder().encode(message) { defaults.set(data, forKey: configKey) }
        persist()
    }

    private var endedIds: Set<UUID> {
        Set((defaults.stringArray(forKey: endedKey) ?? []).compactMap(UUID.init(uuidString:)))
    }

    private func rememberEnded(_ id: UUID) {
        var ids = defaults.stringArray(forKey: endedKey) ?? []
        ids.removeAll { $0 == id.uuidString }
        ids.append(id.uuidString)
        defaults.set(Array(ids.suffix(20)), forKey: endedKey)
    }

    private func merge(_ incoming: LiveSession, phoneEnds: [LiveSession]?) {
        guard incoming.endedAt == nil, !endedIds.contains(incoming.id) else { return }
        guard let current = session else { session = incoming; persist(); return }
        let isSame = current.isSameSession(as: incoming)
        // 먼저 끝난 iPhone 술자리일 수 있으면 버린다. 아직 이어지고 있다면 다음 잔의 상태로 알 수 있고, iPhone 은 이 술자리를 받고 스스로 합친다.
        guard isSame || (incoming.wasOpen(alongside: current) && !willEndOnPhone(incoming)) else { return }
        if !isSame, let endedAt = endOnPhone(of: current, before: incoming, among: phoneEnds ?? []) {
            finish(at: endedAt)
            session = incoming; persist()
            return
        }
        let merged = current.joining(incoming)
        session = merged
        // iPhone 은 이 술자리가 먼저 끝났는지 몰라 기다리고 있을 수 있다. 아직 진행 중이라 합쳤다고 알린다.
        if merged.allIds != current.allIds { publishState() } else { persist() }
    }

    /// iPhone 이 `next` 를 시작하기 전에 끝낸 술자리와 `current` 가 겹쳤고 그 뒤로 워치를 쓰지 않았으면 같은 술자리다. 그 종료 시각을 돌려준다.
    private func endOnPhone(of current: LiveSession, before next: LiveSession, among phoneEnds: [LiveSession]) -> Date? {
        let lastUsedAt = max(current.lastActivityAt, defaults.object(forKey: lastUsedKey) as? Date ?? current.startedAt)
        return phoneEnds.filter { $0.wasOpen(alongside: current) }.compactMap(\.endedAt)
            .filter { $0 >= lastUsedAt && $0 < next.startedAt }.max()
    }

    /// 이 워치에서 끝낸 술자리가 섞였거나 그것과 겹친 iPhone 술자리. 종료를 받으면 iPhone 에서도 끝나므로 지금 술자리에 합치지 않는다.
    private func willEndOnPhone(_ incoming: LiveSession) -> Bool {
        !endedIds.isDisjoint(with: incoming.allIds) || recentEnds.sessions.contains { $0.wasOpen(alongside: incoming) }
    }

    private func publish(_ event: any ConnectivityMessage) {
        send(event, .reliable); publishState()
    }

    private func publishState() {
        persist(); send(SessionStateMessage(session: session, recentEnds: recentEnds.sessions), .context)
    }

    private func persist() {
        if let session, let data = try? JSONEncoder().encode(session) {
            defaults.set(data, forKey: sessionKey)
        } else {
            defaults.removeObject(forKey: sessionKey)
        }
        let name = kinds.first(where: { $0.id == session?.currentKindId })?.name ?? ""
        SessionSnapshotStore.write(SessionSnapshot(session: session, kindName: name))
        WidgetCenter.shared.reloadAllTimelines()
    }
}
