import ConnectivityCore
import Foundation
@testable import Hanjan
import SwiftData
import Testing

@MainActor struct PhoneSessionStoreTests {
    @Test func lateEndedSessionDoesNotEndCurrentSession() throws {
        UserDefaults.standard.removeObject(forKey: "phoneLiveSession")
        defer { UserDefaults.standard.removeObject(forKey: "phoneLiveSession") }
        let container = try ModelContainer(for: Schema(HanjanSchema.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let archive = SessionArchive(context: container.mainContext)
        let store = PhoneSessionStore(connectivity: ConnectivityService(), archive: archive, settings: AppSettings())
        store.start()
        let currentId = try #require(store.session?.id)
        var ended = session(0)
        ended.ledger.add(entry(1, sessionId: ended.id))
        ended.endedAt = Date(timeIntervalSince1970: 100)
        store.receive(ended)
        #expect(store.session?.id == currentId)
        #expect(try archive.record(owning: ended.id)?.endedAt == ended.endedAt)
    }

    private func makeStore(_ defaults: UserDefaults, now: @escaping () -> Date) throws -> (PhoneSessionStore, ModelContainer) {
        let container = try ModelContainer(for: Schema(HanjanSchema.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        return (PhoneSessionStore(connectivity: ConnectivityService(), archive: SessionArchive(context: container.mainContext),
                                  settings: AppSettings(defaults: defaults), now: now, defaults: defaults), container)
    }

    @Test func cycleToast_togglesBetweenOffAndTwo() throws {
        let (store, container) = try makeStore(#require(UserDefaults(suiteName: UUID().uuidString)), now: Date.init)
        defer { withExtendedLifetime(container) {} }
        store.start()
        for expected in [2, nil, 2, nil] {
            store.cycleToast()
            #expect(store.session?.toast.every == expected)
        }
    }

    /// 예전 빌드는 3번 중 1번으로 켠 진행 중 기록을 저장해 뒀을 수 있다.
    @Test func savedEveryThree_isKeptAndOneTapTurnsItOff() throws {
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        var saved = session(100)
        saved.setToast(every: 3, at: saved.startedAt)
        saved.ledger.add(saved.makeEntry(id: UUID(), at: Date(timeIntervalSince1970: 101), kind: DrinkPresets.soju, source: .phone))
        try defaults.set(JSONEncoder().encode(saved), forKey: "phoneLiveSession")
        let (store, container) = try makeStore(defaults, now: { Date(timeIntervalSince1970: 102) })
        defer { withExtendedLifetime(container) {} }
        #expect(store.session?.toast.every == 3)
        store.cycleToast()
        #expect(store.session?.toast.every == nil)
        #expect(store.session?.ledger.activeEntries == saved.ledger.activeEntries)
    }

    @Test func staleSnapshotAndEndDoNotAffectNewSession() throws {
        var time = Date(timeIntervalSince1970: 100)
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        let (store, container) = try makeStore(defaults, now: { time })
        defer { withExtendedLifetime(container) {} }
        store.start(); store.tapMain()
        let old = try #require(store.session)
        store.end(); time.addTimeInterval(10); store.start()
        let fresh = try #require(store.session)
        store.receive(old)
        store.receiveEnd(SessionEndMessage(sessionId: old.id, endedAt: time))
        #expect(store.session == fresh)
        let (restored, restoredContainer) = try makeStore(defaults, now: { time })
        defer { withExtendedLifetime(restoredContainer) {} }
        restored.receive(old)
        #expect(restored.session == fresh)
    }

    @Test func sessionsStartedOneMinuteApartMergeAndAbsorbedEndFinishesSession() throws {
        let time = Date(timeIntervalSince1970: 100)
        let (store, container) = try makeStore(#require(UserDefaults(suiteName: UUID().uuidString)), now: { time })
        defer { withExtendedLifetime(container) {} }
        store.start()
        let primary = try #require(store.session)
        let other = session(160)
        store.receive(other)
        #expect(store.session?.id == primary.id)
        #expect(store.session?.owns(sessionId: other.id) == true)
        store.receiveEnd(SessionEndMessage(sessionId: other.id, endedAt: time.addingTimeInterval(60)))
        #expect(store.session == nil)
        store.receive(other)
        #expect(store.session == nil)
        store.receive(primary)
        #expect(store.session == nil)
    }

    @Test func inactiveSessionAfterThreeHoursAndEndedSnapshotsAreIgnored() throws {
        let (store, container) = try makeStore(#require(UserDefaults(suiteName: UUID().uuidString)), now: { Date(timeIntervalSince1970: 10911) })
        defer { withExtendedLifetime(container) {} }
        store.start()
        let fresh = try #require(store.session)
        var old = session(100)
        old.ledger.add(old.makeEntry(id: UUID(), at: Date(timeIntervalSince1970: 110), kind: DrinkPresets.soju, source: .watch))
        store.receive(old)
        #expect(store.session == fresh)
        old.endedAt = Date(timeIntervalSince1970: 150)
        store.receive(old)
        #expect(store.session == fresh)
    }

    @Test func remembersOnlyTwentyEndedIds() throws {
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        let (store, container) = try makeStore(defaults, now: Date.init)
        defer { withExtendedLifetime(container) {} }
        var ids: [UUID] = []
        for _ in 0 ..< 21 {
            store.start(); try ids.append(#require(store.session?.id)); store.end()
        }
        let saved = try #require(defaults.stringArray(forKey: "hanjan.phone.endedSessionIds"))
        #expect(saved.count == 20)
        #expect(!saved.contains(ids[0].uuidString))
        #expect(saved.contains(ids[20].uuidString))
    }
}
