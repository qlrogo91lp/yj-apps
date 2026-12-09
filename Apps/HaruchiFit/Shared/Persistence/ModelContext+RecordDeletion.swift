import Foundation
import SwiftData

extension ModelContext {
    /// Delete from the app store and retain a durable tombstone. HealthKit is read-only here.
    @discardableResult
    func deleteRecord(_ record: WorkoutRecord) -> Bool {
        do {
            let uuid = record.healthKitUUID
            let appID = record.appRecordID ?? UUID()
            // The health key is canonical for a HealthKit workout: import and Watch replay check it,
            // while an older link (12/3 account key, or an app key from before the UUID arrived) may differ.
            let previousLink = record.backupLink
            let name = uuid.map(Self.healthBackupName) ?? previousLink ?? Self.appBackupName(appID)
            let entry: WorkoutBackupEntry
            if let existing = try workoutBackupEntry(named: name) {
                entry = existing
            } else {
                entry = WorkoutBackupEntry(name: name)
                insert(entry)
            }
            entry.hasDeletionMarker = true
            let matches = FetchDescriptor<WorkoutRecord>(predicate: #Predicate {
                (uuid != nil && $0.healthKitUUID == uuid) || $0.backupLink == name
                    || (previousLink != nil && $0.backupLink == previousLink)
            })
            let related = try fetch(matches)
            for other in related where other !== record {
                delete(other)
            }
            delete(record)
            try save()
            return true
        } catch {
            rollback()
            print("[HaruchiFit] 기록 삭제 실패 — \(error)")
            return false
        }
    }
}
