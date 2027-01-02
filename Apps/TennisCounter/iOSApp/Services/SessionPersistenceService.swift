import Foundation
import SwiftData

/// 세션 레코드 CRUD. 중복 제거 키는 `workoutSessionId` 다 —
/// 경기와 달리 워크아웃 하나에 레코드도 하나라서 키가 겹치지 않는다.
final class SessionPersistenceService {
    static let shared = SessionPersistenceService()

    private var context: ModelContext?

    func configure(with context: ModelContext) {
        self.context = context
    }

    func fetchAll() throws -> [WorkoutSessionRecord] {
        guard let context else { return [] }
        return try context.fetch(FetchDescriptor<WorkoutSessionRecord>())
    }

    func fetchLatestEnded() throws -> WorkoutSessionRecord? {
        guard let context else { throw PersistenceError.notConfigured }
        var descriptor = FetchDescriptor<WorkoutSessionRecord>(
            predicate: #Predicate { $0.endedAt != nil },
            sortBy: [SortDescriptor(\.endedAt, order: .reverse), SortDescriptor(\.startedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    /// - Parameter merged: 이 레코드가 값을 이미 합친 앞 구간들. 따로 보이지 않게 숨긴다.
    ///   한 번에 저장해야 앞 구간만 사라지고 합친 레코드는 없는 상태가 남지 않는다.
    func upsert(_ record: WorkoutSessionRecord, hiding merged: [UUID] = []) throws {
        guard let context else { throw PersistenceError.notConfigured }
        do {
            try hide(merged, mergedInto: record.workoutSessionId, in: context)
            let byID = try fetchAll().filter { old in
                (record.workoutSessionId != nil && old.workoutSessionId == record.workoutSessionId)
                    || (record.healthKitUUID != nil && old.healthKitUUID == record.healthKitUUID)
            }
            if let uuid = record.healthKitUUID, try isHidden(uuid) {
                if context.hasChanges { try context.save() }
                return
            }
            for old in byID {
                record.healthKitUUID = record.healthKitUUID ?? old.healthKitUUID
                record.elapsedSeconds = record.elapsedSeconds ?? old.elapsedSeconds
                record.endedAt = record.endedAt ?? old.endedAt
                record.activeCalories = record.activeCalories ?? old.activeCalories
                record.totalCalories = record.totalCalories ?? old.totalCalories
                record.averageHeartRate = record.averageHeartRate ?? old.averageHeartRate
                context.delete(old)
            }
            context.insert(record)
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        NotificationCenter.default.post(name: .matchStoreDidChange, object: self)
    }

    func importWorkouts(_ workouts: [TennisWorkout], matches: [Match]) throws {
        guard let context else { throw PersistenceError.notConfigured }
        guard !workouts.isEmpty else { return }
        let existing = try fetchAll()
        let hidden = try Set(context.fetch(FetchDescriptor<HiddenTennisWorkout>()).map(\.uuid))
        let visible = workouts.filter { !hidden.contains($0.uuid) }
        let links = TennisWorkoutLinks.resolve(visible, matches: matches, records: existing)
        var byUUID = Dictionary(grouping: existing, by: \.healthKitUUID)
        let bySession = Dictionary(grouping: existing, by: \.workoutSessionId)
        try removeUnlinkedSamples(in: context, matches: matches, links: links, visible: Set(visible.map(\.uuid)))
        for workout in visible {
            let sid = links[workout.uuid] ?? workout.uuid
            let linked = bySession[sid]?.first { record in
                !record.isHealthKitImport && (record.healthKitUUID == nil || record.healthKitUUID == workout.uuid)
            }
            let copies = byUUID[workout.uuid] ?? []
            let record = linked ?? copies.first ?? WorkoutSessionRecord()
            if record.modelContext == nil {
                record.isHealthKitImport = true
                record.startedAt = workout.start
                context.insert(record)
            }
            for duplicate in copies where duplicate !== record {
                record.activeCalories = record.activeCalories ?? duplicate.activeCalories
                record.totalCalories = record.totalCalories ?? duplicate.totalCalories
                record.averageHeartRate = record.averageHeartRate ?? duplicate.averageHeartRate
                context.delete(duplicate)
            }
            record.fillMissing(from: workout, sessionID: sid)
            byUUID[workout.uuid] = [record]
        }
        guard context.hasChanges else { return }
        do { try context.save() } catch {
            context.rollback()
            throw error
        }
        NotificationCenter.default.post(name: .matchStoreDidChange, object: self)
    }

    private func removeUnlinkedSamples(in context: ModelContext, matches: [Match], links: [UUID: UUID], visible: Set<UUID>) throws {
        let byID = Dictionary(grouping: matches, by: \.id)
        let restored = try context.fetch(FetchDescriptor<MatchHealthRecord>(predicate: #Predicate { $0.restoredFrom != nil }))
        for record in restored {
            guard let uuid = record.restoredFrom, visible.contains(uuid), let match = byID[record.matchKey]?.first,
                  match.workoutSessionId != (links[uuid] ?? uuid) else { continue }
            record.restoredActive = nil
            record.restoredTotal = nil
            record.restoredHeart = nil
            record.restoredFrom = nil
        }
    }

    /// 이어 붙인 세션 레코드가 이미 값을 담은 건강 앱 운동을 따로 보이지 않게 한다. 저장은 부르는 쪽이 한다.
    /// 종료 메시지보다 건강 앱 동기화가 빨랐다면 이미 가져온 레코드도 지운다.
    private func hide(_ uuids: [UUID], mergedInto sessionID: UUID?, in context: ModelContext) throws {
        guard !uuids.isEmpty else { return }
        for record in try fetchAll() where record.isHealthKitImport && record.healthKitUUID.map(uuids.contains) == true {
            context.delete(record)
        }
        for uuid in uuids where try !isHidden(uuid) {
            context.insert(HiddenTennisWorkout(uuid: uuid, mergedInto: sessionID))
        }
    }

    /// 이 세션에 합쳐져 따로 보이지 않는 건강 앱 운동.
    func mergedWorkouts(into sessionID: UUID) throws -> [UUID] {
        guard let context else { return [] }
        return try context.fetch(FetchDescriptor<HiddenTennisWorkout>(predicate: #Predicate { $0.mergedInto == sessionID })).map(\.uuid)
    }

    private func isHidden(_ uuid: UUID) throws -> Bool {
        guard let context else { throw PersistenceError.notConfigured }
        return try context.fetchCount(FetchDescriptor<HiddenTennisWorkout>(predicate: #Predicate { $0.uuid == uuid })) > 0
    }

    func delete(sessionId: UUID) throws {
        guard let context else { throw PersistenceError.notConfigured }
        let matching = try context.fetch(
            FetchDescriptor<WorkoutSessionRecord>(
                predicate: #Predicate { $0.workoutSessionId == sessionId }
            )
        )
        do {
            for record in matching {
                if let uuid = record.healthKitUUID { context.insert(HiddenTennisWorkout(uuid: uuid)) }
                context.delete(record)
            }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }
}

private extension WorkoutSessionRecord {
    func fillMissing(from workout: TennisWorkout, sessionID sid: UUID) {
        if workoutSessionId != sid { workoutSessionId = sid }
        if healthKitUUID == nil { healthKitUUID = workout.uuid }
        if endedAt == nil { endedAt = workout.end }
        if elapsedSeconds == nil { elapsedSeconds = workout.duration }
        if activeCalories == nil, let value = workout.activeCalories { activeCalories = value }
        if totalCalories == nil, let value = workout.totalCalories { totalCalories = value }
        if averageHeartRate == nil, let value = workout.heartRate { averageHeartRate = value }
    }
}
