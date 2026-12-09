import Foundation
import SwiftData

extension ModelContext {
    /// One change per key, sorted by name. A deletion marker reads as `payload == nil`.
    ///
    /// CloudKit has no unique constraint, so two devices can create rows with the same key (for example
    /// right after a reinstall). Those collapse here: any deletion marker wins, otherwise the payloads merge
    /// without a base in a byte order every device agrees on. The row with the smallest `stamp` survives, so two
    /// devices never delete each other's survivor. Saves only when something collapsed.
    func cloudWorkoutChanges() throws -> [WorkoutBackupChange] {
        let rows = try fetch(FetchDescriptor<CloudWorkout>())
            .filter { !$0.key.isEmpty && ($0.hasDeletionMarker || $0.payload != nil) }
        let groups = Dictionary(grouping: rows, by: \.key)
        let decoder = JSONDecoder()
        let encoder = Self.cloudWorkoutEncoder
        var changes: [WorkoutBackupChange] = []
        for key in groups.keys.sorted() {
            let group = groups[key] ?? []
            if let marker = Self.survivor(of: group.filter(\.hasDeletionMarker)) {
                for other in group where other !== marker {
                    delete(other)
                }
                if marker.payload != nil { marker.payload = nil }
                changes.append(WorkoutBackupChange(name: key, payload: nil))
                continue
            }
            let decoded = try group.map { row in
                let payload = try decoder.decode(WorkoutBackupPayload.self, from: row.payload ?? Data())
                return try (row: row, payload: payload, bytes: encoder.encode(payload))
            }.sorted { $0.bytes.lexicographicallyPrecedes($1.bytes) }
            guard let first = decoded.first, let keeper = Self.survivor(of: group) else { continue }
            let merged = decoded.dropFirst().reduce(first.payload) {
                WorkoutBackupPayload.merge(base: nil, local: $0, remote: $1.payload)
            }
            if group.count > 1 {
                let data = try encoder.encode(merged)
                if keeper.payload != data { keeper.payload = data }
                for other in group where other !== keeper {
                    delete(other)
                }
            }
            changes.append(WorkoutBackupChange(name: key, payload: merged))
        }
        if hasChanges { try save() }
        return changes
    }

    /// Updates the row for each key, or inserts one. `payload == nil` leaves a deletion marker.
    /// Unchanged rows stay untouched, so a write that changes nothing does not save.
    func writeCloudWorkouts(_ changes: [WorkoutBackupChange]) throws {
        guard !changes.isEmpty else { return }
        var rows = try Dictionary(fetch(FetchDescriptor<CloudWorkout>()).map { ($0.key, $0) },
                                  uniquingKeysWith: { Self.survivor(of: [$0, $1]) ?? $0 })
        let encoder = Self.cloudWorkoutEncoder
        for change in changes {
            let row: CloudWorkout
            if let existing = rows[change.name] {
                row = existing
            } else {
                row = CloudWorkout(key: change.name)
                insert(row)
                rows[change.name] = row
            }
            if let payload = change.payload {
                let data = try encoder.encode(payload)
                if row.payload != data { row.payload = data }
                if row.hasDeletionMarker { row.hasDeletionMarker = false }
            } else {
                if !row.hasDeletionMarker { row.hasDeletionMarker = true }
                if row.payload != nil { row.payload = nil }
            }
        }
        if hasChanges { try save() }
    }

    /// The row every device keeps among rows with the same key: the smallest `stamp`.
    private static func survivor(of rows: [CloudWorkout]) -> CloudWorkout? {
        rows.min { $0.stamp < $1.stamp }
    }

    private static var cloudWorkoutEncoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }
}
