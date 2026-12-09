import Foundation
import SwiftData

extension ModelContext {
    /// Delete from the app store and retain a durable tombstone. HealthKit is read-only here.
    @discardableResult
    func deleteRecord(_ record: WorkoutRecord) -> Bool {
        do {
            let uuid = record.healthKitUUID
            let appID = record.appRecordID ?? UUID()
            let name = record.backupLink ?? uuid.map(Self.healthBackupName) ?? Self.appBackupName(appID)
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
