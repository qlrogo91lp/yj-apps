import CryptoKit
import Foundation
import SwiftData

extension ModelContext {
    func isWorkoutDeleted(names: Set<String>) throws -> Bool {
        guard !names.isEmpty else { return false }
        let names = Array(names)
        let query = FetchDescriptor<WorkoutBackupEntry>(predicate: #Predicate {
            $0.hasDeletionMarker && names.contains($0.name)
        })
        return try fetchCount(query) > 0
    }

    /// Normalizes earlier local rows before the first pull. Replaying this step keeps the same IDs.
    func prepareWorkoutBackup() throws {
        for record in try fetch(FetchDescriptor<WorkoutRecord>()) {
            if let uuid = record.healthKitUUID {
                let link = Self.healthBackupName(uuid)
                if record.backupLink != link { record.backupLink = link }
            } else if record.source != .healthKitImport, record.backupLink == nil {
                let id = record.appRecordID ?? UUID()
                record.appRecordID = id
                record.backupLink = Self.appBackupName(id)
            }
        }
        // The unreleased 12/3 builds keyed HealthKit workouts with an account HMAC. Those rows cannot be matched anymore.
        for entry in try fetch(FetchDescriptor<WorkoutBackupEntry>()) where entry.name.hasPrefix("hk-v1-") {
            delete(entry)
        }
        if hasChanges { try save() }
    }

    /// Local changes that differ from the last acknowledged base. With `present`, a key that has a base but no
    /// row in the backup store is also returned with its current content: the store was emptied (an iCloud
    /// sign-out or account change) and needs to be filled again.
    func pendingWorkoutBackup(missingFrom present: Set<String>? = nil) throws -> [WorkoutBackupChange] {
        let index = try WorkoutBackupIndex(context: self)
        let names = Set(index.records.keys).union(index.entries.keys)
        return try names.sorted().compactMap { name in
            let entry = index.entries[name]
            let hasBase = entry?.serverPayload != nil || entry?.serverDeleted == true
            let refill = hasBase && present.map { !$0.contains(name) } == true
            if entry?.hasDeletionMarker == true {
                return entry?.serverDeleted == true && !refill ? nil : WorkoutBackupChange(name: name, payload: nil)
            }
            let base = try entry?.base()
            guard let payload = try index.payload(for: name, keepingEmptyAnnotation: base != nil),
                  refill || payload != base else { return nil }
            return WorkoutBackupChange(name: name, payload: payload)
        }
    }

    /// Backup rows that differ from the acknowledged base, including keys this store has never seen.
    func unseenWorkoutBackup(in changes: [WorkoutBackupChange]) throws -> [WorkoutBackupChange] {
        let index = try WorkoutBackupIndex(context: self)
        return try changes.filter { change in
            guard let entry = index.entries[change.name] else { return true }
            guard let payload = change.payload else { return !entry.serverDeleted }
            if entry.serverDeleted { return true }
            return try entry.base() != payload
        }
    }

    /// Preserve each distinct original before collapsing legacy copies into one editable record.
    func consolidateWorkoutBackupDuplicates() throws {
        let index = try WorkoutBackupIndex(context: self)
        for (name, rows) in index.records where rows.count > 1 {
            if let payload = try index.payload(for: name, keepingEmptyAnnotation: true) {
                try install(payload, name: name, records: rows)
            }
        }
        if hasChanges { try save() }
    }

    func applyWorkoutBackupPage(_ changes: [WorkoutBackupChange]) throws {
        let index = try WorkoutBackupIndex(context: self)
        for change in changes {
            let name = change.name
            let entry = index.entry(for: name, in: self)
            let records = index.records[name] ?? []

            if let remote = change.payload {
                entry.serverDeleted = false
                if !entry.hasDeletionMarker {
                    let base = try entry.base()
                    let local = try index.payload(for: name, keepingEmptyAnnotation: base != nil)
                    let merged = local.map { WorkoutBackupPayload.merge(base: base, local: $0, remote: remote) } ?? remote
                    try install(merged, name: name, records: records)
                }
                entry.serverPayload = try JSONEncoder().encode(remote)
            } else {
                entry.hasDeletionMarker = true
                entry.serverDeleted = true
                entry.serverPayload = nil
                records.forEach(delete)
            }
        }
    }

    /// ACKs apply only to the transmitted snapshot. An edit made while the request was in-flight
    /// remains in the workout row and still differs from this base.
    func acknowledgeWorkoutBackup(_ changes: [WorkoutBackupChange]) throws {
        let index = try WorkoutBackupIndex(context: self)
        for change in changes {
            let entry = index.entry(for: change.name, in: self)
            let deleted = change.payload == nil
            let payload = try change.payload.map { try JSONEncoder().encode($0) }
            if entry.serverDeleted != deleted { entry.serverDeleted = deleted }
            if entry.serverPayload != payload { entry.serverPayload = payload }
        }
        if hasChanges { try save() }
    }

    /// Stable identifier for a manual record or a Watch message without a HealthKit UUID.
    nonisolated static func appBackupName(_ id: UUID) -> String {
        "app-v1-" + id.uuidString.lowercased()
    }

    /// Stable identifier for a HealthKit workout. The random UUID cannot be recovered from the hash,
    /// so no account key is needed.
    nonisolated static func healthBackupName(_ uuid: UUID) -> String {
        let digest = SHA256.hash(data: Data("HaruchiFit/health-link/v2/\(uuid.uuidString)".utf8))
        return "hk-v2-" + digest.map { String(format: "%02x", $0) }.joined()
    }

    func workoutBackupEntry(named name: String) throws -> WorkoutBackupEntry? {
        let query = FetchDescriptor<WorkoutBackupEntry>(predicate: #Predicate { $0.name == name })
        return try fetch(query).first
    }

    private func install(_ payload: WorkoutBackupPayload, name: String, records: [WorkoutRecord]) throws {
        let keeper: WorkoutRecord
        if let existing = records.max(by: WorkoutRecord.prefersLaterForAggregation) {
            keeper = existing
        } else {
            keeper = WorkoutRecord(startedAt: .distantPast, source: .healthKitImport)
            insert(keeper)
        }
        keeper.backupLink = name
        if name.hasPrefix("app-v1-") {
            keeper.appRecordID = UUID(uuidString: String(name.dropFirst("app-v1-".count)))
        }
        if keeper.memo != payload.memo { keeper.memo = payload.memo }
        if keeper.bodyPartsRaw != payload.bodyPartsRaw { keeper.bodyPartsRaw = payload.bodyPartsRaw }
        let alternates = try payload.alternateWorkouts.map { try JSONEncoder().encode($0) }
        if keeper.backupAlternates != alternates { keeper.backupAlternates = alternates }

        for other in records where other !== keeper {
            keeper.healthKitUUID = keeper.healthKitUUID ?? other.healthKitUUID
            keeper.activeCalories = keeper.activeCalories ?? other.activeCalories
            if keeper.reportedTotalCalories == nil, let total = other.reportedTotalCalories {
                keeper.totalCalories = total
                keeper.hasConfirmedHealthTotal = other.hasConfirmedHealthTotal
            }
            keeper.averageHeartRate = keeper.averageHeartRate ?? other.averageHeartRate
            delete(other)
        }

        payload.workout?.apply(to: keeper, in: self)
    }
}

