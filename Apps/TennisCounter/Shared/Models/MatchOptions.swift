import Foundation

struct MatchOptions: Equatable {
    let mode: MatchFormat
    let noAdRule: Bool
    /// 양쪽이 이 게임 수가 되면 타이브레이크를 시작한다. nil 이면 타이 없이 `gameThreshold` 동점에서 무승부로 끝난다.
    let tieBreakAt: Int?
    let gameThreshold: Int
    let matchTieBreak: Bool

    var noTieRule: Bool {
        tieBreakAt == nil
    }

    init(mode: MatchFormat, noAdRule: Bool, tieBreakAt: Int?, gameThreshold: Int = 6, matchTieBreak: Bool = false) {
        self.mode = mode
        self.noAdRule = noAdRule
        self.tieBreakAt = tieBreakAt
        self.gameThreshold = gameThreshold
        self.matchTieBreak = matchTieBreak
    }

    /// 타이 시작 게임을 따로 고르기 전의 뜻 — 타이는 항상 `gameThreshold` 동점에서 시작한다.
    init(mode: MatchFormat, noAdRule: Bool, noTieRule: Bool, gameThreshold: Int = 6, matchTieBreak: Bool = false) {
        self.init(
            mode: mode, noAdRule: noAdRule, tieBreakAt: noTieRule ? nil : gameThreshold,
            gameThreshold: gameThreshold, matchTieBreak: matchTieBreak
        )
    }

    /// 타이를 시작할 수 있는 게임 수. 6게임 세트만 한 게임 먼저(5:5) 시작할 수 있다.
    static func tieBreakChoices(gameThreshold: Int) -> [Int] {
        gameThreshold == 6 ? [5, 6] : [gameThreshold]
    }

    /// 고를 수 있는 게임 수. 누를 때마다 다음 값으로 넘어간다.
    static let gameThresholds = [4, 5, 6]

    static func nextGameThreshold(after current: Int) -> Int {
        let next = ((gameThresholds.firstIndex(of: current) ?? 0) + 1) % gameThresholds.count
        return gameThresholds[next]
    }

    /// 실제로 같은 규칙의 경기인지. 매치 타이브레이크는 1세트에서 쓰이지 않으므로 보지 않는다.
    func isSameMatch(as other: MatchOptions) -> Bool {
        mode == other.mode && noAdRule == other.noAdRule && tieBreakAt == other.tieBreakAt && gameThreshold == other.gameThreshold
            && (mode == .oneSet || matchTieBreak == other.matchTieBreak)
    }
}
