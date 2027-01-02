import SwiftUI

/// 경기를 시작하지 않는 보조 버튼. 시작 버튼보다 눈에 덜 띈다.
struct QuietButton: View {
    var icon: String?
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .semibold))
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
            }
            .lineLimit(1)
            .foregroundColor(.green)
            .frame(maxWidth: .infinity, minHeight: 36)
            .background(Color.white.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    QuietButton(icon: "plus", title: "자주 하는 경기", action: {})
}
