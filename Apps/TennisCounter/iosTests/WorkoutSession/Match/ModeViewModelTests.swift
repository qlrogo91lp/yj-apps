import Foundation
@testable import TennisCounter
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
}
