import Combine
import ConnectivityCore
import Foundation

@MainActor final class PhoneSessionStore: ObservableObject {
    @Published private(set) var session: LiveSession? {
        didSet {
            if let session, let data = try? JSONEncoder().encode(session) {
                defaults.set(data, forKey: "phoneLiveSession")
            } else {
                defaults.removeObject(forKey: "phoneLiveSession")
            }
        }
    }

    var onChange: ((LiveSession?) -> Void)?
    /// 끝난 술자리가 기록으로 남았을 때 그 기록의 id 를 알린다. 마신 잔이 0잔이면 부르지 않는다.
    var onRecordEnded: ((UUID) -> Void)?
    private let defaults: UserDefaults
    private let endedKey = "hanjan.phone.endedSessionIds"
    private let connectivity: ConnectivityService
    private let archive: SessionArchive
    private let settings: AppSettings
    private let now: () -> Date
    private let location = PhoneLocationService()
    private let notifier = LimitNotifier()
    private let reminder: any ReviewScheduling
    private var pending: PendingEntries
    private var empties: EmptySessions

    init(connectivity: ConnectivityService, archive: SessionArchive, settings: AppSettings, now: @escaping () -> Date = Date.init,
         defaults: UserDefaults = .standard, reminder: (any ReviewScheduling)? = nil)
    {
        self.reminder = reminder ?? ReviewReminder()
        self.connectivity = connectivity; self.archive = archive; self.settings = settings; self.now = now; self.defaults = defaults
        pending = PendingEntries(defaults: defaults)
        empties = EmptySessions(defaults: defaults)
        session = defaults.data(forKey: "phoneLiveSession").flatMap { try? JSONDecoder().decode(LiveSession.self, from: $0) }
        connectivity.onReceive(SessionStartMessage.self) { [weak self] in self?.receive($0.session) }
        connectivity.onReceive(SessionStateMessage.self) { [weak self] in if let value = $0.session { self?.receive(value) } }
        connectivity.onReceive(EntryAddMessage.self) { [weak self] in self?.receiveEntry($0.entry) }
        connectivity.onReceive(EntryRemoveMessage.self) { [weak self] in self?.receiveRemoval(sessionId: $0.sessionId, entryId: $0.entryId) }
        connectivity.onReceive(SessionEndMessage.self) { [weak self] in self?.receiveEnd($0) }
    }

    var kinds: [DrinkKind] {
        (try? archive.kinds()).flatMap { $0.isEmpty ? nil : $0 } ?? DrinkPresets.all
    }

    func start() {
        guard session == nil else { return }
        let value = LiveSession(id: UUID(), startedAt: now(), limit: settings.limit, currentKindId: kinds.first?.id ?? DrinkPresets.soju.id)
        session = value
        connectivity.send(SessionStartMessage(session: value), via: .reliable)
        changed(previous: .normal)
        location.request { [weak self] latitude, longitude in
            guard let self, var current = session, current.id == value.id else { return }
            current.latitude = latitude; current.longitude = longitude; session = current
            changed(previous: level(current))
        }
    }

    func tapMain() {
        guard var current = session else { return }
        let before = level(current)
        let kind = kinds.first { $0.id == current.currentKindId } ?? DrinkPresets.soju
        let entry = current.makeEntry(id: UUID(), at: now(), kind: kind, source: .phone)
        current.ledger.add(entry); session = current
        connectivity.send(EntryAddMessage(entry: entry), via: .reliable)
        changed(previous: before)
    }

    func undo() {
        guard var current = session, let last = current.ledger.last else { return }
        let before = level(current); current.ledger.remove(id: last.id); session = current
        connectivity.send(EntryRemoveMessage(sessionId: current.id, entryId: last.id), via: .reliable)
        changed(previous: before)
    }

    func cycleToast() {
        guard var current = session else { return }
        let next: Int? = current.toast.every == nil ? 2 : nil
        current.setToast(every: next, at: now()); session = current; changed(previous: level(current))
    }

    func selectKind(_ id: UUID) {
        guard var current = session, kinds.contains(where: { $0.id == id }) else { return }
        current.currentKindId = id; session = current; changed(previous: level(current))
    }

    func end() {
        finish(at: now())
    }

