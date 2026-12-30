import SwiftUI

/// 권한 창이 뜨기 직전의 안내. 권한 창의 스위치는 처음에 모두 꺼져 있어 그냥 넘기면 거부가 된다.
/// 두 줄을 따로 둔다 — 하나로 묶으면 40mm 에서 세 줄이 되거나 잘린다.
struct PermissionHint: View {
    var body: some View {
        VStack(spacing: 1) {
            line("permission_hint_line1")
            line("permission_hint_line2")
        }
    }

    private func line(_ key: LocalizedStringResource) -> some View {
        Text(key)
            .font(.system(size: 12))
            .foregroundStyle(.white.opacity(0.7))
            .multilineTextAlignment(.center)
            .lineLimit(1)
            .minimumScaleFactor(0.9)
            .fixedSize(horizontal: false, vertical: true)
    }
}

#Preview {
    PermissionHint()
}
