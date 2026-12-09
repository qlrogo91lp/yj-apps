import Foundation
import SwiftData

/// Runs `WorkoutBackupReconciler` between the record store and the mirrored backup store.
/// System mirroring moves the backup store to and from iCloud, so there is no status to show.
@MainActor
final class WorkoutBackupCoordinator {
    private let records: ModelContext
    private let cloud: ModelContainer

    init(records: ModelContext, cloud: ModelContainer) {
        self.records = records
        self.cloud = cloud
    }

    func reconcile(canApplyRemote: Bool) {
        // A new context per run sees the rows mirroring imported since the last one.
        let cloudContext = ModelContext(cloud)
        do {
            try WorkoutBackupReconciler.run(records: records, cloud: cloudContext, canApplyRemote: canApplyRemote)
        } catch {
            records.rollback()
            cloudContext.rollback()
            print("[HaruchiFit] 백업 맞추기 실패 — \(error)")
        }
    }
}
