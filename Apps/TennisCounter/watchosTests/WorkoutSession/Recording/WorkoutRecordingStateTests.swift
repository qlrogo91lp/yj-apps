import Foundation
@testable import TennisCounter_Watch_App
import Testing
import WorkoutCore

struct WorkoutRecordingStateTests {
    @Test(arguments: [WorkoutCollectionState.idle, .starting, .collecting, .failedToStart, .interrupted])
    func waitsUntilPermissionIsAnswered(_ collection: WorkoutCollectionState) {
        #expect(WorkoutRecordingState.resolve(isAuthorized: nil, collection: collection) == .preparing)
    }

    /// 권한이 없어서 난 실패를 "시작하지 못했어요"로 알리면 다시 시도해도 소용이 없다.
    @Test(arguments: [WorkoutCollectionState.idle, .starting, .collecting, .failedToStart, .interrupted])
    func permissionOffWinsOverAnyCollectionState(_ collection: WorkoutCollectionState) {
        #expect(WorkoutRecordingState.resolve(isAuthorized: false, collection: collection) == .permissionOff)
    }

    @Test(arguments: [
        (WorkoutCollectionState.idle, WorkoutRecordingState.preparing),
        (.starting, .preparing),
        (.collecting, .recording),
        (.failedToStart, .startFailed),
        (.interrupted, .interrupted),
    ])
    func authorizedFollowsCollection(collection: WorkoutCollectionState, expected: WorkoutRecordingState) {
        #expect(WorkoutRecordingState.resolve(isAuthorized: true, collection: collection) == expected)
    }

    @Test func offNoticeShowsOnceUntilItIsTurnedOnAgain() throws {
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        let store = RecordingOffNoticeStore(defaults: defaults)

        #expect(store.consume())
        #expect(!store.consume())
        store.reset()
        #expect(store.consume())
    }
}
