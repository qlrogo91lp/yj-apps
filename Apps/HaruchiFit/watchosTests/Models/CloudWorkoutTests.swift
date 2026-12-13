import Foundation
@testable import HaruchiFit_Watch_App
import SwiftData
import Testing

@MainActor
struct CloudWorkoutTests {
    private func makeCloud() throws -> ModelContext {
        try ModelContext(WorkoutBackupStorage.open(cloud: false, inMemory: true))
    }

    @Test func writtenChangesReadBack() throws {
        let cloud = try makeCloud()
        try cloud.writeCloudWorkouts([.init(name: "app-v1-a", payload: .init(memo: "Legs")),
                                      .init(name: "hk-v2-b", payload: nil)])
        let changes = try cloud.cloudWorkoutChanges()
        #expect(changes.map(\.name) == ["app-v1-a", "hk-v2-b"])
        #expect(changes[0].payload?.memo == "Legs" && changes[1].payload == nil)
        try cloud.writeCloudWorkouts([.init(name: "app-v1-a", payload: .init(memo: "Back"))])
        #expect(try cloud.fetchCount(FetchDescriptor<CloudWorkout>()) == 2)
        #expect(try cloud.cloudWorkoutChanges().first?.payload?.memo == "Back")
    }

    @Test func duplicateRowsCollapseAndDeletionWins() throws {
        let cloud = try makeCloud()
        for memo in ["One", "Two"] {
            let row = CloudWorkout(key: "app-v1-a")
            row.payload = try JSONEncoder().encode(WorkoutBackupPayload(memo: memo))
            cloud.insert(row)
        }
        for marked in [false, true] {
            let row = CloudWorkout(key: "hk-v2-b")
            row.hasDeletionMarker = marked
            row.payload = marked ? nil : try JSONEncoder().encode(WorkoutBackupPayload(memo: "Late edit"))
            cloud.insert(row)
        }
        try cloud.save()
        let changes = try cloud.cloudWorkoutChanges()
        #expect(changes.map(\.name) == ["app-v1-a", "hk-v2-b"])
        #expect(changes[0].payload?.memo == "One\n\nTwo")
        #expect(changes[1].payload == nil)
        #expect(try cloud.fetchCount(FetchDescriptor<CloudWorkout>()) == 2)
    }

    /// 두 기기가 같은 두 행을 서로 다른 순서로 받아도 같은 행을 남긴다.
    @Test(arguments: [false, true])
    func duplicatesCollapseToTheSameRowOnEveryDevice(deleted: Bool) throws {
        let payload = try JSONEncoder().encode(WorkoutBackupPayload(memo: "Same"))
        var survivors: [String] = []
        for stamps in [["A", "B"], ["B", "A"]] {
            let cloud = try makeCloud()
            for stamp in stamps {
                let row = CloudWorkout(key: "app-v1-a")
                row.stamp = stamp
                row.hasDeletionMarker = deleted
                row.payload = deleted ? nil : payload
                cloud.insert(row)
                try cloud.save()
            }
            let changes = try cloud.cloudWorkoutChanges()
            #expect(changes.count == 1 && (changes.first?.payload == nil) == deleted)
            let rows = try cloud.fetch(FetchDescriptor<CloudWorkout>())
            #expect(rows.count == 1)
            survivors += rows.map(\.stamp)
        }
        #expect(survivors == ["A", "A"])
    }

    @Test func schemaIsCloudKitCompatible() {
        let entity = WorkoutBackupStorage.schema.entities
        #expect(entity.map(\.name) == ["CloudWorkout"])
        #expect(entity[0].relationships.isEmpty)
        #expect(entity[0].attributes.allSatisfy { $0.isOptional || $0.defaultValue != nil })
        #expect(entity[0].attributes.allSatisfy { !$0.isUnique })
    }
}
