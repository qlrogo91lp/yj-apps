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

    init(key: String) {
        self.key = key
    }
}
