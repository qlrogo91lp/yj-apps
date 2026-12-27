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
            // 가장 긴 글자의 폭을 잡아 둬 `짠` 한 글자여도 옆으로 긴 모양이고, 눌러도 폭이 그대로다.
            ZStack {
                Text(ToastButtonTitle.text(every: 2)).hidden()
                Text(ToastButtonTitle.text(every: every))
            }
            .monospacedDigit()
            .padding(.horizontal, 8)
        }
        .foregroundStyle(every == nil ? Color.white : BrandColor.amber)
        .accessibilityLabel("짠 모드")
        .accessibilityValue(Self.spokenValue(every: every))
    }
}