    func tick() {
        if let current = session, current.shouldAutoEnd(now: now()) { finish(at: current.lastActivityAt) }
        for var value in pending.takeReadySessions(now: now(), isFree: session == nil) {
            if value.shouldAutoEnd(now: now()) { value.endedAt = value.lastActivityAt }
            receive(value)
        }
    }

    func pushConfig() {
        connectivity.send(ConfigMessage(kinds: kinds, limit: settings.limit), via: .context)
    }

    private func finish(at date: Date) {
        guard var current = session else { return }
        current.endedAt = date
        for id in current.mergedSessionIds.union([current.id]) {
            rememberEnded(id)
        }
        connectivity.send(SessionEndMessage(sessionId: current.id, endedAt: date), via: .reliable)
        close(current)
        session = nil; connectivity.send(SessionStateMessage.ended(current), via: .context); onChange?(nil)
    }

    private func level(_ session: LiveSession) -> LimitLevel {
        .of(equivalent: session.ledger.sojuEquivalent(), limit: session.limit)
    }

    private enum Outcome { case kept, empty, deleted, failed }

    @discardableResult private func save(_ value: LiveSession) -> Bool {
        do { try archive.save(value); return true } catch { NSLog("한잔 저장 실패: %@", String(describing: error)); return false }
    }

    /// 끝난 술자리를 저장한다. 마신 잔이 0잔이면 그 술자리의 기록과 회고 알림을 지운다.
    /// 아직 안 온 잔이 있을 수 있는 기록과 사용자가 회고를 적은 기록은 0잔이어도 남긴다.
    @discardableResult private func store(ended value: LiveSession) -> Outcome {
        guard save(value) else { return .failed }
        guard let record = try? archive.record(owning: value.id) else { return .deleted }
        guard record.ledger.drinkEntries.isEmpty, record.totalGrams < 0.01, !archive.wasUnsynced(record),
              !AutoPlaceNames(defaults: defaults).isReviewed(record)
        else {
            if record.endedAt != nil { onRecordEnded?(record.id) }
            return .kept
        }
        var empty = value
        empty.endedAt = record.endedAt ?? value.endedAt
        empty.ledger.merge(record.ledger)
        empty.mergedSessionIds.formUnion(record.mergedSessionIds.union([record.id]).subtracting([value.id]))
        do {
            try archive.discard(record)
        } catch {
            NSLog("한잔 빈 기록 삭제 실패: %@", String(describing: error))
        }
        empties.keep(empty)
        for id in empty.mergedSessionIds.union([empty.id]) {
            reminder.cancel(sessionId: id)
        }
        return .empty
    }

    /// 저장하고, 기록이 남았으면 다음 날 회고 알림을 예약한다.
    @discardableResult private func close(_ value: LiveSession) -> Outcome {
        let outcome = store(ended: value)
        if outcome == .kept, settings.alertsEnabled, let endedAt = value.endedAt {
            reminder.schedule(sessionId: value.id, endedAt: endedAt)
        }
        return outcome
    }

    /// 0잔으로 끝낸 술자리에 늦게 온 변경을 반영한다. 마신 잔이 생기면 그때 기록을 만든다.
    private func updateEmpty(id: UUID, mutate: (inout LiveSession) -> Void) -> Bool {
        guard var value = empties.session(owning: id) else { return false }
        mutate(&value)
        // 저장에 실패해도 잃지 않게 먼저 남겨 두고, 기록으로 옮긴 뒤에 지운다.
        empties.keep(value)
        guard !value.ledger.drinkEntries.isEmpty else { return true }
        let outcome = close(value)
        if outcome == .kept || outcome == .deleted { empties.remove(value.id) }
        return true
    }

    private func changed(previous: LimitLevel) {
        guard let value = session else { return }
        connectivity.send(SessionStateMessage(session: value), via: .context)
        save(value)
        if settings.alertsEnabled, let crossed = LimitLevel.crossed(from: previous, to: level(value)) { notifier.notify(crossed) }
        onChange?(value)
    }

