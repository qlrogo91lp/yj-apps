import Foundation
@testable import TennisCounter_Watch_App
import Testing

struct ModeViewModelTests {
    private func emptyDefaults() -> UserDefaults {
        let name = "ModeViewModelTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func newInstall_startsWithNoTieSixGames() {
        let options = ModeViewModel(defaults: emptyDefaults()).options
        #expect(options.noTieRule)
        #expect(options.gameThreshold == 6)
    }

    @Test func legacySettings_readAsSameRule() {
        let defaults = emptyDefaults()
        defaults.set(false, forKey: "lastNoTieRule")
        defaults.set(5, forKey: "lastGameThreshold")
        let options = ModeViewModel(defaults: defaults).options
        #expect(options.tieBreakAt == 5)
        #expect(options.gameThreshold == 5)
    }

    @Test func tieAtFive_reachesOptionsAndSurvivesRelaunch() {
        let defaults = emptyDefaults()
        ModeViewModel(defaults: defaults).tieBreakAt = 5
        let options = ModeViewModel(defaults: defaults).options
        #expect(options.tieBreakAt == 5)
        #expect(options.gameThreshold == 6)
    }

    @Test func tieAtFive_returnsWhenGamesGoBackToSix() {
        let vm = ModeViewModel(defaults: emptyDefaults())
        vm.tieBreakAt = 5
        vm.gameThreshold = 4
        #expect(vm.options.tieBreakAt == 4)
        vm.gameThreshold = 6
        #expect(vm.options.tieBreakAt == 5)
    }

    @Test func selectNextTieBreak_cyclesSixNoneFive() {
        let vm = ModeViewModel(defaults: emptyDefaults())
        vm.tieBreakAt = 6
        vm.selectNextTieBreak()
        #expect(vm.tieBreakAt == nil)
        vm.selectNextTieBreak()
        #expect(vm.tieBreakAt == 5)
        vm.selectNextTieBreak()
        #expect(vm.tieBreakAt == 6)
    }

    @Test func selectNextTieBreak_togglesAtFourGames() {
        let vm = ModeViewModel(defaults: emptyDefaults())
        vm.gameThreshold = 4
        vm.selectNextTieBreak()
        #expect(vm.tieBreakAt == 4)
        vm.selectNextTieBreak()
        #expect(vm.tieBreakAt == nil)
    }

    @Test(arguments: [4, 5])
    func tieAtFive_staysAfterChoosingTieAtOtherGames(games: Int) {
        let vm = ModeViewModel(defaults: emptyDefaults())
        vm.tieBreakAt = 5
        vm.gameThreshold = games
        vm.tieBreakAt = nil
        vm.tieBreakAt = games
        vm.gameThreshold = 6
        #expect(vm.options.tieBreakAt == 5)
    }

    /// 고른 규칙과 화면의 설명이 어긋나지 않는지, 앱에 들어간 두 언어의 문구를 그대로 비교한다.
    @Test(arguments: [
        (6, 5, "6:4면 끝 · 5:5면 타이", "6-4 wins · tiebreak at 5-5"),
        (6, 6, "6:4면 끝 · 6:6이면 타이", "6-4 wins · tiebreak at 6-6"),
        (6, nil, "6:4면 끝 · 6:6이면 무승부", "6-4 wins · draw at 6-6"),
        (5, 5, "5:3이면 끝 · 5:5면 타이", "5-3 wins · tiebreak at 5-5"),
        (5, nil, "5:3이면 끝 · 5:5면 무승부", "5-3 wins · draw at 5-5"),
        (4, 4, "4:2면 끝 · 4:4면 타이", "4-2 wins · tiebreak at 4-4"),
        (4, nil, "4:2면 끝 · 4:4면 무승부", "4-2 wins · draw at 4-4"),
    ] as [(Int, Int?, String, String)])
    func ruleText_matchesChosenRule(games: Int, tie: Int?, korean: String, english: String) throws {
        let vm = ModeViewModel(defaults: emptyDefaults())
        vm.gameThreshold = games
        vm.tieBreakAt = tie
        for (language, expected) in [("ko", korean), ("en", english)] {
            let path = try #require(Bundle.main.path(forResource: language, ofType: "lproj"))
            let bundle = try #require(Bundle(path: path))
            #expect(bundle.localizedString(forKey: vm.tieBreakRuleKey, value: nil, table: nil) == expected)
        }
    }
}
