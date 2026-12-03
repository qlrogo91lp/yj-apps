import HealthKit
import SwiftData

@MainActor
enum TennisWorkoutSync {
    static func refresh() async throws {
        let reader = TennisHealthKitReader()
        let workouts = try await reader.workouts()
        try Task.checkCancellation()
        let samples = workouts.map(TennisHealthKitReader.tennisWorkout)
        let sessions = SessionPersistenceService.shared
        let matches = try MatchPersistenceService.shared.fetchAll()
        try sessions.importWorkouts(samples, matches: matches)
        let records = try sessions.fetchAll()
        let linked = Dictionary(grouping: records.compactMap { record in
            record.healthKitUUID.flatMap { uuid in record.workoutSessionId.map { (uuid, $0) } }
        }, by: { $0.0 })
        let groups = try Dictionary(grouping: MatchPersistenceService.shared.hydrate(matches), by: \.workoutSessionId)
        struct Segment {
            let workout: HKWorkout
            let id: UUID
            let start: Date
            let end: Date
            let energy: Bool
            let heart: Bool
        }
        var segments: [Segment] = []
        for workout in workouts {
            guard let sid = linked[workout.uuid]?.first?.1, let group = groups[sid] else { continue }
            for match in group {
                guard let end = match.endedAt, match.startedAt >= workout.startDate, end <= workout.endDate,
                      end > match.startedAt else { continue }
                let needsEnergy = match.caloriesBurned == nil || match.totalCaloriesBurned == nil
                let needsHeart = match.averageHeartRate == nil
                guard needsEnergy || needsHeart else { continue }
                segments.append(Segment(workout: workout, id: match.id, start: match.startedAt, end: end, energy: needsEnergy, heart: needsHeart))
            }
        }
        for segment in segments {
            try Task.checkCancellation()
            let metrics = await reader.segment(
                in: segment.workout,
                from: segment.start,
                to: segment.end,
                energy: segment.energy,
                heart: segment.heart
            )
            try Task.checkCancellation()
            try MatchPersistenceService.shared.restore(id: segment.id, from: segment.workout.uuid, metrics: metrics)
        }
    }
}

struct TennisSegmentMetrics {
    let active: Double?
    let total: Double?
    let heart: Double?
}

extension TennisHealthKitReader {
    func segment(in workout: HKWorkout, from start: Date, to end: Date, energy: Bool, heart: Bool) async -> TennisSegmentMetrics {
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(from: workout),
            HKQuery.predicateForSamples(withStart: start, end: end, options: [.strictStartDate, .strictEndDate]),
        ])
        func statistic(_ type: HKQuantityTypeIdentifier, options: HKStatisticsOptions) async -> HKStatistics? {
            let type = HKQuantityType(type)
            guard workout.statistics(for: type) != nil else { return nil }
            let descriptor = HKStatisticsQueryDescriptor(predicate: .quantitySample(type: type, predicate: predicate), options: options)
            return try? await descriptor.result(for: store)
        }
        let active = await energy ? statistic(.activeEnergyBurned, options: .cumulativeSum)?.sumQuantity()?.doubleValue(for: .kilocalorie()) : nil
        let basal = await energy ? statistic(.basalEnergyBurned, options: .cumulativeSum)?.sumQuantity()?.doubleValue(for: .kilocalorie()) : nil
        let rate = await heart ? statistic(.heartRate, options: .discreteAverage)?.averageQuantity() : nil
        return TennisSegmentMetrics(active: active, total: active.flatMap { a in basal.map { a + $0 } },
                                    heart: rate?.doubleValue(for: .count().unitDivided(by: .minute())))
    }
}
