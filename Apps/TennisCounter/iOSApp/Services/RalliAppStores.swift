import SwiftData

@MainActor
final class RalliAppStores {
    static let shared = RalliAppStores()
    private var storage: RalliStorage?
    private var recorder: WorkoutSessionRecorder?
    private var saver: WatchMatchSaver?

    func open() throws -> RalliStorage {
        if let storage { return storage }
        let stores = try RalliStorage()
        let local = ModelContext(stores.health)
        local.autosaveEnabled = false
        MatchPersistenceService.shared.configure(with: ModelContext(stores.scores), health: local)
        SessionPersistenceService.shared.configure(with: local)
        recorder = WorkoutSessionRecorder()
        saver = WatchMatchSaver()
        storage = stores
        return stores
    }
}
