import SwiftUI

/// 입력 화면 오른쪽 위의 `짠 1` · `짠 2` · `짠 3`. 누르면 끔 → 2번 중 1번 → 3번 중 1번으로 돈다.
struct ToastButton: View {
    let every: Int?
    let action: () -> Void

    nonisolated static func title(every: Int?) -> String {
        "짠 \(every ?? 1)"
    }

    nonisolated static func spokenValue(every: Int?) -> String {
        every.map { "켜짐, \($0)번 중 1번" } ?? "꺼짐"
    }

    var body: some View {
        Button(action: action) {
            // 숫자 폭을 고정해 글자가 바뀌어도 버튼 폭이 흔들리지 않는다.
            Text(Self.title(every: every))
                .monospacedDigit()
                .padding(.horizontal, 8)
        }
        .foregroundStyle(every == nil ? Color.white : BrandColor.amber)
        .accessibilityLabel("짠 모드")
        .accessibilityValue(Self.spokenValue(every: every))
    }
}
