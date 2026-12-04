import Foundation
import SwiftData

extension WorkoutRecord {
    /// 외부 워크아웃을 레코드로 옮긴다. **세그먼트를 정확히 하나 만든다** — 매핑된 kind 로
    /// 전체 길이를 덮는다 (스펙 5절). 외부 워크아웃은 전환이 0 회인 세션이라 의미도 맞고,
    /// 잔디 집계가 워치 기록과 **같은 경로**로 읽게 된다.
    static func make(from workout: ImportedWorkout) -> WorkoutRecord {
        let record = WorkoutRecord(healthKitUUID: workout.uuid,
                                   startedAt: workout.startedAt,
                                   endedAt: workout.endedAt,
                                   totalSeconds: workout.totalSeconds,
                                   activeCalories: workout.activeCalories,
                                   totalCalories: workout.totalCalories,
                                   averageHeartRate: workout.averageHeartRate,
                                   source: .healthKitImport)
        if workout.totalCalories != nil { record.hasConfirmedHealthTotal = true }
        record.segments = [Segment(kind: workout.kind,
                                   startOffset: 0,
                                   durationSeconds: workout.totalSeconds)]
        return record
    }

    fileprivate func refresh(from workout: ImportedWorkout, link: String?) {
        if isHealthLinkPending {
            startedAt = workout.startedAt
            endedAt = workout.endedAt
            totalSeconds = workout.totalSeconds
            segments = [Segment(kind: workout.kind, startOffset: 0, durationSeconds: workout.totalSeconds)]
        }
        if healthKitUUID != workout.uuid { healthKitUUID = workout.uuid }
        if let link, backupLink != link { backupLink = link }
        if let active = workout.activeCalories, activeCalories != active { activeCalories = active }
        if let total = workout.totalCalories {
            if totalCalories != total { totalCalories = total }
            if hasConfirmedHealthTotal != true { hasConfirmedHealthTotal = true }
        }
        if let heart = workout.averageHeartRate, averageHeartRate != heart { averageHeartRate = heart }
    }
}

extension ModelContext {
    /// A HealthKit sample can fill a restored workout or an annotation waiting for its match.
    func applyImportedWorkouts(_ workouts: [ImportedWorkout]) throws {
        guard !workouts.isEmpty else { return }
        let state = try workoutBackupState()
        let existing = try fetch(FetchDescriptor<WorkoutRecord>())
        let byUUID = Dictionary(grouping: existing, by: \.healthKitUUID)
        let byLink = Dictionary(grouping: existing, by: \.backupLink)
        let tombstones = try fetch(FetchDescriptor<WorkoutBackupEntry>(predicate: #Predicate { $0.hasDeletionMarker }))
        let deletedIDs = Set(tombstones.compactMap(\.localHealthID))
        let deletedLinks = Set(tombstones.map(\.name))
        for workout in WorkoutImportPlanner.inserts(from: workouts, existing: deletedIDs) {
            let link = state?.healthLink(for: workout.uuid)
            guard link.map({ !deletedLinks.contains($0) }) ?? true else { continue }
            let matching = byUUID[workout.uuid] ?? link.flatMap { byLink[$0] } ?? []
            if matching.isEmpty {
                let record = WorkoutRecord.make(from: workout)
                record.backupLink = link
                insert(record)
            } else {
                for record in matching {
                    record.refresh(from: workout, link: link)
                }
            }
        }
        if hasChanges { try save() }
    }
}
