import ConnectivityCore
import Foundation
@testable import Hanjan
import SwiftData
import Testing

/// 마신 잔이 0잔인 술자리는 기록에 남기지 않는다. 늦게 도착한 잔은 잃지 않는다.
@MainActor struct EmptySessionTests {
    private final class Reminders: ReviewScheduling {
        var scheduled: [UUID] = []
        func schedule(sessionId: UUID, endedAt _: Date) {
            scheduled.append(sessionId)
        }

        func cancel(sessionId: UUID) {
            scheduled.removeAll { $0 == sessionId }
        }
    }

    private final class Clock {
        var now = Date(timeIntervalSince1970: 100)
    }

    private let clock = Clock()
    private let reminders = Reminders()
    private let defaults: UserDefaults
    private let container: ModelContainer

    init() throws {
        defaults = try #require(UserDefaults(suiteName: "EmptySessionTests.\(UUID())"))
        container = try ModelContainer(for: Schema(HanjanSchema.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    private func makeStore() -> PhoneSessionStore {
        PhoneSessionStore(connectivity: ConnectivityService(), archive: SessionArchive(context: container.mainContext, defaults: defaults),
                          settings: AppSettings(defaults: defaults), now: { [clock] in clock.now }, defaults: defaults,
                          reminder: reminders)
    }

    private func records() throws -> [SessionRecord] {
        try container.mainContext.fetch(FetchDescriptor<SessionRecord>())
    }

    private func drink(for sessionId: UUID, at time: TimeInterval = 101, toast: Bool = false) -> DrinkEntry {
        entry(time, toast: toast, source: .watch, sessionId: sessionId)
    }

    @Test func emptyEnd_leavesNoRecordAndNoReminder() throws {
        let store = makeStore()
        store.start()
        #expect(try records().count == 1)
        store.end()
        #expect(store.session == nil)
        #expect(try records().isEmpty)
        #expect(reminders.scheduled.isEmpty)
    }

    @Test func toastOnlyEnd_leavesNoRecord() throws {
        let store = makeStore()
        store.start(); store.cycleToast(); clock.now += 1; store.tapMain()
        #expect(store.session?.ledger.activeEntries.map(\.isToastOnly) == [true])
        store.end()
        #expect(try records().isEmpty)
        #expect(reminders.scheduled.isEmpty)
    }

    @Test func allUndoneEnd_leavesNoRecord() throws {
        let store = makeStore()
        store.start(); store.tapMain(); store.undo()
        store.end()
        #expect(try records().isEmpty)
        #expect(reminders.scheduled.isEmpty)
    }

    @Test func oneDrinkEnd_keepsRecordAndSchedulesReminder() throws {
        let store = makeStore()
        store.start(); store.tapMain()
        let id = try #require(store.session?.id)
        store.end()
        #expect(try records().map(\.id) == [id])
        #expect(reminders.scheduled == [id])
    }

    @Test func emptyAutoEnd_leavesNoRecord() throws {
        let store = makeStore()
        store.start()
        clock.now += LiveSession.autoEndInterval
        store.tick()
        #expect(store.session == nil)
        #expect(try records().isEmpty)
        #expect(reminders.scheduled.isEmpty)
    }

    /// 예전 빌드가 남긴 0잔 기록과 마신 기록은 그대로 둔다.
    @Test func emptyEnd_leavesOtherRecordsAlone() throws {
        let archive = SessionArchive(context: container.mainContext, defaults: defaults)
        var oldEmpty = session(0); oldEmpty.endedAt = Date(timeIntervalSince1970: 1)
        var oldDrink = session(2); oldDrink.ledger.add(entry(3, sessionId: oldDrink.id)); oldDrink.endedAt = Date(timeIntervalSince1970: 4)
        try archive.save(oldEmpty); try archive.save(oldDrink)
        let store = makeStore()
        store.start(); store.end()
        #expect(try Set(records().map(\.id)) == [oldEmpty.id, oldDrink.id])
    }

    @Test func drinkArrivingAfterEmptyEnd_createsTheRecordEvenAfterRelaunch() throws {
        let store = makeStore()
        store.start()
        let id = try #require(store.session?.id)
        store.end()
        let relaunched = makeStore()
        relaunched.receiveEntry(drink(for: id))
        let record = try #require(try records().first)
        #expect(record.id == id)
        #expect(record.endedAt == Date(timeIntervalSince1970: 101))
        #expect(record.entries?.count == 1)
        #expect(reminders.scheduled == [id])
        #expect(relaunched.session == nil)
    }

    @Test func toastOnlyArrivingAfterEmptyEnd_stillLeavesNoRecord() throws {
        let store = makeStore()
        store.start()
        let id = try #require(store.session?.id)
        store.end()
        store.receiveEntry(drink(for: id, toast: true))
        #expect(try records().isEmpty)
        store.receiveEntry(drink(for: id, at: 102))
        #expect(try records().first?.entries?.count == 2)
    }

    /// 워치에서 잔을 눌렀다가 취소한 것이 거꾸로 도착해도 되살아나지 않는다.
    @Test func removalArrivingBeforeTheLateDrink_keepsItRemoved() throws {
        let store = makeStore()
        store.start()
        let id = try #require(store.session?.id)
        store.end()
        let late = drink(for: id)
        store.receiveRemoval(sessionId: id, entryId: late.id)
        store.receiveEntry(late)
        #expect(try records().isEmpty)
    }

    @Test func watchSnapshotWithDrinksAfterEmptyEnd_createsTheRecord() throws {
        let store = makeStore()
        store.start()
        var onWatch = try #require(store.session)
        store.end()
        onWatch.ledger.add(drink(for: onWatch.id))
        store.receive(onWatch)
        #expect(try records().map(\.id) == [onWatch.id])
        #expect(try records().first?.endedAt != nil)
        #expect(store.session == nil)
    }

    @Test func watchEndsWhilePhoneHasDrinks_keepsThem() throws {
        let store = makeStore()
        store.start(); store.tapMain()
        let id = try #require(store.session?.id)
        store.receiveEnd(SessionEndMessage(sessionId: id, endedAt: clock.now))
        #expect(try records().first?.entries?.count == 1)
    }

    /// 워치만 쓴 술자리: 종료가 시작보다 먼저 도착한다.
    @Test func endBeforeStartOfEmptySession_leavesNoRecordUntilADrinkArrives() throws {
        let store = makeStore()
        let onWatch = session(100)
        store.receiveEnd(SessionEndMessage(sessionId: onWatch.id, endedAt: Date(timeIntervalSince1970: 200)))
        store.receive(onWatch)
        #expect(try records().isEmpty)
        #expect(reminders.scheduled.isEmpty)
        store.receiveEntry(drink(for: onWatch.id))
        #expect(try records().map(\.id) == [onWatch.id])
        #expect(reminders.scheduled == [onWatch.id])
    }

    // MARK: - 늦은 취소

    @Test func lateDrinkThenItsUndoAfterEmptyEnd_leavesNothing() throws {
        let store = makeStore()
        store.start()
        let id = try #require(store.session?.id)
        store.end()
        let late = drink(for: id)
        store.receiveEntry(late)
        store.receiveRemoval(sessionId: id, entryId: late.id)
        #expect(try records().isEmpty)
        #expect(reminders.scheduled.isEmpty)
        store.receiveEntry(drink(for: id, at: 102))
        #expect(try records().map(\.id) == [id])
        #expect(reminders.scheduled == [id])
    }

    private func endedWithOneDrink(_ store: PhoneSessionStore) throws -> (UUID, DrinkEntry) {
        store.start(); store.tapMain()
        let value = try #require(store.session)
        store.end()
        return try (value.id, #require(value.ledger.last))
    }

    @Test func lateUndoOfTheOnlyDrink_removesTheRecordAndReminder() throws {
        let store = makeStore()
        let (id, only) = try endedWithOneDrink(store)
        store.receiveRemoval(sessionId: id, entryId: only.id)
        #expect(try records().isEmpty)
        #expect(reminders.scheduled.isEmpty)
    }

    @Test func lateSnapshotWithTheUndo_removesTheRecord() throws {
        let store = makeStore()
        store.start(); store.tapMain()
        var onWatch = try #require(store.session)
        store.end()
        try onWatch.ledger.remove(id: #require(onWatch.ledger.last).id)
        store.receive(onWatch)
        #expect(try records().isEmpty)
        #expect(reminders.scheduled.isEmpty)
    }

    @Test(arguments: ["condition", "companion", "place", "memo"])
    func lateUndo_keepsAReviewedRecord(field: String) throws {
        let store = makeStore()
        let (id, only) = try endedWithOneDrink(store)
        let record = try #require(try records().first)
        try RecordStore(context: container.mainContext).saveReview(
            record, condition: field == "condition" ? 3 : nil, companions: field == "companion" ? ["지수"] : [],
            placeName: field == "place" ? "단골집" : "", memo: field == "memo" ? "메모" : ""
        )
        store.receiveRemoval(sessionId: id, entryId: only.id)
        #expect(try records().map(\.id) == [id])
    }

    /// 앱이 좌표로 찾아 채운 장소 이름은 사용자가 적은 회고가 아니다.
    @Test func lateUndo_removesARecordWhosePlaceWasFilledByTheApp() async throws {
        let store = makeStore()
        let (id, only) = try endedWithOneDrink(store)
        let record = try #require(try records().first)
        record.latitude = 37.5; record.longitude = 127
        let filler = PlaceNameFiller(lookup: { _, _ in "성수동" }, defaults: defaults)
        await filler.fill(sessionId: id, in: container.mainContext)
        #expect(record.placeName == "성수동")
        store.receiveRemoval(sessionId: id, entryId: only.id)
        #expect(try records().isEmpty)
    }

    /// iCloud 로 합계만 먼저 받고 잔은 아직 못 받은 기록.
    @Test func partlySyncedRecord_isNotRemoved() throws {
        let record = SessionRecord(startedAt: Date(timeIntervalSince1970: 1))
        record.totalGrams = 16
        container.mainContext.insert(record)
        try container.mainContext.save()
        let store = makeStore()
        store.receiveEnd(SessionEndMessage(sessionId: record.id, endedAt: Date(timeIntervalSince1970: 50)))
        #expect(try records().map(\.totalGrams) == [16])
        store.receiveRemoval(sessionId: record.id, entryId: UUID())
        #expect(try records().map(\.totalGrams) == [16])
    }

    @Test func deletedRecord_getsNoReminder() throws {
        let store = makeStore()
        var ended = session(0)
        ended.ledger.add(entry(1, sessionId: ended.id))
        ended.endedAt = Date(timeIntervalSince1970: 100)
        SessionArchive(context: container.mainContext, defaults: defaults).markDeleted(sessionId: ended.id)
        store.receive(ended)
        #expect(try records().isEmpty)
        #expect(reminders.scheduled.isEmpty)
    }

    @Test func failedSave_keepsTheEmptySessionForNextTime() throws {
        let store = makeStore()
        store.start()
        let id = try #require(store.session?.id)
        store.end()
        // 저장이 실패하는 저장소: 빈 파일 저장소를 만든 뒤 읽기 전용으로 다시 연다.
        let url = URL.temporaryDirectory.appending(path: "\(UUID()).store")
        _ = try ModelContainer(for: Schema(HanjanSchema.models), configurations: ModelConfiguration(url: url, cloudKitDatabase: .none))
        let readOnly = try ModelContainer(for: Schema(HanjanSchema.models),
                                          configurations: ModelConfiguration(url: url, allowsSave: false, cloudKitDatabase: .none))
        let failing = PhoneSessionStore(connectivity: ConnectivityService(),
                                        archive: SessionArchive(context: readOnly.mainContext, defaults: defaults),
                                        settings: AppSettings(defaults: defaults), now: { [clock] in clock.now },
                                        defaults: defaults, reminder: reminders)
        failing.receiveEntry(drink(for: id))
        #expect(reminders.scheduled.isEmpty)
        makeStore().receiveEntry(drink(for: id, at: 102, toast: true))
        #expect(try records().first?.entries?.count == 2)
    }

    @Test func drinkArrivingAfterAutoEnd_movesTheEndToTheLastDrink() throws {
        let store = makeStore()
        store.start(); store.tapMain()
        let id = try #require(store.session?.id)
        clock.now += LiveSession.autoEndInterval
        store.tick()
        #expect(try records().first?.endedAt == Date(timeIntervalSince1970: 100))
        store.receiveEntry(drink(for: id, at: 500))
        #expect(try records().first?.endedAt == Date(timeIntervalSince1970: 500))
    }
}
