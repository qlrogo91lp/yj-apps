import CoreData
import Foundation
import SwiftData

private enum ScoreSchema: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)
    static let models: [any PersistentModel.Type] = [Match.self, SetRecord.self]
}

private enum ScoreMigration: SchemaMigrationPlan {
    static let schemas: [any VersionedSchema.Type] = [RalliLegacySchema.self, ScoreSchema.self]
    static var stages: [MigrationStage] {
        [.custom(fromVersion: RalliLegacySchema.self, toVersion: ScoreSchema.self, willMigrate: { source in
            guard let url = source.container.configurations.first?.url else { throw CocoaError(.fileNoSuchFile) }
            let health = try RalliStorage.openHealth(beside: url)
            try LegacyHealthCopy.copy(from: source, to: health)
        }, didMigrate: nil)]
    }
}

struct RalliStorage {
    private(set) var upgradedExistingStore = false
    let scores: ModelContainer
    let health: ModelContainer

    init(scoreURL: URL = ModelConfiguration().url, cloud: Bool = true) throws {
        let schema = Schema(versionedSchema: ScoreSchema.self)
        let offline = ModelConfiguration(schema: schema, url: scoreURL, cloudKitDatabase: .none)
        // Complete migration before starting the CloudKit mirror. If copying fails, propagate the
        // error to the retry screen. Never open a replacement empty store at a different URL.
        if FileManager.default.fileExists(atPath: scoreURL.path) {
            let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(ofType: NSSQLiteStoreType, at: scoreURL)
            let versions = metadata[NSStoreModelVersionIdentifiersKey] as? [String]
            switch versions ?? [] {
            case ["2.0.0"]: break
            case ["1.0.0"], [""], []:
                // Users may skip releases. First use the old app's lightweight migration to
                // bring earlier unversioned schemas up to the frozen three-entity schema.
                try autoreleasepool {
                    let legacy = Schema(RalliLegacySchema.models)
                    let config = ModelConfiguration(schema: legacy, url: scoreURL, cloudKitDatabase: .none)
                    _ = try ModelContainer(for: legacy, configurations: config)
                }
                try autoreleasepool {
                    _ = try ModelContainer(for: schema, migrationPlan: ScoreMigration.self, configurations: offline)
                }
                upgradedExistingStore = true
            default:
                throw CocoaError(.persistentStoreIncompatibleVersionHash)
            }
        }
        health = try Self.openHealth(beside: scoreURL)
        let mirror = ModelConfiguration(schema: schema, url: scoreURL, cloudKitDatabase: .automatic)
        if cloud, let mirrored = try? ModelContainer(for: schema, configurations: mirror) {
            scores = mirrored
        } else {
            scores = try ModelContainer(for: schema, configurations: offline)
        }
    }

    fileprivate static func openHealth(beside scoreURL: URL) throws -> ModelContainer {
        var folder = scoreURL.deletingLastPathComponent().appending(path: "Health", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        let schema = Schema([MatchHealthRecord.self, WorkoutSessionRecord.self, HiddenTennisWorkout.self])
        let config = ModelConfiguration(schema: schema, url: folder.appending(path: "metrics.store"), cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: config)
    }
}
