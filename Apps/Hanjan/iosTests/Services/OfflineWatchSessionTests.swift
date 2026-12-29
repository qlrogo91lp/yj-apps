import ConnectivityCore
import Foundation
@testable import Hanjan
import SwiftData
import Testing

/// 끊긴 워치로 센 술자리가, iPhone 에서 다음 술자리를 시작한 뒤에 도착한다.
@MainActor struct OfflineWatchSessionTests {
    private struct NoReminder: ReviewScheduling {
        func schedule(sessionId _: UUID, endedAt _: Date) {}
        func cancel(sessionId _: UUID) {}
    }

    private final class Clock {
        var now = Date(timeIntervalSince1970: 90000)
    }

    private let clock = Clock()
    private let defaults: UserDefaults
    private let container: ModelContainer
    private let yesterday: LiveSession
    private let cups: [DrinkEntry]
    private let end: SessionEndMessage

    init() throws {
        defaults = try #require(UserDefaults(suiteName: "OfflineWatchSessionTests.\(UUID())"))
        container = try ModelContainer(for: Schema(HanjanSchema.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let value = session(1000)
        yesterday = value
        cups = [1100, 1200, 1300].map { entry($0, source: .watch, sessionId: value.id) }
        end = SessionEndMessage(sessionId: value.id, endedAt: Date(timeIntervalSince1970: 1500))
    }

    private func makeStore() -> PhoneSessionStore {
        PhoneSessionStore(connectivity: ConnectivityService(), archive: SessionArchive(context: container.mainContext, defaults: defaults),
                          settings: AppSettings(defaults: defaults), now: { [clock] in clock.now }, defaults: defaults, reminder: NoReminder())
    }

    /// 한 잔 마시고 짠 모드를 켠 오늘 술자리. 위치도 있다.
    private func startToday(_ store: PhoneSessionStore) throws -> LiveSession {
        store.start(); store.tapMain(); store.cycleToast()
        var today = try #require(store.session)
        today.latitude = 37.5; today.longitude = 127
        try defaults.set(JSONEncoder().encode(today), forKey: "phoneLiveSession")
        return today
    }

    private func records() throws -> [SessionRecord] {
        try container.mainContext.fetch(FetchDescriptor<SessionRecord>())
    }

    private func saved() throws -> [SessionRecord] {
        try records().filter { $0.owns(sessionId: yesterday.id) }
    }

    @Test func arrivesInOrder_isSavedSeparatelyAndLeavesTodayAlone() throws {
        let today = try startToday(makeStore())
        let store = makeStore()
        var changes = 0
        store.onChange = { _ in changes += 1 }
        store.receive(yesterday)
        for cup in cups {
            store.receiveEntry(cup)
        }
        store.receiveEnd(end)
        let record = try #require(try saved().first)
        #expect(record.id == yesterday.id)
        #expect(record.startedAt == yesterday.startedAt)
        #expect(record.endedAt == end.endedAt)
        #expect(Set(record.ledger.drinkEntries.map(\.id)) == Set(cups.map(\.id)))
        #expect(record.latitude == nil && record.longitude == nil && record.placeName == nil)
        #expect(store.session == today)
        #expect(changes == 0)
        store.end()
        #expect(try records().count == 2)
        #expect(try records().first { $0.id == today.id }?.ledger.activeEntries.count == 1)
    }

    /// 순서가 바뀌고, 두 번 오고, 메시지마다 앱이 다시 켜져도 결과가 같다.
    @Test func anyOrderWithDuplicatesAndRelaunches_savesOneRecord() throws {
        let today = try startToday(makeStore())
        var random = SeededRandom(state: 70)
        var state = yesterday
        state.ledger.add(cups[0]); state.ledger.add(cups[1])
        let steps: [(String, (PhoneSessionStore) -> Void)] = [
            ("시작", { $0.receive(yesterday) }),
            ("상태", { $0.receive(state) }),
            ("잔0", { $0.receiveEntry(cups[0]) }),
            ("잔1", { $0.receiveEntry(cups[1]) }),
            ("잔2", { $0.receiveEntry(cups[2]) }),
            ("취소1", { $0.receiveRemoval(sessionId: yesterday.id, entryId: cups[1].id) }),
            ("종료", { $0.receiveEnd(end) }),
        ]
        for _ in 0 ..< 100 {
            let order = (steps + steps).shuffled(using: &random)
            let names = Comment(rawValue: order.map(\.0).joined(separator: " "))
            for step in order {
                let store = makeStore()
                step.1(store)
                #expect(store.session == today, names)
            }
            let found = try saved()
            #expect(found.count == 1, names)
            #expect(found.first?.startedAt == yesterday.startedAt && found.first?.endedAt == end.endedAt, names)
            #expect(Set(found.first?.ledger.drinkEntries.map(\.id) ?? []) == [cups[0].id, cups[2].id], names)
            for record in found {
                container.mainContext.delete(record)
            }
            try container.mainContext.save()
            for key in ["pendingSessionEntries", "pendingSessionEndings", "pendingSessions", "emptyEndedSessions", "hanjan.phone.endedSessionIds"] {
                defaults.removeObject(forKey: key)
            }
        }
    }

    @Test func withoutDrinks_leavesNoRecord() throws {
        let today = try startToday(makeStore())
        let store = makeStore()
        store.receive(yesterday)
        store.receiveEntry(cups[0])
        store.receiveRemoval(sessionId: yesterday.id, entryId: cups[0].id)
        store.receiveEnd(end)
        #expect(try saved().isEmpty)
        #expect(store.session == today)
    }

    @Test func deletedByTheUser_doesNotComeBack() throws {
        _ = try startToday(makeStore())
        let store = makeStore()
        store.receive(yesterday); store.receiveEntry(cups[0]); store.receiveEnd(end)
        let archive = SessionArchive(context: container.mainContext, defaults: defaults)
        try RecordStore(context: container.mainContext, archive: archive).delete(#require(try saved().first))
        store.receive(yesterday); store.receiveEntry(cups[1]); store.receiveEnd(end)
        let relaunched = makeStore()
        relaunched.receive(yesterday); relaunched.receiveEnd(end)
        clock.now += 86400
        relaunched.tick()
        #expect(try saved().isEmpty)
    }

    /// 종료 메시지가 끝내 오지 않으면 마지막 잔 시각에 끝난 것으로 저장한다. 메시지가 이어서 오는 동안에는 기다린다.
    @Test func endNeverArrives_isSavedAtTheLastDrink() throws {
        let today = try startToday(makeStore())
        let store = makeStore()
        store.receive(yesterday); store.receiveEntry(cups[0])
        store.tick()
        #expect(try saved().isEmpty)
        clock.now += 700
        let relaunched = makeStore()
        relaunched.tick()
        #expect(try saved().map(\.endedAt) == [cups[0].loggedAt])
        #expect(relaunched.session == today)
        relaunched.receiveEntry(cups[1])
        #expect(try saved().map(\.endedAt) == [cups[1].loggedAt])
    }

    /// 1차의 마지막 잔에서 3시간 안에 오늘 술자리를 시작했어도, 1차가 먼저 끝났으면 따로 저장한다.
    @Test func drinksThatReachTodaysSession_stayInTheirOwnRecord() throws {
        clock.now = Date(timeIntervalSince1970: 1000 + 14000)
        let store = makeStore()
        store.start(); store.tapMain()
        let today = try #require(store.session)
        store.receive(yesterday)
        store.receiveEntry(entry(9000, source: .watch, sessionId: yesterday.id))
        #expect(store.session == today)
        store.receiveEnd(SessionEndMessage(sessionId: yesterday.id, endedAt: Date(timeIntervalSince1970: 9100)))
        #expect(store.session == today)
        store.end()
        #expect(try Set(records().map(\.id)) == [yesterday.id, today.id])
        #expect(try records().allSatisfy { $0.entries?.count == 1 })
    }

    /// iPhone 에 며칠 전 술자리가 끝나지 않은 채 남아 있을 때 워치에서 새로 시작한 술자리.
    @Test func watchSessionNewerThanAForgottenOne_isNotLost() throws {
        clock.now = Date(timeIntervalSince1970: 100)
        let forgotten = makeStore()
        forgotten.start(); forgotten.tapMain()
        clock.now = Date(timeIntervalSince1970: 90000)
        let fresh = session(89000)
        let cup = entry(89500, source: .watch, sessionId: fresh.id)
        let store = makeStore()
        store.receive(fresh); store.receiveEntry(cup)
        store.tick()
        #expect(store.session?.id == fresh.id)
        #expect(store.session?.ledger.activeEntries.map(\.id) == [cup.id])
        #expect(try records().count(where: { $0.endedAt != nil }) == 1)
    }
}
