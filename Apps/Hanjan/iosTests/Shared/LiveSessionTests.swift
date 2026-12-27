import Foundation
@testable import Hanjan
import Testing

struct LiveSessionTests {
    @Test func toastEvery3_fillsOneDotPerToastOnlyAndEmptiesAfterDrink() {
        var s = session(); s.setToast(every: 3, at: s.startedAt)
        for turn in 1 ... 9 {
            let filled = (turn - 1) % 3
            #expect(s.toastProgress == ToastProgress(filled: filled, total: 2))
            #expect(s.toastProgress?.isDrinkTurn == (filled == 2))
            tap(&s, turn)
        }
        #expect(s.toastProgress?.filled == 0)
        #expect(s.ledger.drinkEntries.count == 3)
    }

    @Test func toastEvery2_alternatesOneDot() {
        var s = session(); s.setToast(every: 2, at: s.startedAt)
        #expect(s.toastProgress == ToastProgress(filled: 0, total: 1))
        tap(&s, 1)
        #expect(s.toastProgress == ToastProgress(filled: 1, total: 1))
        #expect(s.toastProgress?.isDrinkTurn == true)
        tap(&s, 2)
        #expect(s.toastProgress == ToastProgress(filled: 0, total: 1))
    }

    @Test func toastEvery3_undoMovesTurnBackOneStep() throws {
        var s = session(); s.setToast(every: 3, at: s.startedAt)
        for turn in 1 ... 3 {
            tap(&s, turn)
        }
        try s.ledger.remove(id: #require(s.ledger.last?.id))
        #expect(s.toastProgress == ToastProgress(filled: 2, total: 2))
        try s.ledger.remove(id: #require(s.ledger.last?.id))
        #expect(s.toastProgress == ToastProgress(filled: 1, total: 2))
    }

    @Test func toastDotsLabel_saysToastOnlyCountUntilDrinkTurn() {
        #expect(ToastDotsLabel.text(filled: 0, total: 2) == "짠만 2번 중 0번")
        #expect(ToastDotsLabel.text(filled: 1, total: 2) == "짠만 2번 중 1번")
        #expect(ToastDotsLabel.text(filled: 2, total: 2) == "한 잔 마실 차례")
    }

    @Test func toastOff_alwaysDrink() {
        let s = session(); #expect(s.toastProgress == nil); #expect(!s.makeEntry(
            id: UUID(),
            at: Date(),
            kind: DrinkPresets.soju,
            source: .phone
        ).isToastOnly)
    }

    @Test func setToastMidSession_restartsCycle() {
        var s = session(); for i in 1 ... 5 {
            s.ledger.add(entry(Double(i)))
        }; s.setToast(
            every: 3,
            at: Date(timeIntervalSince1970: 6)
        ); #expect(s.toastProgress?.filled == 0); s.ledger.add(entry(7)); s.ledger.add(entry(8)); #expect(s.toastProgress?.isDrinkTurn == true)
    }

    @Test func merging_laterToastChangeWins() {
        var a = session(); var b = a; a.setToast(every: 2, at: Date(timeIntervalSince1970: 1)); b.setToast(
            every: 3,
            at: Date(timeIntervalSince1970: 2)
        ); #expect(a.merging(b).toast == b.toast)
    }

    @Test func lateEntryAfterEnd_mergesIntoEndedSession() {
        var a = session(); var b = a; a.endedAt = Date(); b.ledger.add(entry()); let merged = a
            .merging(b); #expect(merged.endedAt == a.endedAt); #expect(merged.ledger.activeEntries.count == 1)
    }

    @Test func absorbing_keepsEarlierIdAndAllEntries() {
        var a = session(0); var b = session(10); a.ledger.add(entry()); b.ledger.add(entry()); let result = b
            .absorbing(a); #expect(result.id == a.id); #expect(result.ledger.activeEntries.count == 2)
    }

    @Test func shouldAutoEnd_after3HoursFromLastEntry() {
        var s = session(); s.ledger
            .add(entry(10)); #expect(!s.shouldAutoEnd(now: Date(timeIntervalSince1970: 10 + 10740))); #expect(s
                .shouldAutoEnd(now: Date(timeIntervalSince1970: 10 + 10800)))
    }

    /// 주 버튼을 한 번 누른 것과 같다.
    private func tap(_ s: inout LiveSession, _ turn: Int) {
        s.ledger.add(s.makeEntry(
            id: UUID(),
            at: s.startedAt.addingTimeInterval(Double(turn)),
            kind: DrinkPresets.soju,
            source: .phone
        ))
    }
}

struct ContractPersistenceTests {
    @Test func absorbing_recordsLaterSessionId() {
        let early = session(0); var late = session(10); late.ledger.add(entry(11, sessionId: late.id))
        let merged = early.absorbing(late)
        #expect(merged.id == early.id)
        #expect(merged.owns(sessionId: late.id))
        #expect(merged.merging(merged).mergedSessionIds == [late.id])
    }

    @Test func ledgerRestore_keepsRemovedIds() {
        let e = entry(1); var ledger = DrinkLedger(); ledger.remove(id: e.id)
        var restored = DrinkLedger(entries: [], removedIds: ledger.removedIds)
        restored.add(e)
        #expect(restored.activeEntries.isEmpty)
    }

    @Test @MainActor func sessionRecord_roundTripsRemovedAndMergedIds() {
        var live = session(0); let kept = entry(1, sessionId: live.id); let gone = UUID(); let other = UUID()
        live.ledger.add(kept); live.ledger.remove(id: gone); live.mergedSessionIds = [other]
        let record = SessionRecord(); record.apply(live)
        record.entries = [EntryRecord(
            id: kept.id,
            kindId: kept.kindId,
            kindName: kept.kindName,
            alcoholGrams: kept.alcoholGrams,
            loggedAt: kept.loggedAt
        )]
        #expect(record.removedEntryIds == [gone])
        #expect(record.owns(sessionId: other))
        #expect(record.ledger.activeEntries.map(\.id) == [kept.id])
        var late = record.ledger; late.add(DrinkEntry(
            id: gone,
            sessionId: live.id,
            kindId: kept.kindId,
            kindName: "소주",
            alcoholGrams: 6,
            loggedAt: Date(),
            source: .watch,
            isToastOnly: false
        ))
        #expect(late.activeEntries.count == 1)
    }
}
