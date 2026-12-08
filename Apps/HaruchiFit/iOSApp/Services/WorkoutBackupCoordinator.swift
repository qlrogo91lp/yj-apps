import CloudKit
import Combine
import Foundation
import SwiftData

@MainActor
final class WorkoutBackupCoordinator: ObservableObject {
    enum Status: Equatable {
        case waiting, checking(Int), uploading(confirmed: Int, total: Int), pending(Int), completed(Date), unavailable, otherAccount, failed(Int?)

        var isCompleted: Bool {
            if case .completed = self { return true }
            return false
        }
    }

    @Published private(set) var status: Status = .waiting
    @Published private(set) var isRunning = false
    private(set) var retryAfter: Date?
    private let context: ModelContext
    private let cloud = WorkoutBackupCloudStore()
    private var revision = 0

    init(context: ModelContext) {
        self.context = context
    }

    func localDidSave() -> Bool {
        if status.isCompleted { status = .waiting }
        return !isRunning
    }

    func accountDidChange() {
        revision += 1
        retryAfter = nil
        status = .waiting
    }

    func syncWhenActive(canApplyRemote: () -> Bool) async {
        guard !isRunning, canApplyRemote(), retryAfter.map({ $0 <= Date() }) ?? true else { return }
        status = .checking(0)
        isRunning = true
        retryAfter = nil
        defer { isRunning = false }
        let revision = revision

        do {
            let account = try await cloud.account()
            try checkCurrent(revision)
            let state = try context.bindWorkoutBackup(to: account)
            let identity = try await cloud.identity(for: account, existingKey: state.linkKey)
            try checkCurrent(revision)
            if state.linkKey == nil {
                state.linkKey = try cloud.linkKey(in: identity)
                try context.save()
            }

            try context.prepareWorkoutBackup(using: state)
            try await pull(state: state, revision: revision, canApplyRemote: canApplyRemote)
            // Check again after the initial pull: records may have been added while it ran.
            try context.prepareWorkoutBackup(using: state)
            guard canApplyRemote() else { throw CancellationError() }
            try context.consolidateWorkoutBackupDuplicates()
            let pending = try context.pendingWorkoutBackup()

            try await push(pending, identity: identity, account: account, revision: revision)

            let remaining = try context.pendingWorkoutBackup().count
            if remaining == 0 {
                let now = Date()
                state.lastCompleted = now
                try context.save()
                status = .completed(now)
            } else {
                status = .pending(remaining)
            }
        } catch {
            context.rollback()
            guard revision == self.revision else { return }
            finishWithFailure(error)
        }
    }

    private func push(_ pending: [WorkoutBackupChange], identity: CKRecord, account: String, revision: Int) async throws {
        var identity = identity
        guard !pending.isEmpty else { return }
        var confirmed = 0
        status = .uploading(confirmed: confirmed, total: pending.count)
        var offset = 0
        let batchSize = 20
        var count = batchSize
        var rejected: CKError?
        while offset < pending.count {
            try await cloud.verifyAccount(account)
            try checkCurrent(revision)
            let end = min(offset + count, pending.count)
            let batch = Array(pending[offset ..< end])
            try context.markWorkoutBackupAttempt(batch)
            do {
                let result = try await cloud.push(batch, fencingWith: identity)
                try await cloud.verifyAccount(account)
                try checkCurrent(revision)
                try context.acknowledgeWorkoutBackup(result.1)
                confirmed += result.1.count
                status = .uploading(confirmed: confirmed, total: pending.count)
                identity = result.0
            } catch let error as CKError where [.limitExceeded, .assetFileNotFound, .assetFileModified].contains(error.code) {
                // Isolate a rejected asset or oversized request and keep processing the other records.
                if batch.count > 1 {
                    count = batch.count / 2
                    continue
                }
                rejected = rejected ?? error
            }
            offset = end
            count = batchSize
        }
        if let rejected { throw rejected }
    }

    private func pull(state: WorkoutBackupState, revision: Int, canApplyRemote: () -> Bool) async throws {
        var checked = 0
        var more: Bool
        var token = state.pullToken.flatMap {
            try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: $0)
        }
        repeat {
            let page: WorkoutBackupCloudStore.Page
            do {
                page = try await cloud.pull(since: token)
            } catch let error as CKError where error.code == .changeTokenExpired && token != nil {
                checked = 0
                status = .checking(0)
                token = nil
                more = true
                continue
            }
            try await cloud.verifyAccount(state.account)
            try checkCurrent(revision)
            // Record detail can be opened while a network request is in flight.
            guard canApplyRemote() || page.changes.isEmpty else { throw CancellationError() }
            try context.applyWorkoutBackupPage(page.changes)
            let data = try NSKeyedArchiver.archivedData(withRootObject: page.token, requiringSecureCoding: true)
            state.pullToken = data
            try context.save()
            checked += page.changes.count
            status = .checking(checked)
            token = page.token
            more = page.moreComing
        } while more
    }

    private func checkCurrent(_ revision: Int) throws {
        try Task.checkCancellation()
        guard self.revision == revision else { throw CancellationError() }
    }

    private func finishWithFailure(_ error: Error) {
        switch error {
        case is CancellationError:
            status = .waiting
        case WorkoutBackupCloudStore.Failure.unavailable:
            status = .unavailable
        case WorkoutBackupCloudStore.Failure.accountChanged, WorkoutBackupState.OwnershipError.differentAccount:
            status = .otherAccount
        default:
            if let cloudError = error as? CKError, let seconds = cloudError.retryAfterSeconds {
                retryAfter = Date().addingTimeInterval(seconds)
            }
            let pending = try? context.pendingWorkoutBackup().count
            status = .failed(pending.flatMap { $0 > 0 ? $0 : nil })
        }
    }
}
