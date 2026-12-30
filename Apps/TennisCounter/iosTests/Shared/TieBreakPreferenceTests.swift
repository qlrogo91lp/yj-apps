import Foundation
@testable import TennisCounter
import Testing

struct TieBreakPreferenceTests {
    private func emptyDefaults() -> UserDefaults {
        let name = "TieBreakPreferenceTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test(arguments: [4, 5, 6])
    func storedSwitch_readsAsSameRule(games: Int) {
        let defaults = emptyDefaults()
        defaults.set(false, forKey: "lastNoTieRule")
        #expect(TieBreakPreference(defaults: defaults).tieBreakAt(gameThreshold: games) == games)
        defaults.set(true, forKey: "lastNoTieRule")
        #expect(TieBreakPreference(defaults: defaults).tieBreakAt(gameThreshold: games) == nil)
    }

    /// 새로 설치한 사람과, 쓰면서 스위치를 한 번도 만지지 않은 사람.
    @Test(arguments: [4, 5, 6])
    func untouchedSwitch_meansNoTie(games: Int) {
        #expect(TieBreakPreference(defaults: emptyDefaults()).tieBreakAt(gameThreshold: games) == nil)
    }

    @Test func tieAtFive_survivesRelaunchAndKeepsLegacyKey() {
        let defaults = emptyDefaults()
        var preference = TieBreakPreference(defaults: defaults)
        preference.select(5, gameThreshold: 6)
        preference.save(to: defaults)
        #expect(TieBreakPreference(defaults: defaults).tieBreakAt(gameThreshold: 6) == 5)
        #expect(defaults.object(forKey: "lastNoTieRule") as? Bool == false)
    }

    @Test func tieAtFive_returnsAfterChangingGames() {
        var preference = TieBreakPreference(defaults: emptyDefaults())
        preference.select(5, gameThreshold: 6)
        #expect(preference.tieBreakAt(gameThreshold: 4) == 4)
        #expect(preference.tieBreakAt(gameThreshold: 5) == 5)
        #expect(preference.tieBreakAt(gameThreshold: 6) == 5)
    }

    @Test(arguments: [nil, 6])
    func tieAtFive_doesNotReturnAfterChoosingAnotherRuleAtSixGames(other: Int?) {
        var preference = TieBreakPreference(defaults: emptyDefaults())
        preference.select(5, gameThreshold: 6)
        preference.select(other, gameThreshold: 6)
        preference.select(5, gameThreshold: 5)
        #expect(preference.tieBreakAt(gameThreshold: 6) == 6)
    }

    @Test func choices_startWithNone() {
        #expect(TieBreakPreference.choices(gameThreshold: 6) == [nil, 5, 6])
        #expect(TieBreakPreference.choices(gameThreshold: 5) == [nil, 5])
        #expect(TieBreakPreference.choices(gameThreshold: 4) == [nil, 4])
    }

    /// 규칙 문구가 하나라도 빠지면 화면에 키 이름이 그대로 보인다.
    @Test(arguments: [4, 5, 6])
    func ruleKey_hasTextForEveryChoice(games: Int) {
        for choice in TieBreakPreference.choices(gameThreshold: games) {
            let key = TieBreakPreference.ruleKey(tieBreakAt: choice, gameThreshold: games)
            #expect(Bundle.main.localizedString(forKey: key, value: nil, table: nil) != key)
        }
    }
}
