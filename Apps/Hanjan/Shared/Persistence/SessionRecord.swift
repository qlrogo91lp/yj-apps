import Foundation
import SwiftData

@Model final class SessionRecord {
    var id: UUID = UUID()
    var startedAt: Date = Date()
    var endedAt: Date?
    var limit: Double = 8
    var toastOnlyCount: Int = 0
    @Attribute(.allowsCloudEncryption) var latitude: Double?
    @Attribute(.allowsCloudEncryption) var longitude: Double?
    @Attribute(.allowsCloudEncryption) var placeName: String?
    @Attribute(.allowsCloudEncryption) var condition: Int?
    @Attribute(.allowsCloudEncryption) var memo: String?
    var totalGrams: Double = 0
    /// 삭제된 잔 id (쉼표 구분 UUID). CloudKit 호환을 위해 문자열로 둔다
    var removedEntryIdsText: String = ""
    /// 이 기록에 합쳐진 세션 id (쉼표 구분 UUID)
    var mergedSessionIdsText: String = ""
    @Relationship(deleteRule: .cascade, inverse: \EntryRecord.session) var entries: [EntryRecord]?
    @Relationship(inverse: \CompanionRecord.sessions) var companions: [CompanionRecord]?
    init(id: UUID = UUID(), startedAt: Date = Date(), endedAt: Date? = nil, limit: Double = 8) {
        self.id = id; self.startedAt = startedAt; self.endedAt = endedAt; self.limit = limit
    }

    func apply(_ session: LiveSession) {
        id = session.id; startedAt = session.startedAt; endedAt = session.endedAt; limit = session.limit
        toastOnlyCount = session.ledger.activeEntries.filter(\.isToastOnly).count
        latitude = session.latitude; longitude = session.longitude; totalGrams = session.ledger.totalGrams
        removedEntryIds = session.ledger.removedIds; mergedSessionIds = session.mergedSessionIds
    }

    var removedEntryIds: Set<UUID> {
        get { Self.decodeIds(removedEntryIdsText) }
        set { removedEntryIdsText = Self.encodeIds(newValue) }
    }

    var mergedSessionIds: Set<UUID> {
        get { Self.decodeIds(mergedSessionIdsText) }
        set { mergedSessionIdsText = Self.encodeIds(newValue) }
    }

    /// 저장된 잔과 삭제 이력으로 장부를 복원한다. 보관된 세션에 늦은 메시지를 병합할 때 쓴다
    var ledger: DrinkLedger {
        let items = (entries ?? []).map {
            DrinkEntry(
                id: $0.id,
                sessionId: id,
                kindId: $0.kindId,
                kindName: $0.kindName,
                alcoholGrams: $0.alcoholGrams,
                loggedAt: $0.loggedAt,
                source: DrinkEntry.Source(rawValue: $0.source) ?? .phone,
                isToastOnly: $0.isToastOnly
            )
        }
        return DrinkLedger(entries: items, removedIds: removedEntryIds)
    }

    func owns(sessionId: UUID) -> Bool {
        sessionId == id || mergedSessionIds.contains(sessionId)
    }

    private static func encodeIds(_ ids: Set<UUID>) -> String {
        ids.map(\.uuidString).sorted().joined(separator: ",")
    }

    private static func decodeIds(_ text: String) -> Set<UUID> {
        Set(text.split(separator: ",").compactMap { UUID(uuidString: String($0)) })
    }

    /// 이미 받은 마신 잔의 알코올량. 취소가 먼저 도착해 장부에서 빠진 잔도 들어 있다.
    private var arrivedGrams: [UUID: Double] {
        Dictionary((entries ?? []).map { ($0.id, $0.isToastOnly ? 0 : $0.alcoholGrams) }, uniquingKeysWith: { first, _ in first })
    }

    /// iCloud 로 합계만 먼저 받아, 저장된 합계에는 있지만 아직 잔으로 도착하지 않은 몫. 반올림 오차는 0 으로 본다.
    var unsyncedGrams: Double {
        let grams = totalGrams - arrivedGrams.values.reduce(0, +)
        return grams < 0.01 ? 0 : grams
    }

    /// 잔 목록에 없는 몫이 합계에 있으면 true. 취소된 잔은 이미 합계에서 빠졌을 수 있어 받은 잔으로 치지 않는다 — 애매하면 안 온 잔이 있다고 본다.
    var mayHaveUnsyncedDrinks: Bool {
        totalGrams - ledger.totalGrams >= 0.01
    }

    /// `ledger` 를 합친 뒤에도 남는 아직 안 온 몫. 처음 보는 잔은 안 온 잔 가운데 하나일 수 있으므로 그만큼 뺀다 — 같은 잔을 두 번 세지 않는다.
    func unsyncedGrams(afterMerging ledger: DrinkLedger) -> Double {
        let arrived = arrivedGrams
        let added = ledger.drinkEntries.filter { arrived[$0.id] == nil }.reduce(0) { $0 + $1.alcoholGrams }
        let grams = unsyncedGrams - added
        return grams < 0.01 ? 0 : grams
    }

    /// 화면의 합계. 잔은 저장 코드를 거치지 않고 iCloud 로 도착하므로, 받은 잔이 있으면 저장된 합계 대신 잔 목록에서 계산한다.
    var sojuEquivalent: Double {
        (entries ?? []).isEmpty ? totalGrams / DrinkPresets.soju.alcoholGrams : ledger.sojuEquivalent()
    }

    var limitLevel: LimitLevel {
        .of(equivalent: sojuEquivalent, limit: limit)
    }
}
