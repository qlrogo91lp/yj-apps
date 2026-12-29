import Foundation
@testable import Hanjan_Watch_App
import Testing

@MainActor struct WatchSessionStoreTests {
    private func defaults() -> UserDefaults {
        let name = "WatchSessionStoreTests.\(UUID())"
        return UserDefaults(suiteName: name)!
    }

    @Test func tapThreeThenUndo() {
        let store = WatchSessionStore(defaults: defaults(), now: { Date(timeIntervalSince1970: 100) })
        store.start(); store.tapMain(); store.tapMain(); store.tapMain(); store.undo()
        #expect(store.session?.ledger.drinkEntries.count == 2)
    }

    @Test func cycleToast_togglesBetweenOffAndTwo() {
        let store = WatchSessionStore(defaults: defaults())
        store.start()
        for expected in [2, nil, 2, nil] {
            store.cycleToast()
            #expect(store.session?.toast.every == expected)
        }
    }

    @Test func toastEveryTwoDrinksOnce() {
        var time = Date(timeIntervalSince1970: 100)
        let store = WatchSessionStore(defaults: defaults(), now: { time })
        store.start(); store.cycleToast()
        for _ in 0 ..< 2 {
            time.addTimeInterval(1); store.tapMain()
        }
        #expect(store.session?.ledger.drinkEntries.count == 1)
        #expect(store.session?.ledger.activeEntries.count == 2)
    }

    /// 예전 빌드는 3번 중 1번으로 켠 진행 중 기록을 저장해 뒀을 수 있다.
    @Test func savedEveryThree_isKeptAndOneTapTurnsItOff() throws {
        let storage = defaults()
        var saved = LiveSession(id: UUID(), startedAt: Date(timeIntervalSince1970: 100), limit: 8, currentKindId: DrinkPresets.soju.id)
        saved.setToast(every: 3, at: saved.startedAt)
        saved.ledger.add(saved.makeEntry(id: UUID(), at: Date(timeIntervalSince1970: 101), kind: DrinkPresets.soju, source: .watch))
        try storage.set(JSONEncoder().encode(saved), forKey: "hanjan.watch.session")
        let store = WatchSessionStore(defaults: storage, now: { Date(timeIntervalSince1970: 102) })
        #expect(store.session?.toast.every == 3)
        store.cycleToast()
        #expect(store.session?.toast.every == nil)
        #expect(store.session?.ledger.activeEntries == saved.ledger.activeEntries)
    }

    @Test func autoEndClearsLocalSession() {
        var time = Date(timeIntervalSince1970: 100)
        let storage = defaults()
        let store = WatchSessionStore(defaults: storage, now: { time })
        store.start(); time.addTimeInterval(10800); store.tick()
        #expect(store.session == nil)
        #expect(WatchSessionStore(defaults: storage).session == nil)
    }

    @Test func incomingStateMergesWithoutLosingEntries() throws {
        let store = WatchSessionStore(defaults: defaults())
        store.start()
        let old = try #require(store.session)
        store.tapMain()
        store.receive(SessionStateMessage(session: old))
        #expect(store.session?.ledger.activeEntries.count == 1)
    }

    @Test func restoresSession() {
        let storage = defaults()
        let store = WatchSessionStore(defaults: storage)
        store.start(); store.tapMain()
        let restored = WatchSessionStore(defaults: storage)
        #expect(restored.session == store.session)
    }

    @Test func staleSnapshotAndEndDoNotAffectNewSession() throws {
        var time = Date(timeIntervalSince1970: 100)
        let storage = defaults()
        let store = WatchSessionStore(defaults: storage, now: { time })
        store.start(); store.tapMain()
        let old = try #require(store.session)
        store.end(); time.addTimeInterval(10); store.start()
        let fresh = try #require(store.session)
        store.receive(SessionStateMessage(session: old))
        store.receive(SessionEndMessage(sessionId: old.id, endedAt: time))
        #expect(store.session == fresh)
        let restored = WatchSessionStore(defaults: storage, now: { time })
        restored.receive(SessionStateMessage(session: old))
        #expect(restored.session == fresh)
    }

