import SwiftUI

/// 입력 화면 오른쪽 위의 `짠` · `짠 2`. 누르면 끔 ↔ 2번 중 1번.
struct ToastButton: View {
    let every: Int?
    let action: () -> Void

    nonisolated static func spokenValue(every: Int?) -> String {
        every.map { "켜짐, \($0)번 중 1번" } ?? "꺼짐"
    }

    var body: some View {
        Button(action: action) {
            ToastButtonLabel(every: every)
        }
        .foregroundStyle(every == nil ? Color.white : BrandColor.amber)
        .accessibilityLabel("짠 모드")
        .accessibilityValue(Self.spokenValue(every: every))
    }
}
