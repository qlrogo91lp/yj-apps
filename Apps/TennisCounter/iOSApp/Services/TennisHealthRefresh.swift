import SwiftData
import SwiftUI

/// A score mirror import can arrive after the HealthKit read on a fresh installation.
struct TennisHealthRefresh: ViewModifier {
    @Environment(\.scenePhase) private var phase
    @AppStorage("tennisHealthImportRequested") private var requested = false
    @Query(sort: \Match.startedAt) private var matches: [Match]

    private struct ScoreInterval: Equatable {
        let id: UUID
        let session: UUID?
        let start: Date
        let end: Date?
    }

    func body(content: Content) -> some View {
        let intervals = matches.map { ScoreInterval(id: $0.id, session: $0.workoutSessionId, start: $0.startedAt, end: $0.endedAt) }
        content.task(id: requested && phase == .active ? intervals : nil) {
            guard requested, phase == .active else { return }
            // An empty/denied/locked query never deletes local scores. Retry on next activation.
            try? await TennisWorkoutSync.refresh()
        }
    }
}
