import Foundation
@testable import HaruchiFit_Watch_App
import SwiftData

/// A store left by the unreleased 12/3 development build: HealthKit workouts are linked with account-keyed
/// `hk-v1-` names whose ledger rows carry a server base, and a manual record is already acknowledged.
@MainActor
enum AccountKeyedStore {
    struct Fixture {
        let watchUUID: UUID
        let healthUUID: UUID
        let manualName: String
    }

    static func seed(in context: ModelContext) throws -> Fixture {
        let watchUUID = UUID()
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let watch = WorkoutRecord(healthKitUUID: watchUUID, startedAt: start, endedAt: start.addingTimeInterval(840),
                                  totalSeconds: 840, activeCalories: 140, totalCalories: 192, averageHeartRate: 142)
        context.insert(watch)
        watch.segments = [Segment(kind: .strength, startOffset: 0, durationSeconds: 600, position: 0),
                          Segment(kind: .cardio, startOffset: 600, durationSeconds: 240, position: 1)]
        watch.appRecordID = UUID()
        watch.backupLink = "hk-v1-abc"

        let healthUUID = UUID()
        let health = WorkoutRecord.make(from: ImportFixture.workout(uuid: healthUUID))
        health.memo = "Note"
        health.backupLink = "hk-v1-def"
        context.insert(health)

        let manualID = UUID()
        let manualName = ModelContext.appBackupName(manualID)
        let manual = WorkoutRecord(startedAt: start, endedAt: start.addingTimeInterval(600), totalSeconds: 600,
                                   memo: "Manual", source: .manual)
        context.insert(manual)
        manual.segments = [Segment(kind: .strength, startOffset: 0, durationSeconds: 600, position: 0)]
        manual.appRecordID = manualID
        manual.backupLink = manualName

        for name in ["hk-v1-abc", "hk-v1-def"] {
            let entry = WorkoutBackupEntry(name: name)
            entry.serverPayload = try JSONEncoder().encode(WorkoutBackupPayload(memo: "Uploaded by 12/3"))
            context.insert(entry)
        }
        let acknowledged = WorkoutBackupEntry(name: manualName)
        acknowledged.serverPayload = try JSONEncoder().encode(WorkoutBackupPayload(record: manual))
        context.insert(acknowledged)
        try context.save()
        return Fixture(watchUUID: watchUUID, healthUUID: healthUUID, manualName: manualName)
    }
}
