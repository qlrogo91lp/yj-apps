import Combine
import Foundation
import SwiftData

/// HealthKit reads and app-record backups run independently.
@MainActor
final class WorkoutSyncCoordinator: ObservableObject {
    @Published private(set) var isSyncing = false
    @Published var protectedRecordID: PersistentIdentifier?

    private let importer: HealthKitWorkoutImporter
    private let anchors: WorkoutQueryAnchorStore
    private let context: ModelContext
    private let alerts: AppAlertCenter

    init(importer: HealthKitWorkoutImporter = HealthKitWorkoutImporter(),
         anchors: WorkoutQueryAnchorStore? = nil,
         context: ModelContext,
         alerts: AppAlertCenter)
    {
        self.importer = importer
        self.anchors = anchors ?? WorkoutQueryAnchorStore()
        self.context = context
        self.alerts = alerts
    }

    func sync(fullHistory: Bool = false) async {
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }

        await importer.requestAuthorization()
        let batch = await importer.fetch(since: fullHistory ? nil : anchors.load())
        do {
            try context.applyImportedWorkouts(batch.workouts)
            // Advance the anchor only after the local batch commits.
            if let anchor = batch.anchor { anchors.save(anchor) }
            let protected = protectedRecordID.map { Set([$0]) } ?? []
            try context.removeDuplicateWorkouts(protecting: protected)
        } catch {
            context.rollback()
            print("[HaruchiFit] HealthKit 동기화 실패 — \(error)")
            alerts.report(.syncFailed)
        }
    }
}
