import Combine
import Foundation

@MainActor final class SessionViewModel: ObservableObject {
    let store: WatchSessionStore
    @Published private(set) var currentTime = Date()
    private let toastNotice = ToastNotice()
    private var subscriptions: Set<AnyCancellable> = []
    init(store: WatchSessionStore) {
        self.store = store
        store.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &subscriptions)
        toastNotice.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &subscriptions)
        store.$session.sink { [weak self] in self?.toastNotice.sessionChanged($0) }.store(in: &subscriptions)
    }

    var notice: String? {
        toastNotice.message
    }

    func tick() {
        #if DEBUG
            currentTime = DemoLaunch.now ?? Date()
        #else
            currentTime = Date()
        #endif
        store.tick()
    }

    func tapMain() {
        store.tapMain()
        toastNotice.drank(store.session?.ledger.last)
    }

    func undo() {
        guard let entry = store.session?.ledger.last else { return }
        store.undo(); toastNotice.undid(entry)
    }
}
