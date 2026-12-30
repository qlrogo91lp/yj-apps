import Testing
@testable import WorkoutCore

struct WorkoutCollectionStateTests {
    @Test func failureBeforeCollectingMeansItNeverStarted() {
        #expect(WorkoutCollectionState.starting.failing() == .failedToStart)
    }

    @Test func failureWhileCollectingIsAnInterruption() {
        #expect(WorkoutCollectionState.collecting.failing() == .interrupted)
    }

    @Test(arguments: [WorkoutCollectionState.idle, .failedToStart, .interrupted])
    func lateFailureDoesNotChangeSettledState(_ state: WorkoutCollectionState) {
        #expect(state.failing() == state)
    }

    @Test @MainActor func serviceStartsIdle() {
        let service = WorkoutSessionService(configuration: WorkoutConfiguration(activityType: .tennis))
        #expect(service.collectionState == .idle)
    }

    @Test @MainActor func resetLiveMetricsClearsMeasuredValuesOnly() {
        let service = WorkoutSessionService(configuration: WorkoutConfiguration(activityType: .tennis))
        service.setLiveMetricsForTesting(heartRate: 140, calories: 100, basalCalories: 20, elapsedSeconds: 60)

        service.resetLiveMetrics()

        #expect(service.currentHeartRate == 0)
        #expect(service.currentCalories == 0)
        #expect(service.currentBasalCalories == 0)
        #expect(service.elapsedSeconds == 60)
    }
}
