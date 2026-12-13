import Foundation
import SwiftData

/// Opens `backup.store`, the small store that CloudKit mirrors. The record store stays local (`.none`).
enum WorkoutBackupStorage {
    static var schema: Schema {
        Schema([CloudWorkout.self])
    }

    /// Next to the default record store.
    static var defaultURL: URL {
        ModelConfiguration().url.deletingLastPathComponent().appendingPathComponent("backup.store")
    }

    /// With `cloud`, opens the store with automatic mirroring. If that throws, the same file opens locally,
    /// so the app keeps working and nothing is written to a different location.
    static func open(url: URL? = nil, cloud: Bool, inMemory: Bool = false) throws -> ModelContainer {
        let schema = Self.schema
        if inMemory {
            // A fresh name per container: unnamed in-memory configurations share one store.
            let configuration = ModelConfiguration(UUID().uuidString, schema: schema, isStoredInMemoryOnly: true,
                                                   cloudKitDatabase: .none)
            return try ModelContainer(for: schema, configurations: configuration)
        }
        let url = url ?? defaultURL
        if cloud {
            do {
                let mirrored = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .automatic)
                return try ModelContainer(for: schema, configurations: mirrored)
            } catch {
                print("[HaruchiFit] 백업 저장소 미러링을 켜지 못해 로컬로 연다 — \(error)")
            }
        }
        let local = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: local)
    }
}
