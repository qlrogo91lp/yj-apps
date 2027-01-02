import SwiftUI

struct ModeView: View {
    /// 고른 경기를 시작한다. 시작했으면 true — 그때만 마지막 설정으로 기억한다.
    let onStart: (MatchOptions) -> Bool
    /// 저장한 경기 시트를 열고 닫을 때 알린다.
    let onSheetChange: (Bool) -> Void
    @StateObject private var selectionVM = ModeViewModel()
    @State private var sheet: Sheet?

    /// 저장한 것이 없으면 바로 새 경기를, 있으면 목록을 연다.
    /// 열 때 정한다 — 첫 경기를 저장해 닫히는 동안 목록으로 바뀌어 보이지 않게 한다.
    private enum Sheet: Identifiable {
        case add, list

        var id: Self {
            self
        }
    }

    private let top = "top"

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 10) {
                    startButtons
                        .id(top)

                    Divider().background(Color.white.opacity(0.2))

                    settings

                    QuietButton(
                        icon: selectionVM.savedMatches.isEmpty ? "plus" : nil,
                        title: selectionVM.savedMatches.isEmpty ? String(localized: "saved_match_add") : String(localized: "saved_match_edit"),
                        action: { sheet = selectionVM.savedMatches.isEmpty ? .add : .list }
                    )
                    .padding(.top, 2)
                }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Color.clear.frame(width: 36, height: 36)
                    }
                }
                .padding(.horizontal, 8)
            }
            // 새 경기는 화면 위쪽, 저장한 것들의 맨 끝에 생긴다. 맨 아래 버튼에 머물면 저장됐는지 보이지 않는다.
            .onChange(of: selectionVM.savedMatches.count) { old, new in
                if new > old { proxy.scrollTo(top, anchor: .top) }
            }
        }
        .sheet(item: $sheet, onDismiss: { onSheetChange(false) }, content: { savedMatchesSheet($0) })
        .onChange(of: sheet) { if sheet != nil { onSheetChange(true) } }
        .onAppear { onSheetChange(sheet != nil) }
    }

    private var startButtons: some View {
        VStack(spacing: 10) {
            ForEach(selectionVM.savedMatches) { match in
                SavedMatchCard(options: match.options) { start(selectionVM.options(savedMatchId: match.id)) }
            }
            ModeOptionItem(mode: .oneSet) { start(selectionVM.options(for: .oneSet)) }
            ModeOptionItem(mode: .bestOfThree) { start(selectionVM.options(for: .bestOfThree)) }
        }
    }

    @ViewBuilder
    private var settings: some View {
        OptionRow(
            title: String(localized: "mode_game_threshold"),
            value: "\(selectionVM.gameThreshold)",
            onNext: { selectionVM.gameThreshold = MatchOptions.nextGameThreshold(after: selectionVM.gameThreshold) }
        )

        TieBreakRow(
            tieBreakAt: selectionVM.tieBreakAt,
            ruleKey: selectionVM.tieBreakRuleKey,
            onNext: { selectionVM.selectNextTieBreak() }
        )

        Toggle(String(localized: "mode_no_ad"), isOn: $selectionVM.noAdRule)
            .font(.system(size: 14))
            .toggleStyle(SwitchToggleStyle(tint: .green))

        Toggle(String(localized: "mode_match_tiebreak"), isOn: $selectionVM.matchTieBreak)
            .font(.system(size: 14))
            .toggleStyle(SwitchToggleStyle(tint: .green))
    }

    @ViewBuilder
    private func savedMatchesSheet(_ sheet: Sheet) -> some View {
        switch sheet {
        case .add:
            SavedMatchEditView(
                options: selectionVM.options, editing: nil, savedMatches: selectionVM.savedMatches,
                onSave: {
                    selectionVM.save($0, editing: nil)
                    self.sheet = nil
                },
                onDelete: {}
            )
        case .list:
            SavedMatchListView(
                savedMatches: selectionVM.savedMatches,
                newMatchOptions: selectionVM.options,
                onSave: { selectionVM.save($0, editing: $1) },
                onDelete: {
                    selectionVM.deleteMatch(id: $0)
                    if selectionVM.savedMatches.isEmpty { self.sheet = nil }
                }
            )
        }
    }

    private func start(_ options: MatchOptions) {
        if onStart(options) { selectionVM.remember(options) }
    }
}
