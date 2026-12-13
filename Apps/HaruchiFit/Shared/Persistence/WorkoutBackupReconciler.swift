import Foundation
import SwiftData

/// Brings the local record store and the mirrored backup store into agreement. No network is involved:
/// system mirroring moves `backup.store` to and from iCloud.
@MainActor
enum WorkoutBackupReconciler {
    /// Returns `true` when either store saved. A run with nothing to do saves nothing, so the save
    /// notifications that schedule the next run stop here. If this throws, the caller rolls back both contexts.
    ///
    /// A missing backup row is not a deletion. Deletions travel only as rows with `hasDeletionMarker`.
    @discardableResult
    static func run(records: ModelContext, cloud: ModelContext, canApplyRemote: Bool = true) throws -> Bool {
        // A record open in the detail sheet must not be replaced or deleted underneath it.
        guard canApplyRemote else { return false }
        var saved = false
        let center = NotificationCenter.default
        let observers = [records, cloud].map { context in
            center.addObserver(forName: ModelContext.didSave, object: context, queue: nil) { _ in saved = true }
        }
        defer { observers.forEach(center.removeObserver) }

        try records.prepareWorkoutBackup()
        let remote = try cloud.cloudWorkoutChanges()
        let incoming = try records.unseenWorkoutBackup(in: remote)
        if !incoming.isEmpty { try records.applyWorkoutBackupPage(incoming) }
        try records.consolidateWorkoutBackupDuplicates()
        if records.hasChanges { try records.save() }

        let pending = try records.pendingWorkoutBackup(missingFrom: Set(remote.map(\.name)))
        if !pending.isEmpty {
            // Backup store first, ledger second. In the reverse order the ledger would hold the new base while the
            // row still has the old value, and the next run would revert the local edit to it. With this order the
            // only window is between the two saves, and the worst case is one edit back to the base reappearing.
            try cloud.writeCloudWorkouts(pending)
            try records.acknowledgeWorkoutBackup(pending)
        }
        return saved
    }
}
