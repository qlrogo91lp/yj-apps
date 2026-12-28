import SwiftUI

/// 보조 버튼. Ralli `UndoButton` 과 같은 얇은 캡슐.
/// `.neutral` 은 흰색 10% 채움 + 20% 테두리, `.danger`(삭제)는 테두리 없이 빨강 20% 채움 + 빨강 글자 (`짠만` 과 같은 방식).
struct CapsuleButton: View {
    enum Style { case neutral, danger }

    let title: String
    var style: Style = .neutral
    var isEnabled = true
    var height: CGFloat?
    var fontSize: CGFloat = 16
    let action: () -> Void

    private var background: Color {
        style == .danger ? BrandColor.danger.opacity(0.2) : .white.opacity(0.1)
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: fontSize, weight: .semibold))
                .foregroundStyle(style == .danger ? BrandColor.danger : .white.opacity(0.85))
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .padding(.vertical, height == nil ? 12 : 0)
                .background(background, in: Capsule())
                .overlay {
                    if style == .neutral {
                        Capsule().strokeBorder(.white.opacity(0.2), lineWidth: 1)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
    }
}

#Preview {
    VStack(spacing: 16) {
        CapsuleButton(title: "나중에 하기") {}
        CapsuleButton(title: "기록 삭제", style: .danger) {}
    }
    .padding()
    .background(BrandColor.background)
    .preferredColorScheme(.dark)
}
