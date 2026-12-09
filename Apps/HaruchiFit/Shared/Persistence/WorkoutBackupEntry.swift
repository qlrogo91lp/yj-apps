import Foundation
import SwiftData

/// The last acknowledged server snapshot is the merge base. The current record is the durable
/// outbox value, compared with that base. A deletion has no remaining workout row.
@Model
final class WorkoutBackupEntry {
    var name: String
    // Stores from the 11/19 builds carry CloudKit history, and Core Data refuses property renames on them
    // even when opened with `.none`. The 12/3 dev-only `isDeleted` column is dropped and this one is added,
    // so markers reset to false.
    var hasDeletionMarker = false
    var serverDeleted = false
    var serverPayload: Data?

    init(name: String) {
        self.name = name
    }

    func base() throws -> WorkoutBackupPayload? {
        try serverPayload.map { try JSONDecoder().decode(WorkoutBackupPayload.self, from: $0) }
    }
}

struct WorkoutBackupChange {
    let name: String
    let payload: WorkoutBackupPayload?
}
