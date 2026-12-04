import Foundation
import PersistenceCore
import SwiftData

extension Notification.Name {
    /// `MatchPersistenceService.upsert` 가 성공했다. `object` 는 저장한 서비스.
    /// 기록 탭이 이미 열린 뒤 도착한 워치 저장을 목록에 반영하는 신호다 — 화면은 서비스와 다른
    /// `ModelContext` 를 써서 저장을 스스로 알아채지 못한다.
    static let matchStoreDidChange = Notification.Name("matchStoreDidChange")
}

enum PersistenceError: Error {
    case notConfigured
    case saveFailed(Error)
}

/// 경기 저장 한 가지만 아는 좁은 인터페이스. ViewModel 이 싱글톤을 직접 붙잡지 않게 해서
/// 테스트가 저장 성공·실패를 주입한다 — 싱글톤을 고치면 병렬로 도는 다른 테스트와 간섭한다.
@MainActor
protocol MatchUpserting {
    func upsert(_ match: Match) throws
}

/// PersistenceCore 위의 앱 레이어. 코어는 도메인을 모르므로(제너릭 CRUD),
/// 테니스 규칙 — matchId 기준 중복 제거, startedAt 정렬 — 은 여기가 소유한다.
/// iOS 전용: Watch·Complication 타겟은 저장소를 쓰지 않는다.
@MainActor
final class MatchPersistenceService: MatchUpserting {
    static let shared = MatchPersistenceService()

    private var store: PersistenceService<Match>?
    private var health: ModelContext?

    /// 앱 코드는 `.shared`만 쓴다. 테스트는 자기 컨테이너에 묶인 인스턴스를 만든다 —
    /// 싱글턴을 갈아끼우면 병렬로 도는 다른 테스트가 해제된 컨텍스트를 건드린다.
    init() {}

    func configure(with context: ModelContext, health: ModelContext) {
        self.health = health
        store = PersistenceService(context: context)
    }

    func fetchAll() throws -> [Match] {
        guard let store else { return [] }
        return try hydrate(store.fetchAll(sortBy: [SortDescriptor(\.startedAt, order: .reverse)]))
    }

    /// 같은 경기의 기존 기록을 지우고 삽입한다 — 폰·워치 양쪽 저장 요청과 워치의 저장
    /// 재시도가 중복 레코드를 만들지 않게 하는 규칙. matchId가 없으면 그냥 삽입한다.
    /// workoutSessionId는 워크아웃 식별자라 키로 쓰면 같은 워크아웃의 다른 경기까지 지운다.
    func upsert(_ match: Match) throws {
        guard let store, let health else { throw PersistenceError.notConfigured }
        var stagedID: UUID?
        var replaced: [Match] = []
        do {
            if let mid = match.matchId {
                replaced = try store.fetch(matching: #Predicate<Match> { $0.matchId == mid }, sortBy: [])
            }
            // Stage metrics under the incoming score row's ID first. Until the score commit,
            // readers continue to resolve the previous row and its previous metrics.
            let previousKeys = replaced.map(\.id)
            let record = MatchHealthRecord(matchKey: match.id)
            try record.merge(match, previous: healthRecords(for: previousKeys).first)
            record.apply(to: match)
            if MatchHealthRecord.hasMetrics(match) {
                health.insert(record)
                try health.save()
                if !previousKeys.contains(match.id) { stagedID = match.id }
            }
            if let mid = match.matchId {
                try store.upsert(match, replacing: #Predicate<Match> { $0.matchId == mid })
            } else {
                try store.upsert(match)
            }
            try? removeHealth(for: previousKeys.filter { $0 != match.id })
        } catch {
            health.rollback()
            if let stagedID { try? removeHealth(for: [stagedID]) }
            throw PersistenceError.saveFailed(error)
        }
        NotificationCenter.default.post(name: .matchStoreDidChange, object: self)
    }

    /// SetRecord 는 deleteRule: .cascade 라 함께 지워진다.
    /// CloudKit 동기화라 다른 기기로 전파되고 되돌릴 수 없다 — 호출부가 확인을 받는다.
    ///
    /// 넘어온 인스턴스를 그대로 지우지 않고 **id 로 다시 찾아** 지운다. iOSApp 이 이 서비스에
    /// 별도 ModelContext 를 주는데 화면은 @Environment(\.modelContext) 를 쓰므로, 다른
    /// 컨텍스트의 모델을 그대로 넘기면 삭제가 저장소에 반영되지 않는다 (화면에서만 사라졌다가
    /// 재실행하면 되살아난다).
    func delete(_ match: Match) throws {
        guard let store else { throw PersistenceError.notConfigured }
        let id = match.id
        do {
            for owned in try store.fetch(matching: #Predicate<Match> { $0.id == id }, sortBy: []) {
                try store.delete(owned)
            }
            try removeHealth(for: [id])
        } catch {
            throw PersistenceError.saveFailed(error)
        }
    }

    func fetchByWorkoutSession(_ sessionId: UUID) throws -> [Match] {
        guard let store else { return [] }
        let id = sessionId
        return try hydrate(store.fetch(
            matching: #Predicate<Match> { $0.workoutSessionId == id },
            sortBy: [SortDescriptor(\.startedAt)]
        ))
    }

    func hydrate(_ matches: [Match]) throws -> [Match] {
        let byID = try Dictionary(grouping: healthRecords(for: matches.map(\.id)), by: \.matchKey)
        for match in matches {
            byID[match.id]?.first?.apply(to: match)
        }
        return matches
    }

    /// Re-check the score after asynchronous HealthKit reads (the user may have deleted it).
    func restore(id: UUID, from workout: UUID, metrics: TennisSegmentMetrics) throws {
        guard let store, let health,
              metrics.active != nil || metrics.total != nil || metrics.heart != nil,
              try !(store.fetch(matching: #Predicate<Match> { $0.id == id }, sortBy: [])).isEmpty else { return }
        let record = try healthRecords(for: [id]).first ?? MatchHealthRecord(matchKey: id)
        if record.restoredFrom != workout { record.restoredFrom = workout }
        if record.caloriesBurned == nil, let active = metrics.active { record.restoredActive = active }
        if record.totalCaloriesBurned == nil, let total = metrics.total { record.restoredTotal = total }
        if record.averageHeartRate == nil, let heart = metrics.heart { record.restoredHeart = heart }
        if record.modelContext == nil { health.insert(record) }
        guard health.hasChanges else { return }
        do { try health.save() } catch {
            health.rollback()
            throw error
        }
        NotificationCenter.default.post(name: .matchStoreDidChange, object: self)
    }

    private func healthRecords(for ids: [UUID]) throws -> [MatchHealthRecord] {
        guard !ids.isEmpty, let health else { return [] }
        return try health.fetch(FetchDescriptor(predicate: #Predicate<MatchHealthRecord> { ids.contains($0.matchKey) }))
    }

    private func removeHealth(for ids: [UUID]) throws {
        guard let health, !ids.isEmpty else { return }
        for record in try healthRecords(for: ids) {
            health.delete(record)
        }
        try health.save()
    }
}
