import Foundation

/// 설정으로 저절로 짓는 경기 이름. 두 줄을 합치면 규칙이 다른 경기끼리 겹치지 않는다.
extension MatchOptions {
    /// 큰 글씨 (예: `1세트 · 5:5 타이`).
    func name(bundle: Bundle = .main) -> String {
        let sets = switch mode {
        case .oneSet: String(localized: "saved_match_one_set", bundle: bundle)
        case .bestOfThree: String(localized: "saved_match_three_sets", bundle: bundle)
        }
        let tie = tieBreakAt.map { String(format: String(localized: "saved_match_tie_format", bundle: bundle), $0) }
            ?? String(localized: "saved_match_no_tie", bundle: bundle)
        return "\(sets) · \(tie)"
    }

    /// 작은 글씨 (예: `6게임 · No-Ad · Match TIE`).
    func detail(bundle: Bundle = .main) -> String {
        var parts = [String(format: String(localized: "saved_match_games_format", bundle: bundle), gameThreshold)]
        if noAdRule { parts.append(String(localized: "mode_no_ad", bundle: bundle)) }
        if mode == .bestOfThree, matchTieBreak { parts.append(String(localized: "saved_match_match_tiebreak", bundle: bundle)) }
        return parts.joined(separator: " · ")
    }
}
