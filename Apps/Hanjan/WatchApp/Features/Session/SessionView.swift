import Combine
import SwiftUI

struct SessionView: View {
    @StateObject private var viewModel: SessionViewModel
    @Environment(\.scenePhase) private var scenePhase
    private let timer = Timer.publish(every: 60, on: .main, in: .common).autoconnect()
    init(store: WatchSessionStore) {
        _viewModel = StateObject(wrappedValue: SessionViewModel(store: store))
    }

    var body: some View {
        Group {
            if let session = viewModel.store.session {
                SessionPagesView(session: session, kinds: viewModel.store.kinds, notice: viewModel.notice, now: viewModel.currentTime,
                                 onSelect: viewModel.store.selectKind, onToast: viewModel.store.cycleToast,
                                 onUndo: viewModel.undo, onDrink: viewModel.tapMain, onEnd: viewModel.store.end)
            } else { StartView(onStart: viewModel.store.start) }
        }
        .background(BrandColor.background)
        .onAppear { viewModel.tick() }
        .onReceive(timer) { _ in viewModel.tick() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { viewModel.tick() } }
    }
}

#Preview { SessionView(store: WatchSessionStore(defaults: .standard)) }
