import SwiftUI

/// 저장할 경기의 값을 확인하고 바꾼다. 맨 위 초록 글자가 저절로 지은 이름이다.
struct SavedMatchEditView: View {
    let onSave: (MatchOptions) -> Void
    let onDelete: () -> Void

    @StateObject private var viewModel: SavedMatchEditViewModel
    @State private var asksDelete = false

    init(options: MatchOptions, editing: SavedMatch?, savedMatches: [SavedMatch],
         onSave: @escaping (MatchOptions) -> Void, onDelete: @escaping () -> Void)
    {
        self.onSave = onSave
        self.onDelete = onDelete
        _viewModel = StateObject(wrappedValue: SavedMatchEditViewModel(options: options, editing: editing, savedMatches: savedMatches))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                name
                settings
                buttons
            }
            .padding(.horizontal, 8)
        }
        .confirmationDialog(
            String(localized: "saved_match_delete_confirm"), isPresented: $asksDelete, titleVisibility: .visible,
            presenting: viewModel.editing
        ) { _ in
            Button(String(localized: "saved_match_delete"), role: .destructive, action: onDelete)
        } message: { match in
            Text(match.options.name())
        }
    }

    private var name: some View {
        VStack(spacing: 3) {
            Text(viewModel.options.name())
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(.green)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(viewModel.options.detail())
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.7))
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
        .padding(.bottom, 2)
    }

    @ViewBuilder
    private var settings: some View {
        let options = viewModel.options
        OptionRow(
            title: String(localized: "saved_match_sets"),
            value: options.mode == .oneSet ? "1" : "3",
            onNext: { viewModel.selectNextMode() }
        )
        OptionRow(
            title: String(localized: "mode_game_threshold"),
            value: "\(options.gameThreshold)",
            onNext: { viewModel.selectNextGameThreshold() }
        )
        TieBreakRow(
            tieBreakAt: options.tieBreakAt,
            ruleKey: TieBreakPreference.ruleKey(tieBreakAt: options.tieBreakAt, gameThreshold: options.gameThreshold),
            onNext: { viewModel.selectNextTieBreak() }
        )
        Toggle(String(localized: "mode_no_ad"), isOn: $viewModel.noAdRule)
            .font(.system(size: 14))
            .toggleStyle(SwitchToggleStyle(tint: .green))
        // 1세트에서는 매치 타이브레이크를 하지 않는다.
        if options.mode == .bestOfThree {
            Toggle(String(localized: "mode_match_tiebreak"), isOn: $viewModel.matchTieBreak)
                .font(.system(size: 14))
                .toggleStyle(SwitchToggleStyle(tint: .green))
        }
    }

    @ViewBuilder
    private var buttons: some View {
        Button { onSave(viewModel.options) } label: {
            Text(viewModel.isAlreadySaved ? String(localized: "saved_match_already_saved") : String(localized: "saved_match_save"))
                .font(.system(size: 15, weight: .semibold))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(.green)
        .disabled(viewModel.isAlreadySaved)

        if viewModel.editing != nil {
            Button { asksDelete = true } label: {
                Text(String(localized: "saved_match_delete"))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.red)
                    .frame(maxWidth: .infinity)
            }
        }
    }
}

#Preview {
    SavedMatchEditView(
        options: MatchOptions(mode: .oneSet, noAdRule: true, tieBreakAt: 5), editing: nil, savedMatches: [],
        onSave: { _ in }, onDelete: {}
    )
}
