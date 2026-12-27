import SwiftUI

struct EndConfirmView: View {
    /// 마신 잔이 0잔이면 기록이 남지 않는다고 알린다.
    let isEmpty: Bool
    let onCancel: () -> Void
    let onEnd: () -> Void
    var body: some View {
        VStack(spacing: 8) {
            Text(EndConfirmCopy.title(isEmpty: isEmpty)).font(.headline)
            if isEmpty {
                Text(EndConfirmCopy.emptyMessage)
                    .font(.caption2).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("종료", action: onEnd).buttonStyle(.plain).frame(maxWidth: .infinity).padding(.vertical, 8)
                .foregroundStyle(BrandColor.danger).background(BrandColor.danger.opacity(0.2), in: Capsule())
            Button(isEmpty ? "취소" : "계속 기록", action: onCancel).buttonStyle(.plain).font(.caption)
        }
        .multilineTextAlignment(.center)
    }
}

#Preview("마신 잔 있음") { EndConfirmView(isEmpty: false, onCancel: {}, onEnd: {}) }

#Preview("0잔") { EndConfirmView(isEmpty: true, onCancel: {}, onEnd: {}) }
