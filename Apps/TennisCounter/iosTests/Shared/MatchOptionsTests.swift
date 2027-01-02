@testable import TennisCounter
import Testing

struct MatchOptionsTests {
    @Test(arguments: [4, 5, 6])
    func legacyInit_tieStartsAtGameThreshold(games: Int) {
        let options = MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false, gameThreshold: games)
        #expect(options.tieBreakAt == games)
        #expect(!options.noTieRule)
    }

    @Test func legacyInit_noTieRuleMeansNoTieBreak() {
        let options = MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: true)
        #expect(options.tieBreakAt == nil)
        #expect(options.noTieRule)
    }

    @Test func tieBreakChoices_onlySixGamesHasEarlyTie() {
        #expect(MatchOptions.tieBreakChoices(gameThreshold: 6) == [5, 6])
        #expect(MatchOptions.tieBreakChoices(gameThreshold: 5) == [5])
        #expect(MatchOptions.tieBreakChoices(gameThreshold: 4) == [4])
    }
}
