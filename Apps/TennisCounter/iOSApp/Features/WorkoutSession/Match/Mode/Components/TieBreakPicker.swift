import SwiftUI

/// 타이 규칙을 고르는 줄. 아래 작은 글씨가 고른 규칙을 말해 준다.
struct TieBreakPicker: View {
    @Binding var selection: Int?
    let choices: [Int?]
    let ruleKey: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(String(localized: "mode_tie"))
                    .font(.system(size: 15))
                    .foregroundColor(.white)
                Spacer()
                Picker(String(localized: "mode_tie"), selection: $selection) {
                    ForEach(choices, id: \.self) { choice in
                        Text(title(for: choice)).tag(choice)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 160)
            }

            Text(LocalizedStringKey(ruleKey))
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
        }
    }

    private func title(for choice: Int?) -> String {
        guard let choice else { return String(localized: "mode_tie_none") }
        return String(format: String(localized: "mode_tie_value_format"), choice)
    }
}

#Preview {
    @Previewable @State var selection: Int? = 5
    TieBreakPicker(selection: $selection, choices: [nil, 5, 6], ruleKey: "mode_tie_rule_6_5")
        .padding()
        .background(Color.black)
}
