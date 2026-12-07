#if os(iOS)
    import AppIntents
    import SwiftUI

    struct StickerShortcutHintSheet: View {
        @Environment(\.dismiss) private var dismiss
        /// 내용 높이에 맞춰 시트 높이를 정한다. 글자 크기 설정을 키워도 잘리지 않게.
        @State private var contentHeight: CGFloat = 360

        var body: some View {
            ScrollView {
                content
                    .padding(.horizontal, 24)
                    .padding(.top, 28)
                    .padding(.bottom, 24)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            // 홈 인디케이터 여백이 아래 패딩에 더해져 확인 버튼 밑이 비어 보인다 — 아래 여백은 패딩 하나로만 둔다.
            .ignoresSafeArea(.container, edges: .bottom)
            .presentationDetents([.height(contentHeight)])
            .presentationDragIndicator(.visible)
        }

        private var content: some View {
            VStack(spacing: 16) {
                VStack(spacing: 8) {
                    Text("share_copied_title", bundle: .module)
                        .font(.title3.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text("share_copied_message", bundle: .module)
                        .font(.body)
                        .foregroundStyle(.primary.opacity(0.7))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Divider()
                VStack(spacing: 6) {
                    // 새로 알리는 내용은 여기뿐이라 강조색은 이 라벨 하나에만 쓴다. 색은 앱 tint 를 따른다.
                    Label {
                        Text("share_sticker_shortcut_new", bundle: .module)
                    } icon: {
                        Image(systemName: "sparkles")
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tint)
                    Text("share_sticker_shortcut_hint", bundle: .module)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary.opacity(0.7))
                        .fixedSize(horizontal: false, vertical: true)
                }
                ShortcutsLink {
                    StickerShortcutHint().finish()
                }
                Button {
                    dismiss()
                } label: {
                    // 회색 배경에 흰 글씨 — 강조색은 "새 기능" 라벨에만 둔다.
                    Text("share_copied_ok", bundle: .module)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(.gray)
                .controlSize(.large)
            }
            .multilineTextAlignment(.center)
        }
    }
#endif
