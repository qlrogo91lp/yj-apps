import Foundation
import SwiftData

@MainActor final class SessionArchive {
    private let context: ModelContext
    private let defaults: UserDefaults
    private let deletedKey = "deletedSessionIds"
    init(context: ModelContext, defaults: UserDefaults = .standard) {
        self.context = context
        self.defaults = defaults
    }

    private var deletedIds: Set<UUID> {
        Set((defaults.stringArray(forKey: deletedKey) ?? []).compactMap(UUID.init(uuidString:)))
    }

    /// 저장된 별칭까지 수집할 수 있도록 기록을 삭제하기 전에 호출한다.
    func markDeleted(sessionId: UUID) {
        var ids = deletedIds
        ids.insert(sessionId)
        if let record = try? record(owning: sessionId) {
            ids.insert(record.id)
            ids.formUnion(record.mergedSessionIds)
        }
        defaults.set(ids.map(\.uuidString).sorted(), forKey: deletedKey)
    }

    func record(owning id: UUID) throws -> SessionRecord? {
        try context.fetch(FetchDescriptor<SessionRecord>()).first { $0.owns(sessionId: id) }
    }

    /// 0잔으로 끝난 술자리의 기록을 지운다. 삭제 이력에는 올리지 않는다 — 늦게 온 잔으로 다시 만들 수 있어야 한다.
    func discard(_ record: SessionRecord) throws {
        context.delete(record)
        try context.save()
    }

    func save(_ session: LiveSession) throws {
        let ids = session.mergedSessionIds.union([session.id])
        guard deletedIds.isDisjoint(with: ids) else { return }
        let matches = try context.fetch(FetchDescriptor<SessionRecord>()).filter { record in
            ids.contains(where: { record.owns(sessionId: $0) }) || session.owns(sessionId: record.id)
        }
        guard matches.allSatisfy({ deletedIds.isDisjoint(with: $0.mergedSessionIds.union([$0.id])) }) else { return }
        let record = matches.first(where: { $0.id == session.id }) ?? matches.first ?? SessionRecord(id: session.id, startedAt: session.startedAt)
        if record.modelContext == nil { context.insert(record) }
        var merged = session
        if record.id != session.id, record.owns(sessionId: session.id) {
            merged = LiveSession(id: record.id, startedAt: record.startedAt, endedAt: record.endedAt, limit: record.limit,
                                 currentKindId: session.currentKindId, toast: session.toast, latitude: session.latitude,
                                 longitude: session.longitude, ledger: session.ledger,
                                 mergedSessionIds: record.mergedSessionIds.union(session.mergedSessionIds))
        }
        // 이미 끝난 기록에 있던 잔은 그 종료 시각에 반영돼 있다. 그 뒤에 처음 들어온 잔만 종료 시각을 늦출 수 있다.
        let settledEnd = matches.compactMap(\.endedAt).max()
        let settledIds = Set(matches.filter { $0.endedAt != nil }.flatMap { ($0.entries ?? []).map(\.id) })
        var ledger = record.ledger
        ledger.merge(session.ledger)
        for old in matches {
            if old !== record { ledger.merge(old.ledger) }
            merged.mergedSessionIds.formUnion(old.mergedSessionIds)
            if old.id != merged.id { merged.mergedSessionIds.insert(old.id) }
            merged.latitude = merged.latitude ?? old.latitude
            merged.longitude = merged.longitude ?? old.longitude
        }
        merged.ledger = ledger
        merged.endedAt = Self.endedAt(settledEnd ?? merged.endedAt, covering: ledger.activeEntries.filter { !settledIds.contains($0.id) })
        // iCloud 로 합계만 먼저 받은 기록은, 아직 못 받은 잔의 몫을 합계에 남긴다. 겹친 기록은 같은 잔을 가질 수 있어 더하지 않는다.
        let missingGrams = matches.map { $0.unsyncedGrams(afterMerging: ledger) }.max() ?? 0
        for duplicate in matches where duplicate !== record {
            context.delete(duplicate)
        }
        record.apply(merged)
        record.totalGrams += missingGrams
        let existing = record.entries ?? []
        let active = Set(ledger.activeEntries.map(\.id))
        for item in existing where !active.contains(item.id) {
            context.delete(item)
        }
        let existingIds = Set(existing.map(\.id))
        for item in ledger.activeEntries where !existingIds.contains(item.id) {
            let entry = EntryRecord(id: item.id, kindId: item.kindId, kindName: item.kindName,
                                    alcoholGrams: item.alcoholGrams, loggedAt: item.loggedAt,
                                    source: item.source.rawValue, isToastOnly: item.isToastOnly, session: record)
            context.insert(entry)
        }
        try context.save()
    }

    /// 끝난 뒤에 늦게 온 잔이 있으면 종료 시각을 마지막 잔에 맞춘다.
    private static func endedAt(_ ended: Date?, covering arrivals: [DrinkEntry]) -> Date? {
        ended.map { max($0, arrivals.last?.loggedAt ?? $0) }
    }

    func seedPresetsIfNeeded() throws {
        let existing = try context.fetch(FetchDescriptor<DrinkKindRecord>())
        for kind in DrinkPresets.all where !existing.contains(where: { $0.id == kind.id }) {
            context.insert(DrinkKindRecord(id: kind.id, name: kind.name, abv: kind.abv, volumeML: kind.volumeML,
                                           isPreset: kind.isPreset, sortOrder: kind.sortOrder))
        }
        try context.save()
    }

    func kinds() throws -> [DrinkKind] {
        try context.fetch(FetchDescriptor<DrinkKindRecord>(sortBy: [SortDescriptor(\.sortOrder)])).map {
            DrinkKind(id: $0.id, name: $0.name, abv: $0.abv, volumeML: $0.volumeML, isPreset: $0.isPreset, sortOrder: $0.sortOrder)
        }
    }
}
