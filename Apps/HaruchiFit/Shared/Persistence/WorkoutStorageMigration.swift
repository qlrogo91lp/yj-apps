import Foundation
import SwiftData

/// Opens the default store.
///
/// This store may carry CloudKit history from the 11/19 builds, and Core Data refuses any rename in such a store
/// (NSCocoaErrorDomain 134110), even when it is opened with `cloudKitDatabase: .none`. Schema changes must be
/// additive only. Never use `originalName` (entity or property renames): the app would fail to open the store.
enum WorkoutStorageMigration {
    static var schema: Schema {
        Schema([WorkoutRecord.self, Segment.self, WorkoutBackupState.self, WorkoutBackupEntry.self])
    }

    /// Keep the default store location and all of its previous entity and column names.
    static func open(url: URL? = nil, inMemory: Bool = false) throws -> ModelContainer {
        let schema = Self.schema
        let configuration = if let url {
            ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        } else {
            ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory, cloudKitDatabase: .none)
        }
        return try ModelContainer(for: schema, configurations: configuration)
    }
}
