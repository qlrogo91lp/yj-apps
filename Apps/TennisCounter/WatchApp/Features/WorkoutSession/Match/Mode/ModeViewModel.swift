import Foundation

/// 경기 고르는 화면의 값. 마지막 설정과 저장한 경기를 화면 없이도 읽을 수 있다.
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

    /// 저장한 경기. 먼저 저장한 것이 앞이다.
    @Published private(set) var savedMatches: [SavedMatch]

    private let defaults: UserDefaults
    private let store: SavedMatchStore

    var options: MatchOptions {
        options(for: selectedMode)
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        store = SavedMatchStore(defaults: defaults)
        savedMatches = store.matches
        selectedMode = MatchFormat(rawValue: defaults.string(forKey: "lastSelectedMode") ?? "") ?? .oneSet
        noAdRule = defaults.object(forKey: "lastNoAdRule") as? Bool ?? true
        tieBreak = TieBreakPreference(defaults: defaults)
        gameThreshold = defaults.object(forKey: "lastGameThreshold") as? Int ?? 6
        matchTieBreak = defaults.object(forKey: "lastMatchTieBreak") as? Bool ?? false
    }

    func selectNextTieBreak() {
        tieBreak.selectNext(gameThreshold: gameThreshold)
    }

    /// "1 세트 경기"·"3세트 경기"를 눌렀을 때의 설정. 나머지는 지금 골라 둔 값이다.
    func options(for mode: MatchFormat) -> MatchOptions {
        MatchOptions(
            mode: mode, noAdRule: noAdRule, tieBreakAt: tieBreakAt,
            gameThreshold: gameThreshold, matchTieBreak: matchTieBreak
        )
    }

    /// 저장한 경기를 시작할 설정. nil 이거나 이미 지운 경기면 마지막 설정이다.
    /// 읽기만 한다 — 시작한 뒤 `remember(_:)` 를 불러야 마지막 설정이 된다.
    func options(savedMatchId id: UUID?) -> MatchOptions {
        guard let id, let saved = store.match(id: id)?.options else { return options }
        // 1세트에서는 매치 타이브레이크를 쓰지 않는다. 손으로 "1 세트 경기"를 누를 때처럼 지금 값을 둔다.
        guard saved.mode == .oneSet else { return saved }
        return MatchOptions(
            mode: saved.mode, noAdRule: saved.noAdRule, tieBreakAt: saved.tieBreakAt,
            gameThreshold: saved.gameThreshold, matchTieBreak: matchTieBreak
        )
    }

    /// 시작한 경기를 마지막 설정으로 기억한다. 달라진 값만 적는다.
    func remember(_ started: MatchOptions) {
        selectedMode = started.mode
        if noAdRule != started.noAdRule { noAdRule = started.noAdRule }
        if gameThreshold != started.gameThreshold { gameThreshold = started.gameThreshold }
        if tieBreakAt != started.tieBreakAt { tieBreakAt = started.tieBreakAt }
        if matchTieBreak != started.matchTieBreak { matchTieBreak = started.matchTieBreak }
    }

    /// 새로 저장하거나(`editing` 이 nil) 저장한 경기를 고친다.
    /// - Returns: 저장했으면 true. 이미 있는 설정이거나 자리가 없으면 false.
    @discardableResult
    func save(_ options: MatchOptions, editing id: UUID?) -> Bool {
        defer { savedMatches = store.matches }
        if let id { return store.update(id: id, options: options) }
        return store.add(options) != nil
    }

    func deleteMatch(id: UUID) {
        store.remove(id: id)
        savedMatches = store.matches
    }
}
