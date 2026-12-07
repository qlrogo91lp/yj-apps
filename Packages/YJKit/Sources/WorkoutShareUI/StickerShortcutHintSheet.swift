#if os(iOS)
    import AppIntents
    import SwiftUI

    struct StickerShortcutHintSheet: View {
        @Environment(\.dismiss) private var dismiss

        var body: some View {
            ViewThatFits(in: .vertical) {
                content
                ScrollView { content }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 10)
            .presentationDetents([.height(296)])
            .presentationDragIndicator(.visible)
            .presentationCompactAdaptation(.none)
        }

        private var content: some View {
            VStack(spacing: 12) {
                VStack(spacing: 6) {
                    Text("share_copied_title", bundle: .module)
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Text("share_copied_message", bundle: .module)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Divider()
                Text("share_sticker_shortcut_hint", bundle: .module)
                    .fixedSize(horizontal: false, vertical: true)
                ShortcutsLink {
                    StickerShortcutHint().finish()
                }
                Button {
                    dismiss()
                } label: {
                    Text("share_copied_ok", bundle: .module)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            .font(.subheadline)
            .multilineTextAlignment(.center)
        }
    }
#endif