@MainActor
private struct WorkoutBackupIndex {
    let records: [String: [WorkoutRecord]]
    let entries: [String: WorkoutBackupEntry]

    init(context: ModelContext) throws {
        records = try Dictionary(grouping: context.fetch(FetchDescriptor<WorkoutRecord>()).filter { $0.backupLink != nil },
                                 by: { $0.backupLink ?? "" })
        entries = try Dictionary(context.fetch(FetchDescriptor<WorkoutBackupEntry>()).map { ($0.name, $0) },
                                 uniquingKeysWith: { first, _ in first })
    }

    func entry(for name: String, in context: ModelContext) -> WorkoutBackupEntry {
        if let entry = entries[name] { return entry }
        let entry = WorkoutBackupEntry(name: name)
        context.insert(entry)
        return entry
    }

    func payload(for name: String, keepingEmptyAnnotation: Bool) throws -> WorkoutBackupPayload? {
        var combined: WorkoutBackupPayload?
        let rows = (records[name] ?? []).sorted { $0.persistentModelID < $1.persistentModelID }
        for record in rows {
            guard var payload = WorkoutBackupPayload(record: record, keepingEmptyAnnotation: keepingEmptyAnnotation) else { continue }
            payload.alternateWorkouts = try record.backupAlternates.map {
                try JSONDecoder().decode([WorkoutBackupPayload.Workout].self, from: $0)
            }
            combined = combined.map { WorkoutBackupPayload.merge(base: nil, local: $0, remote: payload) } ?? payload
        }
        return combined
    }
}
