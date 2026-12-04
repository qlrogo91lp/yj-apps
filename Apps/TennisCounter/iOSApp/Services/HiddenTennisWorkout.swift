import Foundation
import SwiftData

/// A user-deleted session stays hidden if HealthKit retains the workout (e.g. another app owns it).
@Model
final class HiddenTennisWorkout {
    @Attribute(.unique) var uuid: UUID

    init(uuid: UUID) {
        self.uuid = uuid
    }
}
