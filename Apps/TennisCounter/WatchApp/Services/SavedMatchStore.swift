import Foundation

/// 자주 하는 경기를 워치 안에만 저장한다. 값을 들고 있지 않고 부를 때마다 읽어, 화면 밖에서 읽어도 어긋나지 않는다.
///
/// 저장 형식: `defaults` 의 `"savedMatches"` 에 먼저 저장한 순서로 `[[String: Any]]`.
/// 다른 버전이 적은 것은 몰라도 저장소에서 지우지 않는다.
/// - 아는 항목에 모르는 값이 든 경기(모르는 모드·게임 수·타이)와 읽을 수 없는 원소는 목록에서 뺀다. 비슷한 규칙으로 바꿔 시작하지 않는다.
/// - 모르는 항목이 더해진 경기는 목록에 보이고, 그 항목만 빠진 채 시작한다. 고쳐도 그 항목은 저장소에 남는다.
struct SavedMatchStore {
    static let limit = 5
    static let storageKey = "savedMatches"

    private enum Key {
        static let id = "id"
        static let mode = "mode"
        static let noAdRule = "noAdRule"
        /// 0 이면 타이 없음.
        static let tieBreakAt = "tieBreakAt"
        static let gameThreshold = "gameThreshold"
        static let matchTieBreak = "matchTieBreak"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// 먼저 저장한 것이 앞이다.
    var matches: [SavedMatch] {
        entries.compactMap(Self.match(from:))
    }

    func match(id: UUID) -> SavedMatch? {
        matches.first { $0.id == id }
    }

    /// - Returns: 저장한 경기. 같은 설정이 이미 있거나 자리가 없으면 nil.
    @discardableResult
    func add(_ options: MatchOptions) -> SavedMatch? {
        let matches = matches
        guard matches.count < Self.limit, !matches.contains(where: { $0.options.isSameMatch(as: options) }) else { return nil }
        let match = SavedMatch(id: UUID(), options: options)
        write(entries + [Self.entry(match)])
        return match
    }

    /// 설정만 바꾼다. id 와 자리는 그대로다.
    /// - Returns: 지운 경기이거나 다른 저장 경기와 같은 설정이면 false.
    @discardableResult
    func update(id: UUID, options: MatchOptions) -> Bool {
        var entries = entries
        guard let index = entries.firstIndex(where: { Self.match(from: $0)?.id == id }),
              !matches.contains(where: { $0.id != id && $0.options.isSameMatch(as: options) }) else { return false }
        let old = entries[index] as? [String: Any] ?? [:]
        entries[index] = old.merging(Self.entry(SavedMatch(id: id, options: options))) { $1 }
        write(entries)
        return true
    }

    func remove(id: UUID) {
        write(entries.filter { Self.match(from: $0)?.id != id })
    }

    private var entries: [Any] {
        defaults.array(forKey: Self.storageKey) ?? []
    }

    private func write(_ entries: [Any]) {
        defaults.set(entries, forKey: Self.storageKey)
    }

    private static func entry(_ match: SavedMatch) -> [String: Any] {
        [
            Key.id: match.id.uuidString,
            Key.mode: match.options.mode.rawValue,
            Key.noAdRule: match.options.noAdRule,
            Key.tieBreakAt: match.options.tieBreakAt ?? 0,
            Key.gameThreshold: match.options.gameThreshold,
            Key.matchTieBreak: match.options.matchTieBreak,
        ]
    }

    /// 빠진 항목은 앱의 처음 값으로 읽는다. 값이 있는데 모르는 것이면 nil 이다.
    private static func match(from element: Any) -> SavedMatch? {
        guard let entry = element as? [String: Any],
              let id = (entry[Key.id] as? String).flatMap(UUID.init(uuidString:)),
              let mode = (entry[Key.mode] as? String).flatMap(MatchFormat.init(rawValue:)),
              let gameThreshold = (entry[Key.gameThreshold] ?? 6) as? Int, MatchOptions.gameThresholds.contains(gameThreshold),
              let tieBreakAt = (entry[Key.tieBreakAt] ?? 0) as? Int,
              tieBreakAt == 0 || MatchOptions.tieBreakChoices(gameThreshold: gameThreshold).contains(tieBreakAt),
              let noAdRule = (entry[Key.noAdRule] ?? true) as? Bool,
              let matchTieBreak = (entry[Key.matchTieBreak] ?? false) as? Bool else { return nil }
        return SavedMatch(id: id, options: MatchOptions(
            mode: mode, noAdRule: noAdRule, tieBreakAt: tieBreakAt == 0 ? nil : tieBreakAt,
            gameThreshold: gameThreshold, matchTieBreak: matchTieBreak
        ))
    }
}
