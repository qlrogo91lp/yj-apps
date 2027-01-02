import Foundation
@testable import TennisCounter_Watch_App
import Testing

struct MatchOptionsNameTests {
    private func bundle(_ language: String) throws -> Bundle {
        let path = try #require(Bundle.main.path(forResource: language, ofType: "lproj"))
        return try #require(Bundle(path: path))
    }

    private func check(_ options: MatchOptions, ko: (String, String), en: (String, String)) throws {
        #expect(try options.name(bundle: bundle("ko")) == ko.0)
        #expect(try options.detail(bundle: bundle("ko")) == ko.1)
        #expect(try options.name(bundle: bundle("en")) == en.0)
        #expect(try options.detail(bundle: bundle("en")) == en.1)
    }

    @Test func oneSetTieAtFive() throws {
        try check(MatchOptions(mode: .oneSet, noAdRule: true, tieBreakAt: 5),
                  ko: ("1세트 · 5:5 타이", "6게임 · No-Ad"), en: ("1 Set · TB 5-5", "6 games · No-AD"))
    }

    @Test func threeSetsWithEverything() throws {
        try check(MatchOptions(mode: .bestOfThree, noAdRule: true, tieBreakAt: 6, matchTieBreak: true),
                  ko: ("3세트 · 6:6 타이", "6게임 · No-Ad · Match TIE"), en: ("3 Sets · TB 6-6", "6 games · No-AD · Match TB"))
    }

    @Test func noTieFourGames() throws {
        try check(MatchOptions(mode: .oneSet, noAdRule: false, tieBreakAt: nil, gameThreshold: 4),
                  ko: ("1세트 · 타이 없음", "4게임"), en: ("1 Set · No TB", "4 games"))
    }

    /// 1세트에서는 매치 타이브레이크를 하지 않는다. 켜져 있어도 이름에 넣지 않는다.
    @Test func oneSetHidesMatchTieBreak() throws {
        try check(MatchOptions(mode: .oneSet, noAdRule: false, tieBreakAt: 5, gameThreshold: 5, matchTieBreak: true),
                  ko: ("1세트 · 5:5 타이", "5게임"), en: ("1 Set · TB 5-5", "5 games"))
    }
}
