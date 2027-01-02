import SwiftUI

/// 타이 규칙을 고르는 줄. 누를 때마다 다음 값으로 바뀌고, 아래 작은 글씨가 고른 규칙을 말해 준다.
struct TieBreakRow: View {
    let tieBreakAt: Int?
    let ruleKey: String
    let onNext: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(String(localized: "mode_tie"))
                    .font(.system(size: 14))
                Spacer()
                Button(action: onNext) {
                    Text(title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 60, height: 32)
                        .background(Color.white.opacity(0.2))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "mode_tie"))
                .accessibilityValue(title)
            }

            Text(LocalizedStringKey(ruleKey))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var title: String {
        guard let tieBreakAt else { return String(localized: "mode_tie_none") }
        return String(format: String(localized: "mode_tie_value_format"), tieBreakAt)
    }
}

#Preview {
    TieBreakRow(tieBreakAt: 5, ruleKey: "mode_tie_rule_6_5", onNext: {})
}
