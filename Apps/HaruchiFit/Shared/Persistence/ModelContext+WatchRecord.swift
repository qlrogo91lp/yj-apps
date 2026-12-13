import Foundation
import SwiftData

extension ModelContext {
    /// WatchConnectivity can deliver a saved workout after either HealthKit or a backup restore.
    func saveWatchRecord(_ message: WorkoutRecordMessage) throws {
        let uuid = message.healthKitUUID
        let id = message.appRecordID
        let healthName = uuid.map(Self.healthBackupName)
        let appName = id.map(Self.appBackupName)
        let link = healthName ?? appName
        // A workout deleted under its app key can come back later with a HealthKit UUID.
        guard try !isWorkoutDeleted(names: Set([healthName, appName].compactMap(\.self))) else { return }

        let matching = FetchDescriptor<WorkoutRecord>(predicate: #Predicate {
            (uuid != nil && $0.healthKitUUID == uuid)
                || (link != nil && $0.backupLink == link)
                || (id != nil && $0.appRecordID == id)
        })
        let records = try fetch(matching)
        if let existing = Self.watchRecordToUpdate(in: records, with: message) {
            // Keep the same object for any open detail view. An incomplete legacy resend
            // cannot replace a restored timeline, and a different original remains available.
            if existing.source == .watch, existing.backupLink != nil, !message.segments.isEmpty {
                try mergeWatchTimeline(message, into: existing)
            } else {
                existing.updateWorkoutData(from: message, in: self)
            }
            existing.appRecordID = existing.appRecordID ?? id
            existing.backupLink = link ?? existing.backupLink
        } else {
            let record = WorkoutRecord(healthKitUUID: uuid,
                                       startedAt: message.startedAt,
                                       endedAt: message.endedAt,
                                       totalSeconds: message.totalSeconds,
                                       activeCalories: message.activeCalories,
                                       totalCalories: message.totalCalories,
                                       averageHeartRate: message.averageHeartRate,
                                       source: .watch)
            record.appRecordID = id ?? UUID()
            record.backupLink = uuid == nil ? record.appRecordID.map(Self.appBackupName) : link
            record.segments = message.segments.enumerated().map { index, segment in
                Segment(kind: segment.kind, startOffset: segment.startOffset, durationSeconds: segment.durationSeconds, position: index)
            }
            insert(record)
        }
        try save()
    }

    private func mergeWatchTimeline(_ message: WorkoutRecordMessage, into record: WorkoutRecord) throws {
        record.updateHealthMetrics(from: message)
        let current = WorkoutBackupPayload.Workout(record)
        let incoming = WorkoutBackupPayload.Workout(message)
        guard current != incoming else { return }
        let alternates = try record.backupAlternates.map {
            try JSONDecoder().decode([WorkoutBackupPayload.Workout].self, from: $0)
        }
        let merged = WorkoutBackupPayload.merge(base: nil, local: .init(workout: current, alternateWorkouts: alternates),
                                                remote: .init(workout: incoming))
        merged.workout?.apply(to: record, in: self)
        record.backupAlternates = try merged.alternateWorkouts.map { try JSONEncoder().encode($0) }
    }

    private static func watchRecordToUpdate(in records: [WorkoutRecord],
                                            with message: WorkoutRecordMessage) -> WorkoutRecord?
    {
        let originals = records.filter { $0.source == .watch }
        if originals.count == 1 { return originals.first }

        // Mirrored legacy copies can contain different originals. Update just the matching one.
        if !originals.isEmpty {
            if message.segments.isEmpty { return originals.first }
            return originals.first { record in
                record.orderedSegments.elementsEqual(message.segments) {
                    $0.kind == $1.kind && $0.startOffset == $1.startOffset && $0.durationSeconds == $1.durationSeconds
                }
            }
        }
        return records.first { $0.source == .healthKitImport }
    }
}
