import ConnectivityCore
import Foundation
@testable import Hanjan_Watch_App
import Testing

/// iPhone 으로 센 1차가 끝난 뒤 워치에서 2차를 시작했다. 1차 소식이 늦게 와도 2차는 그대로다.
@MainActor struct WatchBackToBackSessionTests {
    private final class Clock {
        var now = Date(timeIntervalSince1970: 3000)
    }

    private final class Outbox {
        var messages: [any ConnectivityMessage] = []
        var states: [SessionStateMessage] {
            messages.compactMap { $0 as? SessionStateMessage }
        }
    }

    private let clock = Clock()
    private let outbox = Outbox()
    private let defaults: UserDefaults
    private let first: LiveSession
    private let cups: [DrinkEntry]
    private let firstEnd: SessionEndMessage

    init() throws {
        defaults = try #require(UserDefaults(suiteName: "WatchBackToBackSessionTests.\(UUID())"))
        let value = LiveSession(id: UUID(), startedAt: Date(timeIntervalSince1970: 1000), limit: 8, currentKindId: DrinkPresets.soju.id,
                                latitude: 35, longitude: 129)
        first = value
        cups = [1100, 1200].map {
            value.makeEntry(id: UUID(), at: Date(timeIntervalSince1970: $0), kind: DrinkPresets.soju, source: .phone)
        }
        firstEnd = SessionEndMessage(sessionId: value.id, endedAt: Date(timeIntervalSince1970: 1500))
    }

    private func makeStore() -> WatchSessionStore {
        WatchSessionStore(defaults: defaults, now: { [clock] in clock.now }, send: { [outbox] message, _ in outbox.messages.append(message) })
    }

    @Test(arguments: [1501, 3000, 11000, 12050, 13000] as [TimeInterval])
    func firstCountedOnThePhone_neverTouchesTheSecond(secondStart: TimeInterval) throws {
        var random = SystemRandomNumberGenerator()
        var state = first
        state.ledger.add(cups[0]); state.ledger.add(cups[1])
        let steps: [(String, (WatchSessionStore) -> Void)] = [
            ("시작", { $0.receive(SessionStartMessage(session: first)) }),
            ("상태", { $0.receive(SessionStateMessage(session: state)) }),
            ("잔0", { $0.receive(EntryAddMessage(entry: cups[0])) }),
            ("잔1", { $0.receive(EntryAddMessage(entry: cups[1])) }),
            ("취소1", { $0.receive(EntryRemoveMessage(sessionId: first.id, entryId: cups[1].id)) }),
            ("종료", { $0.receive(firstEnd) }),
            ("끝난 상태", { $0.receive(SessionStateMessage.ended(first)) }),
        ]
        clock.now = Date(timeIntervalSince1970: secondStart)
        let store = makeStore()
        store.start(); store.tapMain(); store.cycleToast()
        let second = try #require(store.session)
        for _ in 0 ..< 50 {
            defaults.removeObject(forKey: "hanjan.watch.endedSessionIds")
            let order = (steps + steps).shuffled(using: &random)
            let names = Comment(rawValue: order.map(\.0).joined(separator: " "))
            for step in order {
                let store = makeStore()
                step.1(store)
                #expect(store.session == second, names)
            }
        }
    }

    /// 워치가 함께 세던 1차를 iPhone 에서 끝내고 2차를 시작했다. 2차 상태가 1차 종료보다 먼저 와도 2차가 살아남는다.
    @Test func secondFromThePhoneArrivingBeforeTheEndOfTheFirst_isNotMerged() {
        let store = makeStore()
        store.receive(SessionStartMessage(session: first)); store.receive(EntryAddMessage(entry: cups[0]))
        let second = LiveSession(id: UUID(), startedAt: Date(timeIntervalSince1970: 2000), limit: 8, currentKindId: DrinkPresets.soju.id)
        var ended = first
        ended.endedAt = firstEnd.endedAt
        store.receive(SessionStateMessage(session: second, recentEnds: [ended]))
        #expect(store.session == second)
        store.receive(firstEnd); store.receive(SessionStateMessage.ended(first))
        #expect(store.session == second)
    }

    /// 워치에서 끝낸 술자리를 다음 술자리와 함께 알린다. 앱을 다시 켜도 잊지 않는다.
    @Test func nextSession_carriesTheEndOfThePreviousOne() throws {
        let store = makeStore()
        store.start()
        var old = try #require(store.session)
        store.tapMain(); store.end()
        old.endedAt = clock.now
        clock.now += 100
        makeStore().start()
        let start = try #require(outbox.messages.compactMap { $0 as? SessionStartMessage }.last)
        #expect(start.session.id != old.id)
        #expect(start.recentEnds == [old])
        #expect(outbox.states.last?.recentEnds == [old])
    }

