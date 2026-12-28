import ConnectivityCore
import Foundation
@testable import Hanjan
import SwiftData
import Testing

/// 끝난 기록에 편집 · 늦은 워치 메시지 · iCloud 잔이 섞여도 종료 시각과 합계가 틀어지지 않는다.
@MainActor struct RecordSyncTests {
    private static let endTime = Date(timeIntervalSince1970: 100)
    private static let nextDay = Date(timeIntervalSince1970: 50000)
    private let glass = DrinkPresets.soju.alcoholGrams
    private let defaults: UserDefaults
    private let container: ModelContainer

    init() throws {
        defaults = try #require(UserDefaults(suiteName: "RecordSyncTests.\(UUID())"))
        container = try ModelContainer(for: Schema(HanjanSchema.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    private var context: ModelContext {
        container.mainContext
    }

    private func makeStore() -> PhoneSessionStore {
        PhoneSessionStore(connectivity: ConnectivityService(), archive: SessionArchive(context: context, defaults: defaults),
                          settings: AppSettings(defaults: defaults), now: { Self.nextDay }, defaults: defaults)
    }

    /// iCloud 로 기록 본체(합계)만 먼저 받은 상태.
    private func cloudRecord(glasses: Int, id: UUID = UUID()) throws -> SessionRecord {
        let record = SessionRecord(id: id, startedAt: Date(timeIntervalSince1970: 0), endedAt: Self.endTime)
        record.totalGrams = Double(glasses) * glass
        context.insert(record)
        try context.save()
        return record
    }

    /// iCloud 로 잔 하나가 도착한다. 앱의 저장 코드를 거치지 않는다.
    private func arrive(_ item: DrinkEntry, in record: SessionRecord) throws {
        context.insert(EntryRecord(id: item.id, kindId: item.kindId, kindName: item.kindName, alcoholGrams: item.alcoholGrams,
                                   loggedAt: item.loggedAt, source: item.source.rawValue, isToastOnly: item.isToastOnly, session: record))
        try context.save()
    }

    private func drinks(_ count: Int, in id: UUID) -> [DrinkEntry] {
        (1 ... count).map { entry(TimeInterval($0 * 10), source: .watch, sessionId: id) }
    }

    private func snapshot(_ items: [DrinkEntry], removed: Set<UUID> = [], of record: SessionRecord) -> LiveSession {
        LiveSession(id: record.id, startedAt: record.startedAt, limit: record.limit, currentKindId: DrinkPresets.soju.id,
                    ledger: DrinkLedger(entries: items, removedIds: removed))
    }

    private func records() throws -> [SessionRecord] {
        try context.fetch(FetchDescriptor<SessionRecord>())
    }

    private func isClose(_ grams: Double, glasses: Double) -> Bool {
        abs(grams - glasses * glass) < 0.001
    }

    private func shows(_ record: SessionRecord, _ glasses: Double) -> Bool {
        abs(record.sojuEquivalent - glasses) < 0.001
    }

    // MARK: - 종료 시각

    @Test func addingADrinkByEditing_keepsTheEndWhenTheWatchStateIsReadAgain() throws {
        let store = makeStore()
        let record = try cloudRecord(glasses: 1)
        let first = drinks(1, in: record.id)
        try arrive(first[0], in: record)
        try RecordStore(context: context).setCount(2, kind: DrinkPresets.soju, in: record, now: Self.nextDay)
        #expect(record.ledger.activeEntries.allSatisfy { $0.loggedAt <= Self.endTime })
        store.receive(snapshot(first, of: record))
        store.receive(snapshot(first, of: record))
        #expect(record.endedAt == Self.endTime)
        #expect(record.ledger.drinkEntries.count == 2)
        #expect(shows(record, 2))
    }

    /// 빌드 1 이 종료 시각보다 늦은 시각으로 저장한 편집 잔.
    @Test func lateEditedDrinkFromAnOlderBuild_doesNotMoveTheEnd() throws {
        let store = makeStore()
        let record = try cloudRecord(glasses: 2)
        let first = drinks(1, in: record.id)
        try arrive(first[0], in: record)
        try arrive(entry(50000, sessionId: record.id), in: record)
        store.receive(snapshot(first, of: record))
        #expect(record.endedAt == Self.endTime)
        store.receiveEntry(entry(60, source: .watch, sessionId: record.id))
        #expect(record.endedAt == Self.endTime)
        #expect(record.ledger.drinkEntries.count == 3)
    }

    @Test func realLateDrinkStillMovesTheEndAfterAnEdit() throws {
        let store = makeStore()
        let record = try cloudRecord(glasses: 1)
        try arrive(drinks(1, in: record.id)[0], in: record)
        try RecordStore(context: context).setCount(2, kind: DrinkPresets.soju, in: record, now: Self.nextDay)
        let late = entry(500, source: .watch, sessionId: record.id)
        store.receiveEntry(late)
        store.receiveEntry(late)
        store.receiveEntry(entry(300, source: .watch, sessionId: record.id))
        #expect(record.endedAt == Date(timeIntervalSince1970: 500))
        #expect(shows(record, 4))
    }

    /// 진행 중에 저장된 잔보다 이른 종료 시각이 워치에서 오면 마지막 잔까지 늘린다.
    @Test func endEarlierThanAnAlreadySavedDrink_coversThatDrink() throws {
        let archive = SessionArchive(context: context, defaults: defaults)
        var live = session(0)
        live.ledger.add(entry(150, sessionId: live.id))
        try archive.save(live)
        makeStore().receiveEnd(SessionEndMessage(sessionId: live.id, endedAt: Self.endTime))
        #expect(try records().first?.endedAt == Date(timeIntervalSince1970: 150))
    }

    @Test func mergingTwoEndedRecords_keepsTheLaterEnd() throws {
        let archive = SessionArchive(context: context, defaults: defaults)
        var first = session(0), second = session(50)
        first.ledger.add(entry(90, sessionId: first.id)); first.endedAt = Self.endTime
        second.ledger.add(entry(150, sessionId: second.id)); second.endedAt = Date(timeIntervalSince1970: 200)
        try archive.save(first); try archive.save(second)
        try archive.save(first.absorbing(second))
        #expect(try records().map(\.endedAt) == [Date(timeIntervalSince1970: 200)])
        #expect(try shows(#require(records().first), 2))
    }

    /// 늦게 온 워치 잔은 저장돼 있는데 종료 시각만 이른 기록. 늦은 잔이 iCloud 로 먼저 왔거나 빌드 1 이 저장한 경우다.
    @Test func storedLateWatchDrink_movesTheEndWhenTheWatchStateIsReadAgain() throws {
        let store = makeStore()
        let record = try cloudRecord(glasses: 3)
        let first = drinks(1, in: record.id)[0]
        let late = entry(500, source: .watch, sessionId: record.id)
        try arrive(first, in: record)
        try arrive(late, in: record)
        try arrive(entry(50000, sessionId: record.id), in: record)
        store.receive(snapshot([first, late], of: record))
        #expect(record.endedAt == Date(timeIntervalSince1970: 500))
    }

    // MARK: - 안 온 잔이 있는 기록은 지우지 않는다

    @Test func newDrinkAddedAndUndoneBeforeTheRestArrives_keepsTheRecord() throws {
        let store = makeStore()
        let record = try cloudRecord(glasses: 1)
        let new = entry(70, source: .watch, sessionId: record.id)
        store.receiveEntry(new)
        store.receiveRemoval(sessionId: record.id, entryId: new.id)
        #expect(try records().count == 1)
        try arrive(drinks(1, in: record.id)[0], in: record)
        #expect(shows(record, 1))
    }

    @Test func undoneDrinkArrivingAgain_isNotCountedAsTheMissingOne() throws {
        let store = makeStore()
        let record = try cloudRecord(glasses: 2)
        let all = drinks(3, in: record.id)
        // 합계 2잔에는 all[2] 가 이미 빠져 있다.
        record.removedEntryIds = [all[2].id]
        try arrive(all[2], in: record)
        try arrive(all[1], in: record)
        store.receiveRemoval(sessionId: record.id, entryId: all[1].id)
        #expect(try records().count == 1)
        try arrive(all[0], in: record)
        #expect(shows(record, 1))
    }

    @Test func editFromAnotherDeviceWhoseDrinksAreNotHereYet_keepsTheRecord() throws {
        let store = makeStore()
        let record = try cloudRecord(glasses: 3)
        let soju = drinks(3, in: record.id)
        for item in soju {
            try arrive(item, in: record)
        }
        record.totalGrams = 2 * DrinkPresets.beer.alcoholGrams
        record.removedEntryIds = Set(soju.map(\.id))
        try context.save()
        store.receive(snapshot(soju, of: record))
        #expect(try records().count == 1)
        for _ in 0 ..< 2 {
            try arrive(entry(100, kind: DrinkPresets.beer, sessionId: record.id), in: record)
        }
        #expect(record.ledger.countsByKind().map(\.count) == [2])
    }

    @Test func undoingEverythingAfterMergingWithAnUnsyncedRecord_keepsTheRecord() throws {
        let missing = try cloudRecord(glasses: 1)
        let other = try cloudRecord(glasses: 1)
        let known = drinks(1, in: other.id)[0]
        try arrive(known, in: other)
        var merged = snapshot([], of: missing)
        merged.mergedSessionIds = [other.id]
        makeStore().receive(merged)
        // 앱을 다시 켜도 안 온 잔이 있던 기록이라는 것을 기억한다.
        makeStore().receiveRemoval(sessionId: other.id, entryId: known.id)
        #expect(try records().count == 1)
    }

    /// 합계와 잔 목록이 늘 같던 평소 기록은 0잔이 되면 전처럼 지운다.
    @Test func fullySyncedRecordEditedToZero_isStillRemoved() throws {
        let store = makeStore()
        let record = try cloudRecord(glasses: 2)
        let all = drinks(2, in: record.id)
        for item in all {
            try arrive(item, in: record)
        }
        let archive = SessionArchive(context: context, defaults: defaults)
        try RecordStore(context: context, archive: archive).setCount(3, kind: DrinkPresets.soju, in: record, now: Self.nextDay)
        store.receive(snapshot(all, of: record))
        try RecordStore(context: context, archive: archive).setCount(0, kind: DrinkPresets.soju, in: record, now: Self.nextDay)
        store.receive(snapshot(all, of: record))
        #expect(try records().isEmpty)
    }

    // MARK: - 합계

    @Test(arguments: 0 ... 3)
    func watchStateDuringSync_neverInflatesTheTotal(arrivedFirst: Int) throws {
        let store = makeStore()
        let record = try cloudRecord(glasses: 3)
        let all = drinks(3, in: record.id)
        for item in all.prefix(arrivedFirst) {
            try arrive(item, in: record)
        }
        store.receive(snapshot(all, of: record))
        #expect(isClose(record.totalGrams, glasses: 3))
        #expect(shows(record, 3))
        for item in all.dropFirst(arrivedFirst) {
            try arrive(item, in: record)
        }
        #expect(shows(record, 3))
        store.receive(snapshot(all, of: record))
        #expect(isClose(record.totalGrams, glasses: 3))
        #expect(shows(record, 3))
    }

    @Test func undoAfterEverythingArrived_lowersTheTotal() throws {
        let store = makeStore()
        let record = try cloudRecord(glasses: 3)
        let all = drinks(3, in: record.id)
        store.receive(snapshot(all, of: record))
        store.receiveRemoval(sessionId: record.id, entryId: all[2].id)
        #expect(isClose(record.totalGrams, glasses: 2))
        #expect(shows(record, 2))
        try RecordStore(context: context).setCount(1, kind: DrinkPresets.soju, in: record, now: Self.nextDay)
        #expect(isClose(record.totalGrams, glasses: 1))
        #expect(shows(record, 1))
    }

    /// 취소가 그 잔보다 먼저 도착하면 합계에서 뺄 양을 모른다. 잔이 도착한 뒤에는 맞아야 한다.
    @Test func undoBeforeItsDrinkArrives_isCorrectOnceEverythingArrived() throws {
        let store = makeStore()
        let record = try cloudRecord(glasses: 3)
        let all = drinks(3, in: record.id)
        store.receiveRemoval(sessionId: record.id, entryId: all[2].id)
        for item in all {
            try arrive(item, in: record)
        }
        #expect(shows(record, 2))
        try RecordStore(context: context).setCount(0, kind: DrinkPresets.soju, in: record, now: Self.nextDay)
        #expect(isClose(record.totalGrams, glasses: 0))
        #expect(shows(record, 0))
    }

    /// 새 잔이 먼저 온 뒤 나머지가 iCloud 로 도착한다. 그 뒤에 저장하는 일이 없어도 합계가 맞는다.
    @Test func newDrinkThenTheRestFromCloud_showsTheListTotalWithoutAnotherSave() throws {
        let store = makeStore()
        let record = try cloudRecord(glasses: 3)
        let all = drinks(3, in: record.id)
        store.receiveEntry(entry(70, source: .watch, sessionId: record.id))
        #expect(isClose(record.totalGrams, glasses: 3))
        for item in all {
            try arrive(item, in: record)
        }
        #expect(shows(record, 4))
    }

    /// 빌드 1 에서 이미 커진 채 저장된 합계.
    @Test func inflatedTotalFromAnOlderBuild_showsTheListTotal() throws {
        let record = try cloudRecord(glasses: 6)
        for item in drinks(3, in: record.id) {
            try arrive(item, in: record)
        }
        #expect(shows(record, 3))
        try RecordStore(context: context).setCount(2, kind: DrinkPresets.soju, in: record, now: Self.nextDay)
        #expect(shows(record, 2))
    }

    /// 일부만 받은 기록을 0잔으로 고쳐도, 아직 안 온 잔이 있으니 다음 워치 메시지가 기록을 지우면 안 된다.
    @Test func editingAPartlySyncedRecordToZero_keepsItForTheRest() throws {
        let store = makeStore()
        let record = try cloudRecord(glasses: 3)
        let all = drinks(3, in: record.id)
        try arrive(all[0], in: record)
        try RecordStore(context: context).setCount(0, kind: DrinkPresets.soju, in: record, now: Self.nextDay)
        store.receive(snapshot([all[0]], of: record))
        #expect(try records().count == 1)
        for item in all.dropFirst() {
            try arrive(item, in: record)
        }
        #expect(shows(record, 2))
    }

    /// 워치 메시지로 만든 기록과 iCloud 로 받은 같은 술자리 기록이 겹친 경우.
    @Test func duplicateRecordsOfOneSession_countEachDrinkOnce() throws {
        let store = makeStore()
        let id = UUID()
        let all = drinks(3, in: id)
        let cloud = try cloudRecord(glasses: 3, id: id)
        let local = try cloudRecord(glasses: 3, id: id)
        try arrive(all[0], in: cloud)
        for item in all {
            try arrive(item, in: local)
        }
        store.receive(snapshot(all, of: local))
        let kept = try #require(try records().first)
        #expect(try records().count == 1)
        #expect(isClose(kept.totalGrams, glasses: 3))
        #expect(shows(kept, 3))
    }

    // MARK: - 순서 섞기

    /// 워치 메시지(늦게 · 두 번 · 거꾸로), 편집, iCloud 잔을 200가지 순서로 섞는다.
    @Test func anyOrder_endsWithTheSameDrinksTotalAndEnd() throws {
        var random = SeededRandom(state: 70)
        for round in 0 ..< 200 {
            let store = makeStore()
            let record = try cloudRecord(glasses: 3)
            let all = drinks(3, in: record.id)
            let new = entry(60, source: .watch, sessionId: record.id)
            let beer = DrinkPresets.beer
            // 실제로 마신 잔 전부(취소된 잔 포함). 순서와 상관없이 이보다 커지면 같은 잔을 두 번 센 것이다.
            let most = 4 * glass + beer.alcoholGrams
            let steps: [() throws -> Void] = [
                { store.receive(snapshot([all[0], all[1]], of: record)) },
                { store.receive(snapshot([all[0]], removed: [all[1].id], of: record)) },
                { store.receiveEntry(all[2]) },
                { store.receiveEntry(all[2]) },
                { store.receiveEntry(new) },
                { store.receiveRemoval(sessionId: record.id, entryId: all[1].id) },
                { store.receiveEnd(SessionEndMessage(sessionId: record.id, endedAt: Date(timeIntervalSince1970: 90))) },
                { try RecordStore(context: context).setCount(1, kind: beer, in: record, now: Self.nextDay) },
                { try arrive(all[0], in: record) },
                { try arrive(all[1], in: record) },
                { try arrive(all[2], in: record) },
            ]
            for step in steps.shuffled(using: &random) {
                try step()
                #expect(record.totalGrams <= most + 0.001, "round \(round)")
                #expect(record.sojuEquivalent * glass <= most + 0.001, "round \(round)")
            }
            let expected = 3 * glass + beer.alcoholGrams
            let ids = Set(record.ledger.drinkEntries.map(\.id))
            #expect(try records().count == 1, "round \(round)")
            #expect(ids.count == 4 && ids.isSuperset(of: [all[0].id, all[2].id, new.id]), "round \(round)")
            #expect(abs(record.sojuEquivalent * glass - expected) < 0.001, "round \(round)")
            store.receive(snapshot(all, of: record))
            #expect(abs(record.totalGrams - expected) < 0.001, "round \(round)")
            #expect(record.endedAt == Self.endTime, "round \(round)")
            context.delete(record)
            try context.save()
        }
    }
}
