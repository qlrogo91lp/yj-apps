import Foundation
@testable import TennisCounter_Watch_App
import Testing

struct ModeViewModelSavedMatchTests {
    private let defaults = makeEmptyDefaults()
    private let fiveFive = MatchOptions(mode: .oneSet, noAdRule: false, tieBreakAt: 5)
    private let bestOfThree = MatchOptions(mode: .bestOfThree, noAdRule: false, tieBreakAt: 4, gameThreshold: 4, matchTieBreak: true)

    private func id(_ options: MatchOptions) throws -> UUID {
        try #require(SavedMatchStore(defaults: defaults).add(options)?.id)
    }

    /// 폰에 보내는 시작 메시지의 경기 설정 부분.
    private func startMessage(_ options: MatchOptions) -> NSDictionary {
        let message = SessionStartMessage(sessionId: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
                                          options: options, workoutStartDate: Date(timeIntervalSince1970: 0))
        return NSDictionary(dictionary: message.toDictionary())
    }

    @Test func savedMatch_givesSameStartAndLastSettingsAsPickingByHand() throws {
        for options in [fiveFive, bestOfThree] {
            let byHandDefaults = makeEmptyDefaults()
            let byHand = ModeViewModel(defaults: byHandDefaults)
            byHand.gameThreshold = options.gameThreshold
            byHand.tieBreakAt = options.tieBreakAt
            byHand.noAdRule = options.noAdRule
            byHand.matchTieBreak = options.matchTieBreak
            byHand.remember(byHand.options(for: options.mode))

            let vm = ModeViewModel(defaults: defaults)
            let started = try vm.options(savedMatchId: id(options))
            vm.remember(started)

            #expect(startMessage(started) == startMessage(byHand.options))
            #expect(ModeViewModel(defaults: defaults).options == ModeViewModel(defaults: byHandDefaults).options)
            #expect(ModeViewModel(defaults: defaults).options == started)
        }
    }

    /// 6게임에서 고른 5:5 는 4게임 경기를 해도 남는다. 타이를 게임 수보다 먼저 적으면 6게임의 타이로 적혀 지워진다.
    @Test func startingSavedFourGamesNoTie_keepsFiveFiveForSixGamesLikeByHand() throws {
        let id = try id(MatchOptions(mode: .oneSet, noAdRule: true, tieBreakAt: nil, gameThreshold: 4))
        let byHandDefaults = makeEmptyDefaults()
        for defaults in [defaults, byHandDefaults] {
            ModeViewModel(defaults: defaults).tieBreakAt = 5
        }

        let vm = ModeViewModel(defaults: defaults)
        vm.remember(vm.options(savedMatchId: id))
        let byHand = ModeViewModel(defaults: byHandDefaults)
        byHand.gameThreshold = 4
        byHand.tieBreakAt = nil

        for defaults in [defaults, byHandDefaults] {
            let next = ModeViewModel(defaults: defaults)
            #expect(next.gameThreshold == 4)
            #expect(next.tieBreakAt == nil)
            next.selectNextTieBreak()
            next.gameThreshold = 6
            #expect(next.tieBreakAt == 5)
        }
    }

    /// 1세트에서는 쓰지 않는 값이다. 저장할 때의 값으로 되돌리면 다음 3세트 경기의 규칙이 몰래 바뀐다.
    @Test func startingSavedOneSet_keepsCurrentMatchTieBreak() throws {
        let id = try id(fiveFive)
        let vm = ModeViewModel(defaults: defaults)
        vm.matchTieBreak = true
        let started = vm.options(savedMatchId: id)
        vm.remember(started)
        #expect(started.matchTieBreak)
        #expect(ModeViewModel(defaults: defaults).matchTieBreak)
    }

    /// 읽기만 해서는 마지막 설정이 바뀌지 않는다. 시작하지 못한 누름이 설정을 바꾸면 안 된다.
    @Test func readingOptions_doesNotChangeLastSettings() throws {
        let vm = ModeViewModel(defaults: defaults)
        let before = vm.options
        _ = try vm.options(savedMatchId: id(bestOfThree))
        _ = vm.options(for: .bestOfThree)
        #expect(vm.options == before)
        #expect(ModeViewModel(defaults: defaults).options == before)
    }

    @Test func removedMatch_fallsBackToLastSettings() throws {
        let id = try id(fiveFive)
        let vm = ModeViewModel(defaults: defaults)
        vm.remember(bestOfThree)
        vm.deleteMatch(id: id)
        #expect(vm.options(savedMatchId: id) == bestOfThree)
        #expect(vm.options(savedMatchId: nil) == bestOfThree)
    }

    @Test func modeButton_changesOnlyTheFormat() {
        let vm = ModeViewModel(defaults: defaults)
        vm.remember(fiveFive)
        #expect(vm.options(for: .bestOfThree) == MatchOptions(mode: .bestOfThree, noAdRule: false, tieBreakAt: 5))
    }

    @Test func list_followsSaveEditAndDelete() throws {
        let vm = ModeViewModel(defaults: defaults)
        #expect(vm.savedMatches.isEmpty)
        #expect(vm.save(fiveFive, editing: nil))
        let id = try #require(vm.savedMatches.first?.id)
        #expect(!vm.save(fiveFive, editing: nil))
        #expect(vm.save(bestOfThree, editing: id))
        #expect(vm.savedMatches == [SavedMatch(id: id, options: bestOfThree)])
        #expect(ModeViewModel(defaults: defaults).savedMatches == vm.savedMatches)
        vm.deleteMatch(id: id)
        #expect(vm.savedMatches.isEmpty)
    }

    @Test func saving_doesNotChangeLastSettings() {
        let vm = ModeViewModel(defaults: defaults)
        let before = vm.options
        vm.save(bestOfThree, editing: nil)
        #expect(ModeViewModel(defaults: defaults).options == before)
    }
}