    /// 진행 중인 워치 술자리에 iPhone 술자리가 합쳐지면 그 결과를 한 번만 알린다. iPhone 은 이것으로 겹쳤다는 것을 안다.
    @Test func mergingAPhoneSession_tellsThePhoneOnce() throws {
        let store = makeStore()
        store.start(); store.tapMain()
        let mine = try #require(store.session)
        let phone = LiveSession(id: UUID(), startedAt: Date(timeIntervalSince1970: 3100), limit: 8, currentKindId: DrinkPresets.soju.id)
        outbox.messages = []
        store.receive(SessionStartMessage(session: phone))
        #expect(store.session?.id == mine.id)
        #expect(outbox.states.map { $0.session?.mergedSessionIds } == [[phone.id]])
        store.receive(SessionStartMessage(session: phone)); store.receive(SessionStateMessage(session: store.session))
        #expect(outbox.messages.count == 1)
    }

    /// 끊긴 사이에 먼저 시작한 iPhone 술자리가 아직 이어지고 있으면 하나로 합친다.
    @Test func phoneSessionStillGoingAfterTheWatchStarted_merges() throws {
        let store = makeStore()
        store.start(); store.tapMain()
        let mine = try #require(store.session)
        var phone = first
        phone.ledger.add(cups[0])
        store.receive(SessionStateMessage(session: phone))
        #expect(store.session == mine)
        phone.ledger.add(phone.makeEntry(id: UUID(), at: Date(timeIntervalSince1970: 3100), kind: DrinkPresets.soju, source: .phone))
        store.receive(SessionStateMessage(session: phone))
        #expect(store.session?.id == first.id)
        #expect(store.session?.owns(sessionId: mine.id) == true)
        #expect(store.session?.ledger.activeEntries.count == 3)
    }

    /// 워치에서 끝낸 술자리가 섞인 iPhone 상태가 늦게 와도 새 술자리에 합치지 않는다.
    @Test func stateOwningAnEndedSession_isIgnored() throws {
        let store = makeStore()
        store.start()
        let old = try #require(store.session)
        store.end()
        clock.now += 100
        store.start()
        let fresh = try #require(store.session)
        var phone = first.absorbing(old)
        phone.ledger.add(phone.makeEntry(id: UUID(), at: clock.now + 10, kind: DrinkPresets.soju, source: .phone))
        store.receive(SessionStateMessage(session: phone))
        #expect(store.session == fresh)
    }

    /// 워치 1차와 겹쳤던 iPhone 술자리는 1차 종료를 받으면 끝난다. 그 전에 온 상태를 2차에 합치면 2차까지 끝나 버린다.
    @Test func phoneSessionThatOverlappedTheFirst_isNotMergedIntoTheSecond() throws {
        let store = makeStore()
        store.start(); store.tapMain()
        clock.now += 100
        store.end()
        clock.now += 100
        store.start(); store.tapMain()
        let second = try #require(store.session)
        var phone = first
        phone.ledger.add(phone.makeEntry(id: UUID(), at: clock.now + 10, kind: DrinkPresets.soju, source: .phone))
        store.receive(SessionStateMessage(session: phone))
        #expect(store.session == second)
        store.receive(SessionEndMessage(sessionId: phone.id, endedAt: clock.now + 10))
        #expect(store.session == second)
    }

    /// 겹쳐 있던 술자리를 iPhone 에서 끝내고 iPhone 에서 2차를 시작했다. 그 뒤로 워치를 쓰지 않았으면 워치의 1차도 함께 끝나고 2차만 남는다.
    /// 잔을 눌렀다 취소했어도 워치를 쓰고 있었으므로 끝내지 않고 2차와 합친다.
    @Test(arguments: [false, true]) func phoneEndedTheSharedSessionAndStartedTheNext(usedAfterwards: Bool) throws {
        let store = makeStore()
        store.start(); store.tapMain()
        let mine = try #require(store.session)
        var ended = LiveSession(id: UUID(), startedAt: clock.now + 50, limit: 8, currentKindId: DrinkPresets.soju.id)
        ended.endedAt = clock.now + 100
        let second = LiveSession(id: UUID(), startedAt: clock.now + 200, limit: 8, currentKindId: DrinkPresets.soju.id)
        let endedAt = clock.now + 100
        if usedAfterwards { clock.now += 300; store.tapMain(); store.undo() }
        outbox.messages = []
        store.receive(SessionStateMessage.ended(ended))
        store.receive(SessionStateMessage(session: second, recentEnds: [ended]))
        guard !usedAfterwards else {
            #expect(store.session?.id == mine.id)
            #expect(store.session?.owns(sessionId: second.id) == true)
            return
        }
        #expect(store.session == second)
        #expect(outbox.messages.compactMap { $0 as? SessionEndMessage } == [SessionEndMessage(sessionId: mine.id, endedAt: endedAt)])
    }
}
