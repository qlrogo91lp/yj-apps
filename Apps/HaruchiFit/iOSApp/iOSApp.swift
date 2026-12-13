import Combine
import ConnectivityCore
import CoreData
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

    static let backupContainer: ModelContainer = {
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-initCloudKitSchema") {
                CloudKitSchemaInitializer.run()
            }
        #endif
        do {
            return try WorkoutBackupStorage.open(cloud: true)
        } catch {
            fatalError("HaruchiFit: 백업 저장소를 열지 못했다 — \(error)")
        }
    }()

    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("onboardingSeenVersion") private var onboardingSeenVersion = 0
    @StateObject private var sync: WorkoutSyncCoordinator
    @StateObject private var alerts: AppAlertCenter
    @State private var backupAfterSave: Task<Void, Never>?
    private let backup: WorkoutBackupCoordinator
    private let connectivity: HaruchiFitConnectivity

    init() {
        // 워치 기록 저장과 import 삽입이 같은 컨텍스트를 본다. 둘로 나누면
        // 서로의 변경을 못 보고 rollback 이 간섭할 수 있다 (PersistenceService — 단일 컨텍스트).
        let context = Self.modelContainer.mainContext
        let alerts = AppAlertCenter()
        _alerts = StateObject(wrappedValue: alerts)
        _sync = StateObject(wrappedValue: WorkoutSyncCoordinator(context: context, alerts: alerts))
        backup = WorkoutBackupCoordinator(records: context, cloud: Self.backupContainer)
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
            .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave, object: Self.modelContainer.mainContext)) { _ in
                scheduleBackup()
            }
            // 미러링이 백업 저장소에 가져온 행. 어느 저장소에서 왔는지 거르지 않는다.
            .onReceive(NotificationCenter.default.publisher(for: .NSPersistentStoreRemoteChange).receive(on: RunLoop.main)) { _ in
                scheduleBackup()
            }
            .onChange(of: sync.protectedRecordID) { _, id in
                if id == nil { scheduleBackup() }
            }
            .onChange(of: scenePhase, initial: true) { previous, phase in
                if previous == .active, phase != .active {
                    // 디바운스는 포그라운드에서만 돈다. 편집 직후 앱을 떠나도 그 편집이 백업 저장소에 들어가도록
                    // 떠나는 순간 한 번 바로 맞춘다. 저장 알림이 오지 않는 경우에도 이 한 번이 편집을 옮긴다.
                    backupAfterSave?.cancel()
                    reconcileBackup()
                }
                // onChange 는 기본으로 초기값을 넘기지 않는다. 콜드 런치도 포그라운드 진입이다.
                // 온보딩을 마치기 전에는 동기화를 돌리지 않는다 — 동기화가 건강 권한을 요청하기 때문이다.
                guard phase == .active, !showsOnboarding else { return }
                scheduleBackup()
                Task { await sync.sync() }
            }
        }
    }

    private var showsOnboarding: Bool {
        OnboardingGate.shouldShow(seenVersion: onboardingSeenVersion)
    }

    /// 맞추기의 저장도 저장 알림을 부르지만, 바뀐 게 없는 다음 맞추기는 저장하지 않아 거기서 멈춘다.
    /// 포그라운드가 아니면 예약하지 않는다.
    private func scheduleBackup() {
        guard scenePhase == .active else { return }
        backupAfterSave?.cancel()
        backupAfterSave = Task {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, scenePhase == .active else { return }
            reconcileBackup()
        }
    }

    /// 상세 시트가 기록을 띄우고 있는 동안은 복원·삭제가 그 기록을 건드리지 않도록 맞추기를 건너뛴다.
    private func reconcileBackup() {
        backup.reconcile(canApplyRemote: sync.protectedRecordID == nil)
    }

    /// 본 버전을 먼저 남기고 첫 동기화를 돌린다 — 권한 시트가 뜬 채 앱이 꺼져도 다시 온보딩이 뜨지 않는다.
    private func finishOnboarding() {
        onboardingSeenVersion = OnboardingGate.version
        Task { await sync.sync() }
    }
}
