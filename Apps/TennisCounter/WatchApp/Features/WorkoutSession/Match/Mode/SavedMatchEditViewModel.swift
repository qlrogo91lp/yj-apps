import Foundation

/// 저장할 경기의 초안. 저장을 누르기 전에는 저장한 경기도 마지막 설정도 바꾸지 않는다.
final class SavedMatchEditViewModel: ObservableObject {
    /// 고치는 경기. 새로 저장할 때는 nil 이다.
    let editing: SavedMatch?

    @Published private(set) var mode: MatchFormat
    @Published private(set) var gameThreshold: Int
    @Published var noAdRule: Bool
    @Published var matchTieBreak: Bool
    @Published private var tieBreak: TieBreakPreference

    private let others: [SavedMatch]

    var options: MatchOptions {
        MatchOptions(
            mode: mode, noAdRule: noAdRule, tieBreakAt: tieBreak.tieBreakAt(gameThreshold: gameThreshold),
            gameThreshold: gameThreshold, matchTieBreak: matchTieBreak
        )
    }

    /// 같은 설정을 다른 자리에 이미 저장했다.
    var isAlreadySaved: Bool {
        others.contains { $0.options.isSameMatch(as: options) }
    }

    init(options: MatchOptions, editing: SavedMatch?, savedMatches: [SavedMatch]) {
        self.editing = editing
        others = savedMatches.filter { $0.id != editing?.id }
        mode = options.mode
        gameThreshold = options.gameThreshold
        noAdRule = options.noAdRule
        matchTieBreak = options.matchTieBreak
        tieBreak = TieBreakPreference(tieBreakAt: options.tieBreakAt, gameThreshold: options.gameThreshold)
    }

    func selectNextMode() {
        mode = mode == .oneSet ? .bestOfThree : .oneSet
    }

    func selectNextGameThreshold() {
        gameThreshold = MatchOptions.nextGameThreshold(after: gameThreshold)
    }

    func selectNextTieBreak() {
        tieBreak.selectNext(gameThreshold: gameThreshold)
    }
}
