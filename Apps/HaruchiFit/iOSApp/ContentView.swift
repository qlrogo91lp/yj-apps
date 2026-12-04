import SwiftData
import SwiftUI

/// 세 탭의 공통 셸. 각 화면이 자신의 내비게이션 상태를 소유한다.
/// 실패 알림은 어느 탭에서든 생길 수 있어 여기서 띄운다.
struct ContentView: View {
    private enum Tab: Hashable {
        case home, records, statistics
    }

    @EnvironmentObject private var alerts: AppAlertCenter
    @EnvironmentObject private var backup: WorkoutBackupCoordinator
    @EnvironmentObject private var sync: WorkoutSyncCoordinator
    @State private var tab: Tab = .home

    var body: some View {
        TabView(selection: $tab) {
            HomeView(onShowAllRecords: { tab = .records })
                .tabItem { Label("tab_home", systemImage: "house.fill") }
                .tag(Tab.home)

            RecordsView()
                .tabItem { Label("tab_records", systemImage: "list.bullet.rectangle") }
                .tag(Tab.records)

            StatisticsView()
                .tabItem { Label("tab_statistics", systemImage: "chart.bar.fill") }
                .tag(Tab.statistics)
        }
        .tint(HaruchiPalette.accent)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if tab == .records {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        backupLabel
                        Spacer()
                        Button("backup_sync_now") {
                            Task { await backup.syncWhenActive { sync.protectedRecordID == nil } }
                        }
                    }
                    Text("backup_local_note").foregroundStyle(.secondary)
                }
                .font(.footnote)
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(HaruchiPalette.surface)
            }
        }
        .toolbarBackground(HaruchiPalette.surface, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .alert(alerts.current?.title ?? "",
               isPresented: Binding(get: { alerts.current != nil },
                                    set: { if !$0 { alerts.current = nil } }),
               presenting: alerts.current)
        { _ in
            Button("btn_ok", role: .cancel) {}
        } message: { alert in
            Text(alert.message)
        }
    }

    @ViewBuilder private var backupLabel: some View {
        switch backup.status {
        case .waiting: Text("backup_waiting")
        case .restoring: Text("backup_restoring")
        case let .pending(count): Text("backup_pending \(count)")
        case let .completed(date): Text("backup_completed \(date.formatted(date: .abbreviated, time: .shortened))")
        case .unavailable: Text("backup_unavailable")
        case .otherAccount: Text("backup_other_account")
        case let .failed(count):
            if let count {
                Text("backup_failed_count \(count)")
            } else {
                Text("backup_failed")
            }
        }
    }
}

#Preview {
    let container = ContentPreview.container
    let alerts = AppAlertCenter()
    ContentView()
        .modelContainer(container)
        .environmentObject(WorkoutSyncCoordinator(context: ModelContext(container), alerts: alerts))
        .environmentObject(WorkoutBackupCoordinator(context: ModelContext(container)))
        .environmentObject(alerts)
        .preferredColorScheme(.dark)
}

private enum ContentPreview {
    static let container: ModelContainer = {
        do {
            return try WorkoutStorageMigration.open(inMemory: true)
        } catch {
            fatalError("미리보기 컨테이너를 만들지 못했다 — \(error)")
        }
    }()
}
