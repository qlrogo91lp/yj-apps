import SwiftUI

struct DrinkButtons: View {
    let canUndo: Bool
    let toastOnly: Bool
    let exceeded: Bool
    let onUndo: () -> Void
    let onDrink: () -> Void
    private let spacing: CGFloat = 12

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: spacing) {
                CapsuleButton(title: "취소", isEnabled: canUndo, height: 56, fontSize: 20, action: onUndo)
                    .frame(width: (geometry.size.width - spacing) / 4, height: 56)
                PrimaryButton(title: toastOnly ? "짠만" : "한 잔", isDanger: exceeded, isToast: toastOnly, height: 56, fontSize: 20, action: onDrink)
            }
        }.frame(height: 56)
    }
}

#Preview { DrinkButtons(canUndo: true, toastOnly: false, exceeded: false, onUndo: {}, onDrink: {}) }
