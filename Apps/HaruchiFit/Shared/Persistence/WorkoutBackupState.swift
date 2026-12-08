import CryptoKit
import Foundation
import SwiftData

/// Account ownership and pull progress live in the same local SQLite store as the records.
@Model
final class WorkoutBackupState {
    enum OwnershipError: Error {
        case differentAccount
    }

    var account: String
    var linkKey: Data?
    var pullToken: Data?
    var lastCompleted: Date?

    init(account: String) {
        self.account = account
    }

    func healthLink(for uuid: UUID) -> String? {
        guard let linkKey else { return nil }
        let input = Data("HaruchiFit/health-link/v1/\(uuid.uuidString)".utf8)
        let digest = HMAC<SHA256>.authenticationCode(for: input, using: SymmetricKey(data: linkKey))
        return "hk-v1-" + digest.map { String(format: "%02x", $0) }.joined()
    }
}

/// The last acknowledged server snapshot is the merge base. The current record is the durable
/// outbox value, compared with that base. A deletion has no remaining workout row.
@Model
final class WorkoutBackupEntry {
    var name: String
    var localHealthID: UUID?
    // Stores from the 11/19 builds carry CloudKit history, and Core Data refuses property renames on them
    // even when opened with `.none`. The 12/3 dev-only `isDeleted` column is dropped and this one is added,
    // so markers reset to false.
    var hasDeletionMarker = false
    var serverDeleted = false
    var serverPayload: Data?
    var systemFields: Data?
    var attemptedPayload: Data?

    init(name: String, localHealthID: UUID? = nil) {
        self.name = name
        self.localHealthID = localHealthID
    }

    func base() throws -> WorkoutBackupPayload? {
        try serverPayload.map { try JSONDecoder().decode(WorkoutBackupPayload.self, from: $0) }
    }
}

struct WorkoutBackupChange {
    let name: String
    let payload: WorkoutBackupPayload?
    let systemFields: Data?
}
