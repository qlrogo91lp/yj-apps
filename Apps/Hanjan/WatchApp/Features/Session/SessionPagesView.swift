import SwiftUI

/// 진행 중 화면: 입력 페이지와 요약 페이지. 술자리마다 새로 만들어지므로 늘 첫 페이지에서 시작한다.
struct SessionPagesView: View {
    let session: LiveSession
    let kinds: [DrinkKind]
    let notice: String?
    let now: Date
    let onSelect: (UUID) -> Void
    let onToast: () -> Void
    let onUndo: () -> Void
    let onDrink: () -> Void
    let onEnd: () -> Void
    @State private var page = Page.counter
    @State private var picking = false

    private enum Page {
        case counter, summary
    }

    private var kindName: String {
        kinds.first(where: { $0.id == session.currentKindId })?.name ?? "술"
    }

    var body: some View {
        NavigationStack {
            TabView(selection: $page) {
                CounterPageView(session: session, notice: notice, onUndo: onUndo, onDrink: onDrink)
                    .tag(Page.counter)
                SummaryPageView(session: session, now: now, onEnd: onEnd)
                    .tag(Page.summary)
            }
            .tabViewStyle(.page)
            .toolbar {
                CounterToolbar(kindName: kindName, every: session.toast.every, isHidden: page != .counter,
                               onPickKind: { picking = true }, onToast: onToast)
            }
        }
        .sheet(isPresented: $picking) { KindPickerView(kinds: kinds, selected: session.currentKindId) { id in onSelect(id); picking = false } }
    }
}
