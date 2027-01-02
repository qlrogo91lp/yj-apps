import Foundation

/// 모드 화면에서 고른 타이 규칙. 저장된 설정을 읽고, 게임 수를 바꿔도 6게임에서 고른 5:5 를 기억한다.
struct TieBreakPreference: Equatable {
    private static let noTieKey = "lastNoTieRule"
    private static let atFiveKey = "lastTieBreakAtFive"

    private var noTie: Bool
    /// 6게임 세트에서 5:5 를 골랐는지. 4·5게임에서는 쓰지 않지만 6게임으로 돌아올 때를 위해 남겨 둔다.
    private var atFive: Bool

    init(defaults: UserDefaults) {
        noTie = defaults.object(forKey: Self.noTieKey) as? Bool ?? true
        atFive = defaults.bool(forKey: Self.atFiveKey)
    }

    /// 이미 정해진 규칙에서 시작한다 (저장한 경기를 고칠 때).
    init(tieBreakAt: Int?, gameThreshold: Int) {
        noTie = tieBreakAt == nil
        atFive = gameThreshold == 6 && tieBreakAt == 5
    }

    func save(to defaults: UserDefaults) {
        defaults.set(noTie, forKey: Self.noTieKey)
        defaults.set(atFive, forKey: Self.atFiveKey)
    }

    func tieBreakAt(gameThreshold: Int) -> Int? {
        guard !noTie else { return nil }
        return gameThreshold == 6 && atFive ? 5 : gameThreshold
    }

    mutating func select(_ tieBreakAt: Int?, gameThreshold: Int) {
        noTie = tieBreakAt == nil
        if gameThreshold == 6 { atFive = tieBreakAt == 5 }
    }

    /// 누를 때마다 다음 값으로 넘어간다 (6게임이면 없음 → 5:5 → 6:6).
    mutating func selectNext(gameThreshold: Int) {
        let choices = Self.choices(gameThreshold: gameThreshold)
        let next = ((choices.firstIndex(of: tieBreakAt(gameThreshold: gameThreshold)) ?? 0) + 1) % choices.count
        select(choices[next], gameThreshold: gameThreshold)
    }

    /// 고를 수 있는 값. nil 은 타이 없음이다.
    static func choices(gameThreshold: Int) -> [Int?] {
        [nil] + MatchOptions.tieBreakChoices(gameThreshold: gameThreshold)
    }

    /// 규칙 한 줄의 문구 키. 숫자마다 조사가 달라(6이면 / 5면) 조합마다 문구를 따로 둔다.
    static func ruleKey(tieBreakAt: Int?, gameThreshold: Int) -> String {
        "mode_tie_rule_\(gameThreshold)_" + (tieBreakAt.map(String.init) ?? "none")
    }
}
