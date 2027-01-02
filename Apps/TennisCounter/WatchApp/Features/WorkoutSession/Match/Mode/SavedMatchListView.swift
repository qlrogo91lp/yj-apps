import SwiftUI

/// 고칠 경기를 고르는 목록. 여기서는 눌러도 경기가 시작되지 않는다.
struct SavedMatchListView: View {
    let savedMatches: [SavedMatch]
    /// 하나 더 저장할 때 채워 둘 값.
    let newMatchOptions: MatchOptions
    let onSave: (MatchOptions, UUID?) -> Void
    let onDelete: (UUID) -> Void

    private struct Draft: Identifiable {
        let id = UUID()
        let match: SavedMatch?
    }

    @State private var draft: Draft?

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                ForEach(savedMatches) { match in
                    row(match)
                }
                if savedMatches.count < SavedMatchStore.limit {
                    QuietButton(icon: "plus", title: String(localized: "saved_match_add_another")) { draft = Draft(match: nil) }
                }
            }
            .padding(.horizontal, 8)
        }
        .sheet(item: $draft) { draft in
            SavedMatchEditView(
                options: draft.match?.options ?? newMatchOptions,
                editing: draft.match,
                savedMatches: savedMatches,
                onSave: { options in
                    onSave(options, draft.match?.id)
                    self.draft = nil
                },
                onDelete: {
                    self.draft = nil
                    if let id = draft.match?.id { onDelete(id) }
                }
            )
        }
    }

    private func row(_ match: SavedMatch) -> some View {
        Button { draft = Draft(match: match) } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(match.options.name())
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(match.options.detail())
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.6))
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(9)
            .background(Color.white.opacity(0.15))
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    SavedMatchListView(
        savedMatches: [SavedMatch(id: UUID(), options: MatchOptions(mode: .oneSet, noAdRule: true, tieBreakAt: 5))],
        newMatchOptions: MatchOptions(mode: .oneSet, noAdRule: true, tieBreakAt: nil),
        onSave: { _, _ in }, onDelete: { _ in }
    )
}
