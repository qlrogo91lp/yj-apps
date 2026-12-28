import Combine
import ConnectivityCore
import PersistenceCore
import SwiftData
import SwiftUI
import UserNotifications

@MainActor final class AppServices: ObservableObject {
    let container: ModelContainer
    let settings: AppSettings
    let store: PhoneSessionStore
    let liveActivity = LiveActivityController()
    private let connectivity: ConnectivityService

    init() {
        #if DEBUG
            // 앱 컨테이너를 열기 전에 끝내야 두 저장소가 동시에 미러링하지 않는다.
            if ProcessInfo.processInfo.arguments.contains("-initCloudKitSchema") {
                CloudKitSchemaInitializer.run()
            }
        #endif
        container = PersistenceContainerFactory.make(for: HanjanSchema.models)
        let archive = SessionArchive(context: container.mainContext)
        do { try archive.seedPresetsIfNeeded() } catch { NSLog("프리셋 저장 실패: %@", String(describing: error)) }
        settings = AppSettings()
        connectivity = ConnectivityService()
        #if DEBUG
            let clock = DemoClock()
            store = PhoneSessionStore(connectivity: connectivity, archive: archive, settings: settings, now: clock.now)
        #else
            store = PhoneSessionStore(connectivity: connectivity, archive: archive, settings: settings)
        #endif
        store.onChange = { [weak self] session in self?.sync(session) }
        store.onRecordEnded = { [container] id in
            Task { await PlaceNameFiller.shared.fill(sessionId: id, in: container.mainContext) }
        }
        AddDrinkIntent.handler = { [weak store] in store?.tapMain() }
        store.pushConfig()
        sync(store.session)
        fillRecentPlaces()
        #if DEBUG
            if let demo = DemoLaunch.state() { run(demo, clock: clock) }
            clock.finish()
        #endif
    }

    #if DEBUG
        private func run(_ demo: DemoLaunch, clock: DemoClock) {
            settings.hasOnboarded = true
            settings.limit = 8
            if demo.showsHistory {
                #if targetEnvironment(simulator)
                    DemoRecords.seed(in: container.mainContext, now: DemoLaunch.now ?? Date())
                #endif
                return
            }
            store.end()
            store.start()
            let drink = {
                clock.advance()
                self.store.tapMain()
            }
            store.selectKind(DrinkPresets.soju.id)
            for _ in 0 ..< (demo == .over ? 9 : 2) {
                drink()
            }
            if demo != .over {
                store.selectKind(DrinkPresets.beer.id)
                drink()
                store.selectKind(DrinkPresets.soju.id)
            }
            if demo == .toast { store.cycleToast() }
            store.pushConfig()
        }
    #endif

    /// 종료 때 장소 이름을 찾지 못한 최근 기록을 다시 시도한다.
    func fillRecentPlaces() {
        Task { await PlaceNameFiller.shared.fillRecent(in: container.mainContext) }
    }

    func sync(_ session: LiveSession?) {
        let name = store.kinds.first(where: { $0.id == session?.currentKindId })?.name ?? ""
        liveActivity.sync(session, kindName: name)
    }
}

final class NotificationDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_: UIApplication, didFinishLaunchingWithOptions _: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    /// 앱이 화면에 떠 있으면 시스템이 알림을 숨긴다. 잔을 누르는 순간의 한도 알림이 보이도록 직접 띄운다.
    /// 회고 알림은 배너를 놓쳐도 다시 누를 수 있게 알림 센터에도 남긴다.
    @MainActor func userNotificationCenter(_: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions
    {
        notification.request.content.userInfo["sessionId"] == nil ? [.banner, .sound] : [.banner, .sound, .list]
    }

    /// `nonisolated` 로 두면 완료 핸들러가 메인이 아닌 스레드에서 불려, 뒤에 있거나 꺼진 앱에서 알림을 누를 때 앱이 죽는다.
    @MainActor func userNotificationCenter(_: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let raw = response.notification.request.content.userInfo["sessionId"] as? String, let id = UUID(uuidString: raw) else { return }
        ReviewRouter.shared.sessionId = id
    }
}

@MainActor final class ReviewRouter: ObservableObject {
    static let shared = ReviewRouter()
    @Published var sessionId: UUID?
}

@main struct HanjanApp: App {
    @UIApplicationDelegateAdaptor(NotificationDelegate.self) private var delegate
    @StateObject private var services = AppServices()
    var body: some Scene {
        WindowGroup {
            RootView(store: services.store, settings: services.settings, onActive: {
                services.sync(services.store.session)
                services.fillRecentPlaces()
            })
            .modelContainer(services.container)
            .preferredColorScheme(.dark)
        }
    }
}
