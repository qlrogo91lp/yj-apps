import SwiftData
import SwiftUI

@main
struct TennisCounterApp: App {
    @State private var storage: RalliStorage?
    @State private var openFailed = false
    @State private var isLaunching = true
    @AppStorage("onboardingSeenVersion") private var onboardingSeenVersion = 0
    @AppStorage("tennisHealthIntroSeen") private var tennisHealthIntroSeen = false
    @AppStorage("tennisHealthImportRequested") private var healthImportRequested = false
    @AppStorage("upgradedBeforeRalliHealthIntro") private var upgraded = false
    private var intro: OnboardingGate.Intro {
        OnboardingGate.intro(seenVersion: onboardingSeenVersion, healthSeen: tennisHealthIntroSeen, upgraded: upgraded)
    }

    @State private var isRequesting = false

    init() {
        AppCrashReporter.start()
        _ = MatchConnectivity.shared
        Task { @MainActor in LiveActivityService.shared.endAll() }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if openFailed {
                    VStack {
                        Text("storage_open_failed")
                        Button("storage_retry", action: openStores)
                    }
                } else if isLaunching || storage == nil {
                    LaunchScreenView(onFinished: { isLaunching = false })
                } else if intro == .walkthrough {
                    OnboardingView(onFinished: finishIntro)
                        .disabled(isRequesting)
                } else if intro == .health {
                    OnboardingView(healthOnly: true, onFinished: finishIntro)
                        .disabled(isRequesting)
                } else if let storage {
                    MainTabView(healthContainer: storage.health)
                        .modifier(TennisHealthRefresh())
                        .modelContainer(storage.scores)
                }
            }
            .task { openStores() }
        }
    }

    private func openStores() {
        do {
            let stores = try RalliAppStores.shared.open()
            if stores.upgradedExistingStore, !tennisHealthIntroSeen { upgraded = true }
            storage = stores
            openFailed = false
        } catch {
            openFailed = true
        }
    }

    private func finishIntro(requestHealth: Bool) {
        guard !isRequesting else { return }
        isRequesting = true
        Task { @MainActor in
            let requested = await requestHealth ? (try? TennisHealthKitReader().requestAccess()) == true : false
            withAnimation {
                healthImportRequested = requested
                upgraded = false
                tennisHealthIntroSeen = true
                onboardingSeenVersion = OnboardingGate.version
            }
            isRequesting = false
        }
    }
}

struct MainTabView: View {
    let healthContainer: ModelContainer
    @State private var isMatchActive = false
    @State private var selectedTab: Int = 0
    @State private var historyActivationID = 0
    @State private var showHistoryList = false
    @State private var remoteSession: SessionStartMessage?
    private let connectivity = MatchConnectivity.shared

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            TabView(selection: Binding(get: { selectedTab }, set: { selectTab($0) })) {
                SummaryView(healthContainer: healthContainer, onShowHistory: { selectTab(2, showList: true) })
                    .tabItem { Label(String(localized: "tab_summary"), systemImage: "chart.bar.fill") }
                    .tag(0)

                HomeView(onMatchStart: {
                    connectivity.receivedWorkoutEnd = nil
                    connectivity.receivedMatchEnd = nil
                    connectivity.receivedMatchSaveResult = nil
                    withAnimation { isMatchActive = true }
                })
                .tabItem { Label(String(localized: "tab_match"), systemImage: "sportscourt.fill") }
                .tag(1)

                HistoryView(activationID: historyActivationID, showListOnActivation: showHistoryList)
                    .tabItem { Label(String(localized: "tab_history"), systemImage: "clock.fill") }
                    .tag(2)
            }
            // .colorScheme 은 SwiftUI 하위 트리만 바꾼다 — 시트 그래버·알림창·키보드는
            // 시스템 스타일을 따라가므로 앱 전체 고정은 .preferredColorScheme 으로 한다
            .preferredColorScheme(.dark)

            if isMatchActive {
                NavigationStack {
                    WorkoutSessionView(
                        remoteSession: remoteSession,
                        onExit: {
                            selectTab(1)
                            remoteSession = nil
                            withAnimation { isMatchActive = false }
                        }
                    )
                }
                .transition(.opacity)
            }
        }
        .onReceive(connectivity.$receivedSessionStart.compactMap(\.self)) { msg in
            guard !isMatchActive, connectivity.canAdoptSession(msg) else { return }
            remoteSession = msg
            connectivity.receivedSessionStart = nil
            connectivity.receivedWorkoutEnd = nil
            connectivity.receivedMatchEnd = nil
            connectivity.receivedMatchSaveResult = nil
            withAnimation { isMatchActive = true }
        }
    }

    private func selectTab(_ tab: Int, showList: Bool = false) {
        if tab == 2, selectedTab != tab {
            showHistoryList = showList
            historyActivationID += 1
        }
        selectedTab = tab
    }
}
