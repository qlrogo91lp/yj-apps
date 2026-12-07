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
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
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
                backupFooter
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

    private var backupFooter: some View {
        VStack(alignment: .leading, spacing: 4) {
            if backup.isRunning {
                if case let .uploading(confirmed, total) = backup.status {
                    VStack(alignment: .leading, spacing: 4) {
                        backupRowLayout {
                            Text("backup_uploading")
                        } trailing: {
                            Text("backup_count \(confirmed) \(total)").monospacedDigit()
                        }
                        ProgressView(value: Double(confirmed), total: Double(total))
                            .accessibilityHidden(true)
                    }
                    .accessibilityElement(children: .combine)
                } else {
                    HStack {
                        ProgressView().controlSize(.small)
                        backupLabel
                    }
                    .accessibilityElement(children: .combine)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                backupRowLayout {
                    backupLabel
                } trailing: {
                    backupAction
                }
                if !backup.status.isCompleted {
                    Text("backup_local_note").foregroundStyle(.secondary)
                }
            }
        }
        .font(.footnote)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(HaruchiPalette.surface)
    }

    @ViewBuilder private func backupRowLayout(@ViewBuilder content: () -> some View, @ViewBuilder trailing: () -> some View) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                content()
                trailing()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack {
                content()
                Spacer()
                trailing()
            }
        }
    }

    @ViewBuilder private var backupAction: some View {
        if let retryAfter = backup.retryAfter {
            TimelineView(.explicit([retryAfter])) { _ in
                if Date.now < retryAfter {
                    Text("backup_retry_at \(retryAfter.formatted(date: .omitted, time: .standard))")
                } else {
                    syncButton
                }
            }
        } else {
            syncButton
        }
    }

    private var syncButton: some View {
        Button {
            Task { await backup.syncWhenActive { sync.protectedRecordID == nil } }
        } label: {
            switch backup.status {
            case .failed, .unavailable, .otherAccount: Text("backup_retry")
            default: Text("backup_sync_now")
            }
        }
        .disabled(sync.protectedRecordID != nil)
    }

    @ViewBuilder private var backupLabel: some View {
        switch backup.status {
        case .waiting: Text("backup_waiting")
        case .checking(0): Text("backup_checking")
        case let .checking(count): Text("backup_checked \(count)")
        case .uploading: Text("backup_uploading")
        case let .pending(count): Text("backup_pending \(count)")
        case let .completed(date): Text("backup_last_completed \(date.formatted(date: .abbreviated, time: .shortened))")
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
