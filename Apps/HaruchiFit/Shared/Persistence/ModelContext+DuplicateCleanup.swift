import Foundation
import SwiftData

extension ModelContext {
    /// 이전 iCloud 미러링으로 남은 같은 `healthKitUUID` 기록을 정리하고 지운 수를 돌려준다.
    /// 수동 기록(`healthKitUUID == nil`)은 건드리지 않고, `protected` 가 낀 묶음은 통째로 건너뛴다.
    @discardableResult
    func removeDuplicateWorkouts(protecting protected: Set<PersistentIdentifier> = []) throws -> Int {
        let descriptor = FetchDescriptor<WorkoutRecord>(predicate: #Predicate { $0.healthKitUUID != nil })
        var groups: [UUID: [WorkoutRecord]] = [:]
        for record in try fetch(descriptor) {
            guard let uuid = record.healthKitUUID else { continue }
            groups[uuid, default: []].append(record)
        }
        var deleted = 0

        for group in groups.values where group.count > 1 {
            guard !group.contains(where: { protected.contains($0.persistentModelID) }),
                  !Self.hasConflictingOriginalSegments(group),
                  let keeper = group.max(by: WorkoutRecord.prefersLaterForAggregation) else { continue }
            let duplicates = group.filter { $0 !== keeper }
            Self.carryAnnotations(from: duplicates, to: keeper)
            for record in duplicates {
                delete(record)
                deleted += 1
            }
        }

        if deleted > 0 {
            do { try save() } catch {
                rollback()
                throw error
            }
        }
        return deleted
    }

    /// 앱 고유 구간이 서로 다르면 어느 쪽도 안전하게 버릴 수 없다.
    private static func hasConflictingOriginalSegments(_ records: [WorkoutRecord]) -> Bool {
        let originals = records.filter { $0.source != .healthKitImport }
        guard let first = originals.first else { return false }
        let reference = first.orderedSegments
        return originals.dropFirst().contains { record in
            !record.orderedSegments.elementsEqual(reference) {
                $0.kindRaw == $1.kindRaw && $0.startOffset == $1.startOffset && $0.durationSeconds == $1.durationSeconds
            }
        }
    }

    /// 같은 내용은 한 번만 남기고 서로 다른 메모와 부위는 빠짐없이 옮긴다.
    private static func carryAnnotations(from duplicates: [WorkoutRecord], to keeper: WorkoutRecord) {
        var memos: [String] = []
        if let memo = keeper.memo, !memo.isEmpty { memos.append(memo) }
        var bodyParts = keeper.bodyPartsRaw
        for record in duplicates {
            if let memo = record.memo, !memo.isEmpty, !memos.contains(memo) {
                memos.append(memo)
            }
            for part in record.bodyPartsRaw where !bodyParts.contains(part) {
                bodyParts.append(part)
            }
        }
        if !memos.isEmpty { keeper.memo = memos.joined(separator: "\n\n") }
        keeper.bodyPartsRaw = bodyParts
    }
}

extension WorkoutRecord {
    /// 서로 다른 원본 구간을 저장소에 남겨도 요약에서는 같은 운동을 한 번만 센다.
    static func recordsForAggregation(_ records: [WorkoutRecord]) -> [WorkoutRecord] {
        var result: [WorkoutRecord] = []
        var indices: [String: Int] = [:]
        for record in records where !record.isHealthLinkPending {
            let key = record.healthKitUUID?.uuidString ?? record.backupLink ?? record.appRecordID?.uuidString
            if let key, let index = indices[key] {
                if prefersLaterForAggregation(result[index], record) { result[index] = record }
            } else {
                if let key { indices[key] = result.count }
                result.append(record)
            }
        }
        return result
    }

    /// 워치 원본을 우선하고, 원본끼리는 구간이 더 많은 기록을 우선한다.
    static func prefersLaterForAggregation(_ lhs: WorkoutRecord, _ rhs: WorkoutRecord) -> Bool {
        let lhsOriginal = lhs.source != .healthKitImport
        let rhsOriginal = rhs.source != .healthKitImport
        if lhsOriginal != rhsOriginal { return !lhsOriginal }
        let lhsSegments = lhs.segments?.count ?? 0
        let rhsSegments = rhs.segments?.count ?? 0
        if lhsSegments != rhsSegments { return lhsSegments < rhsSegments }
        let lhsAnnotations = annotationScore(lhs)
        let rhsAnnotations = annotationScore(rhs)
        if lhsAnnotations != rhsAnnotations { return lhsAnnotations < rhsAnnotations }
        return lhs.persistentModelID < rhs.persistentModelID
    }

    private static func annotationScore(_ record: WorkoutRecord) -> Int {
        (record.memo?.isEmpty == false ? 1 : 0) + record.bodyPartsRaw.count
    }
}
