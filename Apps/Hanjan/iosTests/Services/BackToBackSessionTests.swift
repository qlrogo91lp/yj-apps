import ConnectivityCore
import Foundation
@testable import Hanjan
import SwiftData
import Testing

/// 1차가 끝난 뒤 2차를 시작했으면 두 기록으로 남고, 실제로 시간이 겹친 술자리만 하나로 합친다.
@MainActor struct BackToBackSessionTests {
    private final class Reminders: ReviewScheduling {
        var scheduled: Set<UUID> = []
        func schedule(sessionId: UUID, endedAt _: Date) {
            scheduled.insert(sessionId)
        }

        func cancel(sessionId: UUID) {
            scheduled.remove(sessionId)
        }
    }

    private final class Clock {
        var now = Date(timeIntervalSince1970: 3000)
    }

    private let clock = Clock()
    private let reminders = Reminders()
    private let defaults: UserDefaults
    private let container: ModelContainer
    /// 워치로만 센 1차. 1000 에 시작해 1500 에 끝났다.
    private let first: LiveSession
    private let cups: [DrinkEntry]
    private let firstEnd: SessionEndMessage

    init() throws {
        defaults = try #require(UserDefaults(suiteName: "BackToBackSessionTests.\(UUID())"))
        container = try ModelContainer(for: Schema(HanjanSchema.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        var value = session(1000)
        value.latitude = 35; value.longitude = 129
        first = value
        cups = [1100, 1200, 1300].map { entry($0, source: .watch, sessionId: value.id) }
        firstEnd = SessionEndMessage(sessionId: value.id, endedAt: Date(timeIntervalSince1970: 1500))
    }

    private func makeStore() -> PhoneSessionStore {
        PhoneSessionStore(connectivity: ConnectivityService(), archive: SessionArchive(context: container.mainContext, defaults: defaults),
                          settings: AppSettings(defaults: defaults), now: { [clock] in clock.now }, defaults: defaults, reminder: reminders)
    }

    /// 워치가 다음 술자리와 함께 보내는, 끝난 1차. 잔은 들어 있지 않다.
    private var endedFirst: LiveSession {
        var value = first
        value.endedAt = firstEnd.endedAt
        return value
    }

    private func at(_ time: TimeInterval) -> Date {
        Date(timeIntervalSince1970: time)
    }

    /// iPhone 에서 `time` 에 시작한 2차. 한 잔 마시고 짠 모드를 켰고 위치가 있다.
    private func startSecond(at time: TimeInterval) throws -> LiveSession {
        clock.now = at(time)
        let store = makeStore()
        store.start(); store.tapMain(); store.cycleToast()
        var value = try #require(store.session)
        value.latitude = 37.5; value.longitude = 127
        try defaults.set(JSONEncoder().encode(value), forKey: "phoneLiveSession")
        return value
    }

    private func records() throws -> [SessionRecord] {
        try container.mainContext.fetch(FetchDescriptor<SessionRecord>())
    }

    private func reset() throws {
        for record in try records() {
            container.mainContext.delete(record)
        }
        try container.mainContext.save()
        for key in defaults.dictionaryRepresentation().keys where !key.hasPrefix("Apple") {
            defaults.removeObject(forKey: key)
        }
    }

    // MARK: - 따로 남는다

    /// 1차 시작에서 3시간 안과 밖. 순서가 바뀌고, 두 번 오고, 메시지마다 앱이 다시 켜져도 결과가 같다.
    @Test(arguments: [1501, 3000, 11000, 12050, 13000, 90000] as [TimeInterval])
    func firstThatEndedBeforeTheSecond_isSavedSeparately(secondStart: TimeInterval) throws {
        var random = SeededRandom(state: 71)
        var state = first
        state.ledger.add(cups[0]); state.ledger.add(cups[1])
        let steps: [(String, (PhoneSessionStore) -> Void)] = [
            ("시작", { $0.receive(first) }),
            ("상태", { $0.receive(state) }),
            ("잔0", { $0.receiveEntry(cups[0]) }),
            ("잔1", { $0.receiveEntry(cups[1]) }),
            ("잔2", { $0.receiveEntry(cups[2]) }),
            ("취소1", { $0.receiveRemoval(sessionId: first.id, entryId: cups[1].id) }),
            ("종료", { $0.receiveEnd(firstEnd) }),
        ]
        for _ in 0 ..< 30 {
            let second = try startSecond(at: secondStart)
            let order = (steps + steps).shuffled(using: &random)
            let names = Comment(rawValue: order.map(\.0).joined(separator: " "))
            for step in order {
                let store = makeStore()
                var changes = 0
                store.onChange = { _ in changes += 1 }
                step.1(store); store.tick()
                #expect(store.session == second && changes == 0, names)
            }
            makeStore().end()
            let saved = try records()
            #expect(saved.count == 2, names)
            let one = try #require(saved.first { $0.id == first.id }, names)
            let two = try #require(saved.first { $0.id == second.id }, names)
            #expect(one.startedAt == first.startedAt && one.endedAt == firstEnd.endedAt, names)
            #expect(Set(one.ledger.activeEntries.map(\.id)) == [cups[0].id, cups[2].id], names)
            #expect(one.latitude == 35 && one.longitude == 129, names)
            #expect(two.startedAt == second.startedAt && two.endedAt == at(secondStart), names)
            #expect(two.ledger.activeEntries == second.ledger.activeEntries.map { moved($0, to: two.id) }, names)
            #expect(two.latitude == 37.5 && two.longitude == 127, names)
            #expect(reminders.scheduled == [first.id, second.id], names)
            try reset(); reminders.scheduled = []
        }
    }

    private func moved(_ item: DrinkEntry, to id: UUID) -> DrinkEntry {
        DrinkEntry(id: item.id, sessionId: id, kindId: item.kindId, kindName: item.kindName, alcoholGrams: item.alcoholGrams,
                   loggedAt: item.loggedAt, source: item.source, isToastOnly: item.isToastOnly)
    }

    /// 1차의 종료가 오기 전에 2차를 끝내도, 1차가 진행 중인 술자리로 나타나지 않는다.
    @Test func secondEndsBeforeTheFirstIsResolved_firstDoesNotBecomeLive() throws {
        let second = try startSecond(at: 3000)
        let store = makeStore()
        store.receive(first); store.receiveEntry(cups[0])
        clock.now = at(4000)
        store.end(); store.tick()
        let relaunched = makeStore()
        relaunched.tick()
        #expect(relaunched.session == nil)
        relaunched.receiveEnd(firstEnd)
        #expect(try Set(records().map(\.id)) == [first.id, second.id])
        #expect(try records().first { $0.id == first.id }?.endedAt == firstEnd.endedAt)
    }

    /// 1차의 종료가 끝내 오지 않으면 3시간 규칙대로 마지막 잔 시각에 끝난 것으로 저장한다.
    @Test func firstWhoseEndNeverArrives_isSavedAtItsLastDrinkAfterThreeHours() throws {
        let second = try startSecond(at: 3000)
        let store = makeStore()
        store.receive(first); store.receiveEntry(cups[0])
        clock.now = at(5000); store.tapMain()
        clock.now = at(1100 + 10799); store.tick()
        #expect(try records().map(\.id) == [second.id])
        clock.now = at(1100 + 10800); store.tick()
        #expect(store.session?.id == second.id)
        #expect(try records().first { $0.id == first.id }?.endedAt == cups[0].loggedAt)
    }

    /// 워치가 1차를 끝내고 2차까지 시작했다. 2차 상태가 1차 종료보다 먼저 와도 섞이지 않는다.
    @Test(arguments: [false, true]) func secondFromTheWatchArrivingBeforeTheEndOfTheFirst_isNotMerged(asState: Bool) throws {
        let store = makeStore()
        store.receive(first); store.receiveEntry(cups[0])
        #expect(store.session?.id == first.id)
        var second = session(2000)
        let cup = entry(2100, source: .watch, sessionId: second.id)
        if asState {
            second.ledger.add(cup)
            store.receive(SessionStateMessage(session: second, recentEnds: [endedFirst]))
        } else {
            store.receive(SessionStartMessage(session: second, recentEnds: [endedFirst]))
            store.receiveEntry(cup)
        }
        #expect(store.session?.id == second.id)
        store.receiveEntry(cups[1]); store.receiveEnd(firstEnd)
        #expect(store.session?.id == second.id)
        #expect(store.session?.ledger.activeEntries == [cup])
        let record = try #require(try records().first { $0.id == first.id })
        #expect(record.endedAt == firstEnd.endedAt)
        #expect(record.entries?.count == 2)
    }

    /// 워치에서 센 1차는 iPhone 술자리와 겹쳤고, 1차를 끝낸 뒤 워치에서 2차를 시작했다. 1차 소식이 나중에 와도 2차는 끝나지 않는다.
    @Test func firstOverlappingThePhoneThenSecondOnTheWatch_secondSurvives() throws {
        let phone = try startSecond(at: 1050)
        let store = makeStore()
        let second = session(2000)
        store.receive(SessionStateMessage(session: second, recentEnds: [endedFirst]))
        store.receive(first); store.receiveEntry(cups[0]); store.receiveEnd(firstEnd)
        store.receive(SessionStartMessage(session: second, recentEnds: [endedFirst]))
        #expect(store.session == second)
        let record = try #require(try records().first { $0.owns(sessionId: first.id) })
        #expect(record.owns(sessionId: phone.id))
        #expect(record.endedAt == firstEnd.endedAt)
        #expect(record.entries?.count == 2)
    }

    /// iPhone 에서 끝낸 술자리와 진행 중인 술자리를 워치가 하나로 알고 끝냈다. 진행 중이던 것이 워치의 2차에 섞이지 않는다.
    @Test func watchEndedASessionThatIncludesAnAlreadyEndedOne_theNextOneStaysSeparate() throws {
        let store = makeStore()
        store.start()
        let old = try #require(store.session)
        clock.now = at(3100); store.end()
        let shared = session(3050)
        store.receive(shared); store.receiveEntry(entry(3200, source: .watch, sessionId: shared.id))
        #expect(store.session?.id == shared.id)
        var ended = old.absorbing(shared)
        ended.endedAt = at(3300)
        let second = session(4000)
        store.receive(SessionStateMessage(session: second, recentEnds: [ended]))
        #expect(store.session == second)
        #expect(try records().first { $0.owns(sessionId: shared.id) }?.endedAt == at(3300))
    }

    // MARK: - 하나로 합친다

    /// 끊긴 사이에 워치에서 시작한 술자리가 iPhone 에서 시작한 뒤에도 이어졌다. 종료까지 온 뒤의 결과는 순서와 상관없다.
    @Test(arguments: [3000, 13000] as [TimeInterval]) func overlappingSessions_becomeOneRecordInAnyOrder(phoneStart: TimeInterval) throws {
        var random = SeededRandom(state: 72)
        let early = stride(from: 1100, to: phoneStart, by: 3000).map { entry($0, source: .watch, sessionId: first.id) }
        let late = entry(phoneStart + 100, source: .watch, sessionId: first.id)
        let end = SessionEndMessage(sessionId: first.id, endedAt: at(phoneStart + 200))
        for _ in 0 ..< 60 {
            let phone = try startSecond(at: phoneStart)
            clock.now = at(phoneStart + 300)
            var steps: [(String, (PhoneSessionStore) -> Void)] = (early + [late]).map { cup in ("잔", { $0.receiveEntry(cup) }) }
            steps += [("시작", { $0.receive(first) }), ("종료", { $0.receiveEnd(end) })]
            let order = (steps + steps).shuffled(using: &random)
            let names = Comment(rawValue: order.map(\.0).joined(separator: " "))
            for step in order {
                step.1(makeStore())
            }
            #expect(makeStore().session == nil, names)
            let saved = try records()
            #expect(saved.map(\.id) == [first.id], names)
            #expect(saved.first?.owns(sessionId: phone.id) == true, names)
            #expect(saved.first?.entries?.count == early.count + 2, names)
            try reset()
        }
    }

    @Test func drinkAfterThePhoneStarted_mergesTheHeldSession() throws {
        let phone = try startSecond(at: 3000)
        let store = makeStore()
        store.receive(first); store.receiveEntry(cups[0])
        #expect(store.session == phone)
        store.receiveEntry(entry(3100, source: .watch, sessionId: first.id))
        #expect(store.session?.id == first.id)
        #expect(store.session?.owns(sessionId: phone.id) == true)
        #expect(store.session?.ledger.activeEntries.count == 3)
    }

    /// 워치가 진행 중이던 술자리에 iPhone 술자리를 합쳐 알려 오면 iPhone 도 합친다.
    @Test func stateMergedOnTheWatch_mergesTheHeldSession() throws {
        let phone = try startSecond(at: 3000)
        let store = makeStore()
        store.receive(first); store.receiveEntry(cups[0])
        var watch = first; watch.ledger.add(cups[0])
        store.receive(watch.absorbing(phone))
        #expect(store.session?.id == first.id)
        #expect(store.session?.ledger.activeEntries.count == 2)
        store.end()
        #expect(try records().map(\.id) == [first.id])
    }

    /// iPhone 에서 이미 끝낸 뒤에 겹쳤다는 것이 드러나면 그 기록에 합친다. 끝난 술자리가 다시 살아나지 않는다.
    @Test(arguments: ["잔", "종료", "합친 상태"], [true, false])
    func overlapFoundAfterThePhoneEnded_joinsThatRecord(evidence: String, held: Bool) throws {
        guard held || evidence == "합친 상태" else { return }
        let phone = try startSecond(at: 3000)
        let store = makeStore()
        if held { store.receive(first) }
        clock.now = at(4000); store.end()
        let relaunched = makeStore()
        switch evidence {
        case "잔": relaunched.receiveEntry(entry(3100, source: .watch, sessionId: first.id))
        case "종료": relaunched.receiveEntry(cups[0]); relaunched.receiveEnd(SessionEndMessage(sessionId: first.id, endedAt: at(3500)))
        default:
            var watch = first; watch.ledger.add(cups[0])
            relaunched.receive(watch.absorbing(phone))
        }
        #expect(relaunched.session == nil)
        #expect(try records().map(\.id) == [first.id])
        #expect(try records().first?.entries?.count == 2)
        #expect(try records().first?.endedAt == at(4000))
    }

    /// 기다리던 워치 술자리가 iPhone 술자리를 끝낸 뒤에도 이어지고 있으면 끝내지 않고 진행 중으로 띄운다.
    @Test func heldSessionStillGoingAfterThePhoneEnded_becomesLive() throws {
        let phone = try startSecond(at: 3000)
        let store = makeStore()
        store.receive(first)
        clock.now = at(4000); store.end()
        let late = entry(4100, source: .watch, sessionId: first.id)
        store.receiveEntry(late)
        #expect(store.session?.id == first.id)
        #expect(store.session?.ledger.activeEntries == [late])
        store.end()
        #expect(try Set(records().map(\.id)) == [first.id, phone.id])
    }

    /// 0잔으로 끝낸 iPhone 술자리를 워치가 합쳐 알려 와도 다시 살아나지 않고 워치 잔은 남는다.
    @Test func stateMergedOnTheWatchAfterAnEmptyEnd_keepsTheWatchDrinks() throws {
        let store = makeStore()
        store.start()
        let phone = try #require(store.session)
        store.end()
        var watch = first; watch.ledger.add(cups[0])
        store.receive(watch.absorbing(phone))
        #expect(store.session == nil)
        #expect(try records().map(\.id) == [first.id])
        #expect(try records().first?.entries?.count == 1)
    }

    /// 시작 메시지만으로는 1차를 끝냈는지 알 수 없다. 종료하지 않은 채 시작한 2차는 지금처럼 합친다.
    @Test func watchSessionStartedWhileThePhoneOneIsOpen_mergesAtOnce() throws {
        let phone = try startSecond(at: 3000)
        let store = makeStore()
        let watch = session(4000)
        store.receive(watch)
        #expect(store.session?.id == phone.id)
        #expect(store.session?.owns(sessionId: watch.id) == true)
    }
}