    @Test func sessionsStartedOneMinuteApartMergeAndAbsorbedEndFinishesSession() throws {
        let time = Date(timeIntervalSince1970: 100)
        let store = WatchSessionStore(defaults: defaults(), now: { time })
        store.start()
        let primary = try #require(store.session)
        let other = LiveSession(id: UUID(), startedAt: time.addingTimeInterval(60), limit: 8, currentKindId: DrinkPresets.soju.id)
        store.receive(SessionStateMessage(session: other))
        #expect(store.session?.id == primary.id)
        #expect(store.session?.owns(sessionId: other.id) == true)
        store.receive(SessionEndMessage(sessionId: other.id, endedAt: time.addingTimeInterval(60)))
        #expect(store.session == nil)
        store.receive(SessionStateMessage(session: other))
        #expect(store.session == nil)
        store.receive(SessionStateMessage(session: primary))
        #expect(store.session == nil)
    }

    @Test func inactiveSessionAfterThreeHoursAndEndedSnapshotsAreIgnored() throws {
        let store = WatchSessionStore(defaults: defaults(), now: { Date(timeIntervalSince1970: 10911) })
        store.start()
        let fresh = try #require(store.session)
        var old = LiveSession(id: UUID(), startedAt: Date(timeIntervalSince1970: 100), limit: 8, currentKindId: DrinkPresets.soju.id)
        old.ledger.add(old.makeEntry(id: UUID(), at: Date(timeIntervalSince1970: 110), kind: DrinkPresets.soju, source: .phone))
        store.receive(SessionStateMessage(session: old))
        #expect(store.session == fresh)
        old.endedAt = Date(timeIntervalSince1970: 150)
        store.receive(SessionStateMessage(session: old))
        #expect(store.session == fresh)
    }

    @Test func laterSessionMergesOnlyWithinThreeHoursOfTheLastDrink() {
        let first = LiveSession(id: UUID(), startedAt: Date(timeIntervalSince1970: 100), limit: 8, currentKindId: DrinkPresets.soju.id)
        let boundary = LiveSession(id: UUID(), startedAt: Date(timeIntervalSince1970: 10900), limit: 8, currentKindId: DrinkPresets.soju.id)
        let later = LiveSession(id: UUID(), startedAt: Date(timeIntervalSince1970: 10901), limit: 8, currentKindId: DrinkPresets.soju.id)
        #expect(boundary.wasOpen(alongside: first))
        #expect(!later.wasOpen(alongside: first))
        // 먼저 시작한 술자리는 상대가 시작한 뒤에도 열려 있었다는 증거가 있어야 한다.
        #expect(!first.wasOpen(alongside: boundary))
    }

    @Test func remembersOnlyTwentyEndedIds() throws {
        let storage = defaults()
        let store = WatchSessionStore(defaults: storage)
        var ids: [UUID] = []
        for _ in 0 ..< 21 {
            store.start(); try ids.append(#require(store.session?.id)); store.end()
        }
        let saved = try #require(storage.stringArray(forKey: "hanjan.watch.endedSessionIds"))
        #expect(saved.count == 20)
        #expect(!saved.contains(ids[0].uuidString))
        #expect(saved.contains(ids[20].uuidString))
    }

    /// 워치 앱을 다시 켜면 남아 있던 "진행 중 없음" 값을 다시 읽는다. 그 뒤에 시작한 술자리는 지우면 안 된다.
    @Test func noSessionStateForAnOldSession_keepsTheNewOne() {
        let storage = defaults()
        let store = WatchSessionStore(defaults: storage)
        store.start(); store.tapMain()
        let current = store.session
        store.receive(SessionStateMessage(session: nil, endedSessionIds: [UUID()]))
        #expect(store.session == current)
        #expect(WatchSessionStore(defaults: storage).session == current)
    }

    @Test func noSessionStateWithoutIds_keepsTheSession() {
        let store = WatchSessionStore(defaults: defaults())
        store.start()
        let current = store.session
        store.receive(SessionStateMessage(session: nil))
        #expect(store.session == current)
    }

    @Test func noSessionStateForTheCurrentSession_clearsIt() throws {
        let storage = defaults()
        let store = WatchSessionStore(defaults: storage)
        store.start()
        let current = try #require(store.session)
        store.receive(SessionStateMessage(session: nil, endedSessionIds: [current.id, UUID()]))
        #expect(store.session == nil)
        #expect(WatchSessionStore(defaults: storage).session == nil)
        store.receive(SessionStateMessage(session: current))
        #expect(store.session == nil)
    }
}
