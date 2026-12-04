import Foundation
import SwiftData

extension ModelContext {
    func workoutBackupState() throws -> WorkoutBackupState? {
        var request = FetchDescriptor<WorkoutBackupState>()
        request.fetchLimit = 1
        return try fetch(request).first
    }

    func bindWorkoutBackup(to account: String) throws -> WorkoutBackupState {
        if let state = try workoutBackupState() {
            guard state.account == account else { throw WorkoutBackupState.OwnershipError.differentAccount }
            return state
        }
        let state = WorkoutBackupState(account: account)
        insert(state)
        try save()
        return state
    }

    func isWorkoutDeleted(healthID: UUID?, link: String?) throws -> Bool {
        guard healthID != nil || link != nil else { return false }
        let name = link ?? ""
        let query = FetchDescriptor<WorkoutBackupEntry>(predicate: #Predicate {
            $0.hasDeletionMarker && ((healthID != nil && $0.localHealthID == healthID) || $0.name == name)
        })
        return try fetchCount(query) > 0
    }

    /// Normalizes earlier local rows before the first pull. Replaying this step keeps the same IDs.
    func prepareWorkoutBackup(using state: WorkoutBackupState) throws {
        for record in try fetch(FetchDescriptor<WorkoutRecord>()) {
            if let uuid = record.healthKitUUID {
                let link = state.healthLink(for: uuid)
                if record.backupLink != link { record.backupLink = link }
            } else if record.source != .healthKitImport, record.backupLink == nil {
                let id = record.appRecordID ?? UUID()
                record.appRecordID = id
                record.backupLink = Self.appBackupName(id)
            }
        }
        for entry in try fetch(FetchDescriptor<WorkoutBackupEntry>()) {
            if let uuid = entry.localHealthID, let name = state.healthLink(for: uuid), entry.name != name {
                entry.name = name
            }
        }
        if hasChanges { try save() }
    }

    func pendingWorkoutBackup() throws -> [WorkoutBackupChange] {
        let index = try WorkoutBackupIndex(context: self)
        let names = Set(index.records.keys).union(index.entries.keys)
        return try names.sorted().compactMap { name in
            let entry = index.entries[name]
            if entry?.hasDeletionMarker == true {
                return entry?.serverDeleted == true ? nil : WorkoutBackupChange(name: name, payload: nil,
                                                                                systemFields: entry?.systemFields)
            }
            let base = try entry?.base()
            guard let payload = try index.payload(for: name, keepingEmptyAnnotation: base != nil || entry?.attemptedPayload != nil),
                  payload != base else { return nil }
            return WorkoutBackupChange(name: name, payload: payload, systemFields: entry?.systemFields)
        }
    }

    func markWorkoutBackupAttempt(_ changes: [WorkoutBackupChange]) throws {
        let index = try WorkoutBackupIndex(context: self)
        for change in changes {
            let entry = index.entry(for: change.name, in: self)
            entry.attemptedPayload = try change.payload.map { try JSONEncoder().encode($0) }
        }
        try save()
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
            entry.systemFields = change.systemFields

            if let remote = change.payload {
                entry.serverDeleted = false
                if !entry.hasDeletionMarker {
                    let attempted = try entry.attemptedPayload.map { try JSONDecoder().decode(WorkoutBackupPayload.self, from: $0) }
                    let base = try entry.base()
                    let local = try index.payload(for: name, keepingEmptyAnnotation: base != nil || attempted != nil)
                    let merged = local.map {
                        WorkoutBackupPayload.merge(base: remote == attempted ? attempted : base, local: $0, remote: remote)
                    } ?? remote
                    try install(merged, name: name, records: records)
                }
                entry.serverPayload = try JSONEncoder().encode(remote)
            } else {
                entry.hasDeletionMarker = true
                entry.serverDeleted = true
                entry.serverPayload = nil
                records.forEach(delete)
            }
            entry.attemptedPayload = nil
        }
    }

    /// ACKs apply only to the transmitted snapshot. An edit made while the request was in-flight
    /// remains in the workout row and still differs from this base.
    func acknowledgeWorkoutBackup(_ changes: [WorkoutBackupChange]) throws {
        let index = try WorkoutBackupIndex(context: self)
        for change in changes {
            let entry = index.entry(for: change.name, in: self)
            entry.serverDeleted = change.payload == nil
            entry.systemFields = change.systemFields
            entry.serverPayload = try change.payload.map { try JSONEncoder().encode($0) }
            entry.attemptedPayload = nil
        }
        try save()
    }

    /// Stable identifier for a manual record or a Watch message without a HealthKit UUID.
    nonisolated static func appBackupName(_ id: UUID) -> String {
        "app-v1-" + id.uuidString.lowercased()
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