    func receive(_ incoming: LiveSession) {
        var incoming = incoming
        pending.merge(into: &incoming)
        if updateEmpty(id: incoming.id, mutate: { $0.ledger.merge(incoming.ledger) }) { return }
        if let record = try? archive.record(owning: incoming.id), let endedAt = record.endedAt {
            incoming.endedAt = endedAt
            store(ended: incoming)
            return
        }
        if incoming.endedAt != nil {
            rememberEnded(incoming.id)
            if !(session?.owns(sessionId: incoming.id) ?? false) { close(incoming) }
            return
        }
        guard !(defaults.stringArray(forKey: endedKey) ?? []).contains(incoming.id.uuidString) else { return }
        if let current = session, !current.owns(sessionId: incoming.id), !incoming.owns(sessionId: current.id), !current.overlaps(incoming) {
            // 다른 술자리다. 진행 중인 술자리는 그대로 두고, 종료가 오면 따로 저장한다.
            pending.hold(incoming, at: now())
            return
        }
        let old = session
        let before = old.map(level) ?? .normal
        if let current = session {
            session = current.owns(sessionId: incoming.id) || incoming.owns(sessionId: current.id)
                ? current.merging(incoming) : current.absorbing(incoming)
        } else { session = incoming }
        if session == old { return }
        if let ended = session?.endedAt { finish(at: ended) } else { changed(previous: before) }
    }

    func receiveEntry(_ entry: DrinkEntry) {
        if var current = session, current.owns(sessionId: entry.sessionId) {
            let before = level(current); let old = current.ledger; current.ledger.add(entry)
            guard old != current.ledger else { return }; session = current; changed(previous: before); return
        }
        if updateArchived(id: entry.sessionId, mutate: { $0.add(entry) }) { return }
        if updateEmpty(id: entry.sessionId, mutate: { $0.ledger.add(entry) }) { return }
        if !updateHeld(id: entry.sessionId, mutate: { $0.ledger.add(entry) }) { pending.add(entry) }
    }

    func receiveRemoval(sessionId: UUID, entryId: UUID) {
        if var current = session, current.owns(sessionId: sessionId) {
            let before = level(current); let old = current.ledger; current.ledger.remove(id: entryId)
            guard old != current.ledger else { return }; session = current; changed(previous: before); return
        }
        if updateArchived(id: sessionId, mutate: { $0.remove(id: entryId) }) { return }
        if updateEmpty(id: sessionId, mutate: { $0.ledger.remove(id: entryId) }) { return }
        if !updateHeld(id: sessionId, mutate: { $0.ledger.remove(id: entryId) }) { pending.remove(entryId, sessionId: sessionId) }
    }

    /// 기다리던 술자리에 변경을 더하고 다시 판단한다. 늦게 온 잔으로 진행 중인 술자리와 겹치는 것이 드러나면 합쳐진다.
    private func updateHeld(id: UUID, mutate: (inout LiveSession) -> Void) -> Bool {
        guard var value = pending.takeSession(owning: id) else { return false }
        mutate(&value)
        receive(value)
        return true
    }

    private func updateArchived(id: UUID, mutate: (inout DrinkLedger) -> Void) -> Bool {
        guard let record = try? archive.record(owning: id) else { return false }
        var ledger = record.ledger; mutate(&ledger)
        let value = LiveSession(id: record.id, startedAt: record.startedAt, endedAt: record.endedAt, limit: record.limit,
                                currentKindId: DrinkPresets.soju.id, latitude: record.latitude, longitude: record.longitude,
                                ledger: ledger, mergedSessionIds: record.mergedSessionIds)
        if value.endedAt == nil { save(value) } else { store(ended: value) }
        return true
    }

    private func rememberEnded(_ id: UUID) {
        var ids = defaults.stringArray(forKey: endedKey) ?? []
        ids.removeAll { $0 == id.uuidString }
        ids.append(id.uuidString)
        defaults.set(Array(ids.suffix(20)), forKey: endedKey)
    }

    func receiveEnd(_ message: SessionEndMessage) {
        rememberEnded(message.sessionId)
        if let current = session, current.owns(sessionId: message.sessionId) { finish(at: message.endedAt); return }
        if empties.session(owning: message.sessionId) != nil { return }
        guard let record = try? archive.record(owning: message.sessionId) else {
            if updateHeld(id: message.sessionId, mutate: { $0.endedAt = message.endedAt }) { return }
            pending.end(sessionId: message.sessionId, at: message.endedAt)
            return
        }
        guard record.endedAt == nil else { return }
        let value = LiveSession(id: record.id, startedAt: record.startedAt, endedAt: message.endedAt, limit: record.limit,
                                currentKindId: DrinkPresets.soju.id, latitude: record.latitude, longitude: record.longitude,
                                ledger: record.ledger, mergedSessionIds: record.mergedSessionIds)
        store(ended: value)
    }
}
