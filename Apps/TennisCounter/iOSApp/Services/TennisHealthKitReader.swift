import HealthKit

struct TennisWorkout {
    let uuid: UUID
    let start: Date
    let end: Date
    let duration: Int
    let activeCalories: Double?
    let totalCalories: Double?
    let heartRate: Double?
    let fromRalli: Bool
}

struct TennisHealthKitReader {
    let store = HKHealthStore()

    func requestAccess() async throws -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }
        try await store.requestAuthorization(toShare: [], read: [
            .workoutType(), HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.basalEnergyBurned), HKQuantityType(.heartRate),
        ])
        return true
    }

    func workouts() async throws -> [HKWorkout] {
        guard HKHealthStore.isHealthDataAvailable() else { return [] }
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForWorkouts(with: .tennis),
            HKQuery.predicateForSamples(withStart: store.earliestPermittedSampleDate(), end: nil),
        ])
        let query = HKSampleQueryDescriptor(predicates: [.workout(predicate)], sortDescriptors: [SortDescriptor(\.startDate)])
        return try await query.result(for: store)
    }

    static func tennisWorkout(_ workout: HKWorkout) -> TennisWorkout {
        let active = workout.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())
        let basal = workout.statistics(for: HKQuantityType(.basalEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())
        let hr = workout.statistics(for: HKQuantityType(.heartRate))?.averageQuantity()?.doubleValue(for: .count().unitDivided(by: .minute()))
        let bundle = workout.sourceRevision.source.bundleIdentifier
        return TennisWorkout(uuid: workout.uuid, start: workout.startDate, end: workout.endDate,
                             duration: Int(workout.duration.rounded()), activeCalories: active,
                             totalCalories: active.flatMap { a in basal.map { a + $0 } }, heartRate: hr,
                             fromRalli: bundle == "com.yj.TennisCounter" || bundle == "com.yj.TennisCounter.watchkitapp")
    }
}
