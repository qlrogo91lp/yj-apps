import SwiftUI

/// 입력 화면 오른쪽 위의 `짠` · `짠 2`. 누르면 끔 ↔ 2번 중 1번.
struct ToastButton: View {
    let every: Int?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ToastButtonLabel(every: every)
        }
        .foregroundStyle(every == nil ? Color.white : BrandColor.amber)
        .accessibilityLabel("짠 모드")
        .accessibilityValue(ToastButtonTitle.spokenValue(every: every))
    }
}
