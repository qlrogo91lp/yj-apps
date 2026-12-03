import CloudKit
import Combine
import ConnectivityCore
import SwiftData
import SwiftUI

@main
struct HaruchiFitApp: App {
    static let modelContainer: ModelContainer = {
        do {
            return try WorkoutStorageMigration.open()
        } catch {
            fatalError("HaruchiFit: 로컬 저장소를 열지 못했다 — \(error)")
        }
    }()

    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("onboardingSeenVersion") private var onboardingSeenVersion = 0
    @StateObject private var sync: WorkoutSyncCoordinator
    @StateObject private var alerts: AppAlertCenter
    @StateObject private var backup: WorkoutBackupCoordinator
    @State private var backupAfterSave: Task<Void, Never>?
    private let connectivity: HaruchiFitConnectivity

    init() {
        // 워치 기록 저장과 import 삽입이 같은 컨텍스트를 본다. 둘로 나누면
        // 서로의 변경을 못 보고 rollback 이 간섭할 수 있다 (PersistenceService — 단일 컨텍스트).
        let context = Self.modelContainer.mainContext
        let alerts = AppAlertCenter()
        _alerts = StateObject(wrappedValue: alerts)
        _sync = StateObject(wrappedValue: WorkoutSyncCoordinator(context: context, alerts: alerts))
        _backup = StateObject(wrappedValue: WorkoutBackupCoordinator(context: context))
        // 서비스는 프로세스당 하나. 래퍼가 init 안에서 onReceive 등록까지 마치므로
        // 콜드런치 때 먼저 도착한 배달을 놓치지 않는다 (YJKit README).
        // 저장은 받는 즉시 여기서 한다 — 화면이 없는 백그라운드 실행에서도 돈다.
        connectivity = HaruchiFitConnectivity(service: ConnectivityService()) { message in
            do {
                try context.saveWatchRecord(message)
            } catch {
                context.rollback()
                print("[HaruchiFit] 워크아웃 저장 실패 — \(error)")
                alerts.report(.saveFailed)
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if showsOnboarding {
                    OnboardingView(onFinished: finishOnboarding)
                } else {
                    ContentView()
                }
            }
            .preferredColorScheme(.dark)
            .modelContainer(Self.modelContainer)
            .environmentObject(sync)
            .environmentObject(alerts)
            .environmentObject(backup)
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                while !Task.isCancelled {
                    await backup.syncWhenActive { sync.protectedRecordID == nil }
                    try? await Task.sleep(for: .seconds(30))
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .CKAccountChanged).receive(on: RunLoop.main)) { _ in
                backup.accountDidChange()
                scheduleBackup()
            }
            .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave, object: Self.modelContainer.mainContext)) { _ in
                guard backup.localDidSave() else { return }
                scheduleBackup()
            }
            .onChange(of: sync.protectedRecordID) { _, id in
                if id == nil { scheduleBackup() }
            }
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase != .active { backupAfterSave?.cancel() }
                // onChange 는 기본으로 초기값을 넘기지 않는다. 콜드 런치도 포그라운드 진입이다.
                // 온보딩을 마치기 전에는 동기화를 돌리지 않는다 — 동기화가 건강 권한을 요청하기 때문이다.
                guard phase == .active, !showsOnboarding else { return }
                Task { await sync.sync() }
            }
        }
    }

    private var showsOnboarding: Bool {
        OnboardingGate.shouldShow(seenVersion: onboardingSeenVersion)
    }

    private func scheduleBackup() {
        guard scenePhase == .active else { return }
        backupAfterSave?.cancel()
        backupAfterSave = Task {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, scenePhase == .active else { return }
            await backup.syncWhenActive { sync.protectedRecordID == nil }
        }
    }

    /// 본 버전을 먼저 남기고 첫 동기화를 돌린다 — 권한 시트가 뜬 채 앱이 꺼져도 다시 온보딩이 뜨지 않는다.
    private func finishOnboarding() {
        onboardingSeenVersion = OnboardingGate.version
        Task { await sync.sync() }
    }
}
