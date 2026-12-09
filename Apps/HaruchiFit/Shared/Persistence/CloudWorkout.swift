import Foundation
import SwiftData

/// The only model mirrored to iCloud (record type `CD_CloudWorkout`). One row per backup key.
///
/// CloudKit rules: every property has a default or is optional, nothing is unique, and there are no relationships.
/// Once deployed to Production the record type only accepts added properties, so the content stays in one
/// JSON column. `payload` encodes `WorkoutBackupPayload` only: no calories, heart rate or HealthKit UUID.
@Model
final class CloudWorkout {
    var key: String = ""
    var payload: Data?
    var hasDeletionMarker: Bool = false
    /// Set once by the device that creates the row and mirrored unchanged, so every device picks the same
    /// survivor when duplicate rows for one key collapse. Not a schema default: that could freeze into one constant.
    var stamp: String = ""

    init(key: String) {
        self.key = key
        stamp = UUID().uuidString
    }
}
