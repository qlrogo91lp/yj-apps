import SwiftUI

/// 진행 중 화면 위쪽의 술 종류 버튼과 짠 버튼.
///
/// 두 페이지가 같은 위쪽 높이를 쓰도록 페이지 바깥에 한 번만 두고, 둘째 페이지에서는 숨기기만 한다.
/// 빼면 위쪽 자리가 낮아져 페이지를 넘길 때마다 내용이 위아래로 움직인다.
struct CounterToolbar: ToolbarContent {
    let kindName: String
    let every: Int?
    let isHidden: Bool
    let onPickKind: () -> Void
    let onToast: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            if isHidden {
                placeholder(kindName)
            } else {
                Button(action: onPickKind) {
                    // 화살표를 뺀 만큼 여백을 둬 누르는 영역과 캡슐 모양을 유지한다.
                    Text(kindName).padding(.horizontal, 8)
                }
                .accessibilityLabel("술 종류 고르기")
                .accessibilityValue(kindName)
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            if isHidden {
                placeholder(ToastButtonTitle.text(every: 2))
            } else {
                ToastButton(every: every, action: onToast)
            }
        }
    }

    /// 버튼 자리만 차지한다. 버튼을 투명하게 하면 시스템이 그리는 캡슐 배경이 남아서, 버튼이 아닌 보이지 않는 글자를 둔다.
    private func placeholder(_ text: String) -> some View {
        Text(text).hidden().accessibilityHidden(true)
    }
}
