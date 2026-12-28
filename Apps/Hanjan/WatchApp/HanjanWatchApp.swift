import ConnectivityCore
import SwiftUI

@main struct HanjanWatchApp: App {
    @StateObject private var store: WatchSessionStore
    init() {
        let connectivity = ConnectivityService()
        #if DEBUG
            let clock = DemoClock()
            let sessionStore = WatchSessionStore(connectivity: connectivity, now: clock.now)
        #else
            let sessionStore = WatchSessionStore(connectivity: connectivity)
        #endif
        #if DEBUG
            if let demo = DemoLaunch.state(), !demo.showsHistory {
                sessionStore.end()
                sessionStore.receive(ConfigMessage(kinds: DrinkPresets.all, limit: 8))
                sessionStore.start()
                sessionStore.selectKind(DrinkPresets.soju.id)
                let drink = {
                    clock.advance()
                    sessionStore.tapMain()
                }
                for _ in 0 ..< (demo == .over ? 9 : 2) {
                    drink()
                }
                if demo != .over {
                    sessionStore.selectKind(DrinkPresets.beer.id)
                    drink()
                    sessionStore.selectKind(DrinkPresets.soju.id)
                }
                if demo == .toast { sessionStore.cycleToast() }
            }
            clock.finish()
        #endif
        _store = StateObject(wrappedValue: sessionStore)
    }

    var body: some Scene {
        WindowGroup { SessionView(store: store).preferredColorScheme(.dark) }
    }
}
