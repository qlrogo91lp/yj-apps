import Foundation
@testable import TennisCounter_Watch_App
import Testing

struct SavedMatchEditViewModelTests {
    private let fiveFive = MatchOptions(mode: .oneSet, noAdRule: true, tieBreakAt: 5)
    private let bestOfThree = MatchOptions(mode: .bestOfThree, noAdRule: false, tieBreakAt: 6, matchTieBreak: true)

    @Test func draft_startsWithGivenSettings() {
        for options in [fiveFive, bestOfThree, MatchOptions(mode: .oneSet, noAdRule: true, tieBreakAt: nil, gameThreshold: 4)] {
            #expect(SavedMatchEditViewModel(options: options, editing: nil, savedMatches: []).options == options)
        }
    }

    @Test func selectNext_cyclesSetsGamesAndTie() {
        let vm = SavedMatchEditViewModel(options: fiveFive, editing: nil, savedMatches: [])
        vm.selectNextMode()
        #expect(vm.options.mode == .bestOfThree)
        vm.selectNextMode()
        #expect(vm.options.mode == .oneSet)
        vm.selectNextTieBreak()
        #expect(vm.options.tieBreakAt == 6)
        vm.selectNextGameThreshold()
        #expect(vm.options.gameThreshold == 4)
        #expect(vm.options.tieBreakAt == 4)
    }

    @Test func tieAtFive_returnsWhenGamesGoBackToSix() {
        let vm = SavedMatchEditViewModel(options: fiveFive, editing: nil, savedMatches: [])
        (0 ..< 3).forEach { _ in vm.selectNextGameThreshold() }
        #expect(vm.options == fiveFive)
    }

    @Test func newMatch_isAlreadySavedOnlyWhileSettingsMatch() {
        let vm = SavedMatchEditViewModel(options: fiveFive, editing: nil, savedMatches: [SavedMatch(id: UUID(), options: fiveFive)])
        #expect(vm.isAlreadySaved)
        vm.noAdRule = false
        #expect(!vm.isAlreadySaved)
    }

    @Test func editing_doesNotCountItselfButCountsOthers() {
        let mine = SavedMatch(id: UUID(), options: fiveFive)
        let other = SavedMatch(id: UUID(), options: MatchOptions(mode: .oneSet, noAdRule: false, tieBreakAt: 5))
        let vm = SavedMatchEditViewModel(options: mine.options, editing: mine, savedMatches: [mine, other])
        #expect(!vm.isAlreadySaved)
        vm.noAdRule = false
        #expect(vm.isAlreadySaved)
    }
}
