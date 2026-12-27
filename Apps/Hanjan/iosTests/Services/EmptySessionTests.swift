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
        #expect(record.endedAt == Date(timeIntervalSince1970: 100))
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
}
