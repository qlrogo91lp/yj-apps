import Foundation

class ModeViewModel: ObservableObject {
    @Published var selectedMode: MatchFormat {
        didSet { defaults.set(selectedMode.rawValue, forKey: "lastSelectedMode") }
    }

    @Published var noAdRule: Bool {
        didSet { defaults.set(noAdRule, forKey: "lastNoAdRule") }
    }

    @Published private var tieBreak: TieBreakPreference {
        didSet { tieBreak.save(to: defaults) }
    }

    @Published var gameThreshold: Int {
        didSet { defaults.set(gameThreshold, forKey: "lastGameThreshold") }
    }

    @Published var matchTieBreak: Bool {
        didSet { defaults.set(matchTieBreak, forKey: "lastMatchTieBreak") }
    }

    /// 타이를 시작하는 게임 수. nil 은 타이 없음이다.
    var tieBreakAt: Int? {
        get { tieBreak.tieBreakAt(gameThreshold: gameThreshold) }
        set { tieBreak.select(newValue, gameThreshold: gameThreshold) }
    }

    var tieBreakChoices: [Int?] {
        TieBreakPreference.choices(gameThreshold: gameThreshold)
    }

    var tieBreakRuleKey: String {
        TieBreakPreference.ruleKey(tieBreakAt: tieBreakAt, gameThreshold: gameThreshold)
    }

    private let defaults: UserDefaults

    var options: MatchOptions {
        MatchOptions(
            mode: selectedMode, noAdRule: noAdRule, tieBreakAt: tieBreakAt,
            gameThreshold: gameThreshold, matchTieBreak: matchTieBreak
        )
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        selectedMode = MatchFormat(rawValue: defaults.string(forKey: "lastSelectedMode") ?? "") ?? .oneSet
        noAdRule = defaults.object(forKey: "lastNoAdRule") as? Bool ?? true
        tieBreak = TieBreakPreference(defaults: defaults)
        gameThreshold = defaults.object(forKey: "lastGameThreshold") as? Int ?? 6
        matchTieBreak = defaults.object(forKey: "lastMatchTieBreak") as? Bool ?? false
    }

    /// 누를 때마다 다음 값으로 넘어간다 (6게임이면 없음 → 5:5 → 6:6).
    func selectNextTieBreak() {
        let choices = tieBreakChoices
        let next = ((choices.firstIndex(of: tieBreakAt) ?? 0) + 1) % choices.count
        tieBreakAt = choices[next]
    }
}
