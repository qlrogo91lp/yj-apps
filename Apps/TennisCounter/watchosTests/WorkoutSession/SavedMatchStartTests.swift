import Foundation
@testable import TennisCounter_Watch_App
import Testing

@MainActor
struct SavedMatchStartTests {
    private let first = MatchOptions(mode: .oneSet, noAdRule: true, tieBreakAt: 5)
    private let second = MatchOptions(mode: .bestOfThree, noAdRule: false, tieBreakAt: 6)

    @Test func secondTap_keepsTheFirstMatch() {
        let vm = WorkoutSessionViewModel()
        #expect(vm.startSelectedMatch(options: first))
        let id = vm.currentSession()?.id
        vm.scoreVM.myGameScore = 3

        #expect(!vm.startSelectedMatch(options: second))
        #expect(vm.currentSession()?.id == id)
        #expect(vm.currentSession()?.options == first)
        #expect(vm.scoreVM.myGameScore == 3)
        #expect(vm.isDriver)
    }

    /// iPhone 에서 시작한 경기가 먼저 들어왔으면 늦게 닿은 누름이 그 경기를 빼앗지 않는다.
    @Test func tapAfterRemoteStart_keepsTheRemoteMatch() {
        let vm = WorkoutSessionViewModel()
        vm.startMatch(options: second, sessionId: UUID(), matchId: UUID(), isRemote: true)
        #expect(!vm.startSelectedMatch(options: first))
        #expect(!vm.isDriver)
    }

    @Test func resultScreen_doesNotStart() {
        let vm = WorkoutSessionViewModel()
        vm.startSelectedMatch(options: first)
        vm.finishMatch(result: .draw, completedSets: [SetScore(my: 5, your: 5)])
        #expect(!vm.startSelectedMatch(options: second))
        guard case .finished = vm.phase else {
            Issue.record("결과 화면이 남아 있어야 한다")
            return
        }
    }

    @Test func backToModeScreen_startsAgain() {
        let vm = WorkoutSessionViewModel()
        vm.startSelectedMatch(options: first)
        vm.startNewMatch()
        #expect(vm.startSelectedMatch(options: second))
        #expect(vm.currentSession()?.options == second)
    }
}
