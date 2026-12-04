import Foundation
import SwiftData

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
