import Foundation
@testable import Hanjan
import Testing

@MainActor struct ToastNoticeTests {
    /// 2초 타이머 대역. 테스트가 원하는 순서로 만료시킨다.
    private final class Timers {
        var expirations: [@MainActor () -> Void] = []
    }

    private let timers = Timers()

    private func notice(showing live: LiveSession) -> ToastNotice {
        let value = ToastNotice { [timers] in timers.expirations.append($0) }
        value.sessionChanged(live)
        return value
    }

    private func live(every: Int?) -> LiveSession {
        var value = session()
        value.setToast(every: every, at: value.startedAt)
        return value
    }

    @Test func toastOn_keepsShowingRatio() {
        #expect(notice(showing: live(every: 2)).message == "2번 중 1번만 마셔요")
        #expect(notice(showing: live(every: 3)).message == "3번 중 1번만 마셔요")
        #expect(notice(showing: live(every: nil)).message == nil)
        #expect(timers.expirations.isEmpty)
    }

    @Test func toastOnlyTap_returnsToRatioAfterExpiry() {
        let value = notice(showing: live(every: 3))
        value.drank(entry(1, toast: true))
        #expect(value.message == "짠만 했어요")
        timers.expirations[0]()
        #expect(value.message == "3번 중 1번만 마셔요")
    }

    @Test func undo_namesWhatWasRemoved() {
        let value = notice(showing: live(every: 2))
        value.undid(entry(1, toast: true))
        #expect(value.message == "짠만 취소됨")
        value.undid(entry(2))
        #expect(value.message == "소주 1잔 취소됨")
    }

    @Test func repeatedTaps_earlierExpiryDoesNotCutLaterMessage() {
        let value = notice(showing: live(every: 3))
        value.drank(entry(1, toast: true))
        value.undid(entry(1, toast: true))
        timers.expirations[0]()
        #expect(value.message == "짠만 취소됨")
        timers.expirations[1]()
        #expect(value.message == "3번 중 1번만 마셔요")
    }

    @Test func drinkTap_replacesStaleToastOnlyMessage() {
        let value = notice(showing: live(every: 2))
        value.drank(entry(1, toast: true))
        value.drank(entry(2))
        #expect(value.message == "2번 중 1번만 마셔요")
    }

    @Test func toastOff_drinkTapKeepsUndoMessage() {
        let value = notice(showing: live(every: nil))
        value.undid(entry(1))
        value.drank(entry(2))
        #expect(value.message == "소주 1잔 취소됨")
        timers.expirations[0]()
        #expect(value.message == nil)
    }

    /// 이 기기에서 눌렀든 상대 기기에서 바꿨든 세션이 바뀐 것만 본다.
    @Test func modeChange_replacesPendingMessageWithNewRatio() {
        var current = live(every: 2)
        let value = notice(showing: current)
        value.drank(entry(1, toast: true))
        current.setToast(every: 3, at: current.startedAt.addingTimeInterval(2))
        value.sessionChanged(current)
        #expect(value.message == "3번 중 1번만 마셔요")
    }

    @Test func turningOff_saysOffThenDisappears() {
        var current = live(every: 3)
        let value = notice(showing: current)
        current.setToast(every: nil, at: current.startedAt.addingTimeInterval(1))
        value.sessionChanged(current)
        #expect(value.message == "짠 모드 끔")
        timers.expirations[0]()
        #expect(value.message == nil)
    }

    @Test func sameModeUpdate_keepsPendingMessage() {
        var current = live(every: 3)
        let value = notice(showing: current)
        value.drank(entry(1, toast: true))
        current.ledger.add(entry(2, toast: true))
        value.sessionChanged(current)
        #expect(value.message == "짠만 했어요")
    }

    @Test func defaultTimer_returnsToRatioAfterTwoSeconds() async throws {
        let value = ToastNotice()
        value.sessionChanged(live(every: 3))
        value.drank(entry(1, toast: true))
        try await Task.sleep(for: .seconds(1))
        #expect(value.message == "짠만 했어요")
        try await Task.sleep(for: .seconds(2))
        #expect(value.message == "3번 중 1번만 마셔요")
    }

    @Test func endedOrNewSession_saysNothingAboutOff() {
        let value = notice(showing: live(every: 3))
        value.sessionChanged(nil)
        #expect(value.message == nil)
        value.sessionChanged(live(every: nil))
        #expect(value.message == nil)
    }
}
