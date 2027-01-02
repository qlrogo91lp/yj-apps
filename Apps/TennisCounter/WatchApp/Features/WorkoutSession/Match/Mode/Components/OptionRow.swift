import SwiftUI

/// 이름과 지금 값. 값을 누를 때마다 다음 값으로 바뀐다.
struct OptionRow: View {
    let title: String
    let value: String
    let onNext: () -> Void

    var body: some View {
        HStack {
            Text(title)
                .font(.system(size: 14))
            Spacer()
            Button(action: onNext) {
                Text(value)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 60, height: 32)
                    .background(Color.white.opacity(0.2))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityValue(value)
        }
    }
}

#Preview {
    OptionRow(title: "게임 수", value: "6", onNext: {})
}
