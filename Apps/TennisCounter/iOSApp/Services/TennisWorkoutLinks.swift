import Foundation

enum TennisWorkoutLinks {
    /// Only a Ralli-authored workout can inherit a score group by time. Require uniqueness in
    /// both directions, and keep known HealthKit links ahead of any interval-based inference.
    static func resolve(_ workouts: [TennisWorkout], matches: [Match], records: [WorkoutSessionRecord]) -> [UUID: UUID] {
        var links: [UUID: UUID] = [:]
        var claimed = Set<UUID>()
        let returned = Set(workouts.map(\.uuid))
        for record in records {
            guard let uuid = record.healthKitUUID, let sid = record.workoutSessionId, uuid != sid else { continue }
            if record.isHealthKitImport, returned.contains(uuid) { continue }
            links[uuid] = sid
            claimed.insert(sid)
        }
        let groups = Dictionary(grouping: matches.compactMap { match in match.workoutSessionId.map { ($0, match) } }, by: { $0.0 })
        var candidates: [UUID: [UUID]] = [:]
        for workout in workouts where workout.fromRalli && links[workout.uuid] == nil {
            let exactTimes = records.compactMap { record -> UUID? in
                guard !record.isHealthKitImport, record.healthKitUUID == nil, let end = record.endedAt,
                      abs(record.startedAt.timeIntervalSince(workout.start)) < 1,
                      abs(end.timeIntervalSince(workout.end)) < 1 else { return nil }
                return record.workoutSessionId
            }
            let contained = groups.compactMap { sid, group -> UUID? in
                guard !claimed.contains(sid), group.allSatisfy({ _, match in
                    guard let end = match.endedAt else { return false }
                    return match.startedAt >= workout.start && end >= match.startedAt && end <= workout.end
                }) else { return nil }
                return sid
            }
            candidates[workout.uuid] = Array(Set(exactTimes + contained).subtracting(claimed))
        }
        let owners = Dictionary(grouping: candidates.values.flatMap(\.self), by: { $0 })
        for (uuid, ids) in candidates where ids.count == 1 {
            if let sid = ids.first, owners[sid]?.count == 1 { links[uuid] = sid }
        }
        return links
    }
}
