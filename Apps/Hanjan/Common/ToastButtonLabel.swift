import SwiftUI

/// 짠 모드 버튼의 글자. 가장 긴 글자의 폭을 잡아 둬 `짠` 한 글자여도 옆으로 긴 모양이고, 눌러도 폭이 그대로다.
struct ToastButtonLabel: View {
    let every: Int?

    var body: some View {
        ZStack {
            Text(ToastButtonTitle.text(every: 2)).hidden()
            Text(ToastButtonTitle.text(every: every))
        }
        .monospacedDigit()
        .padding(.horizontal, 8)
    }
}
