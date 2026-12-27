import Foundation
@testable import Hanjan_Watch_App
import Testing

@MainActor struct SessionViewModelTests {
    private func store(now: @escaping () -> Date) -> WatchSessionStore {
        WatchSessionStore(defaults: UserDefaults(suiteName: "SessionViewModelTests.\(UUID())")!, now: now)
    }

    @Test func noticeFollowsModeChangedOnEitherDevice() throws {
        var time = Date(timeIntervalSince1970: 100)
        let store = store(now: { time })
        store.start()
        let viewModel = SessionViewModel(store: store)

        store.cycleToast()
        #expect(viewModel.notice == "2번 중 1번만 마셔요")

        var fromPhone = try #require(store.session)
        time.addTimeInterval(1)
        fromPhone.setToast(every: nil, at: time)
        store.receive(SessionStateMessage(session: fromPhone))
        #expect(viewModel.notice == "짠 모드 끔")

        time.addTimeInterval(1)
        fromPhone.setToast(every: 2, at: time)
        store.receive(SessionStateMessage(session: fromPhone))
        #expect(viewModel.notice == "2번 중 1번만 마셔요")

        viewModel.tapMain()
        #expect(viewModel.notice == "짠만 했어요")
        viewModel.undo()
        #expect(viewModel.notice == "짠만 취소됨")
    }
}
