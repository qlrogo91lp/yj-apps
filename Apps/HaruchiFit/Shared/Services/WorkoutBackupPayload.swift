import Foundation
import SwiftData

/// The only encodable representation of a workout sent to the backup zone.
nonisolated struct WorkoutBackupPayload: Codable, Equatable {
    enum Source: String, Codable {
        case manual, watch
    }

    struct Interval: Codable, Equatable {
        let kindRaw: String
        let startOffset: Int
        let durationSeconds: Int

        @MainActor init(_ segment: Segment) {
            kindRaw = segment.kindRaw
            startOffset = segment.startOffset
            durationSeconds = segment.durationSeconds
        }

        @MainActor init(_ segment: WorkoutRecordMessage.SegmentPayload) {
            kindRaw = segment.kind.rawValue
            startOffset = segment.startOffset
            durationSeconds = segment.durationSeconds
        }

        @MainActor func makeSegment(at position: Int) -> Segment {
            let segment = Segment(kind: SegmentKind(rawValue: kindRaw) ?? .strength,
                                  startOffset: startOffset, durationSeconds: durationSeconds, position: position)
            segment.kindRaw = kindRaw
            return segment
        }
    }

    struct Workout: Codable, Equatable {
        let source: Source
        let startedAt: Date
        let endedAt: Date?
        let totalSeconds: Int
        let segments: [Interval]

        @MainActor init(_ record: WorkoutRecord) {
            source = record.source == .manual ? .manual : .watch
            startedAt = record.startedAt
            endedAt = record.endedAt
            totalSeconds = record.totalSeconds
            segments = record.orderedSegments.map(Interval.init)
        }

        @MainActor init(_ message: WorkoutRecordMessage) {
            source = .watch
            startedAt = message.startedAt
            endedAt = message.endedAt
            totalSeconds = message.totalSeconds
            segments = message.segments.map(Interval.init)
        }

        @MainActor func apply(to record: WorkoutRecord, in context: ModelContext) {
            guard record.source == .healthKitImport || self != Workout(record) else { return }
            let previous = record.segments ?? []
            if record.source == .healthKitImport, record.totalCalories != nil, record.reportedTotalCalories == nil {
                record.hasConfirmedHealthTotal = false
            }
            record.source = source == .manual ? .manual : .watch
            record.startedAt = startedAt
            record.endedAt = endedAt
            record.totalSeconds = totalSeconds
            record.segments = segments.enumerated().map { $0.element.makeSegment(at: $0.offset) }
            previous.forEach(context.delete)
        }
    }

    var workout: Workout?
    var memo: String?
    var bodyPartsRaw: [String] = []
    var alternateWorkouts: [Workout]?

    @MainActor init?(record: WorkoutRecord, keepingEmptyAnnotation: Bool = false) {
        memo = record.memo
        bodyPartsRaw = Array(Set(record.bodyPartsRaw)).sorted()
        if record.source == .healthKitImport {
            guard keepingEmptyAnnotation || memo != nil || !bodyPartsRaw.isEmpty else { return nil }
        } else {
            workout = Workout(record)
        }
    }

    init(workout: Workout? = nil, memo: String? = nil, bodyPartsRaw: [String] = [], alternateWorkouts: [Workout]? = nil) {
        self.workout = workout
        self.memo = memo
        self.bodyPartsRaw = bodyPartsRaw
        self.alternateWorkouts = alternateWorkouts
    }

    static func merge(base: Self?, local: Self, remote: Self) -> Self {
        if local == remote { return local }
        if local == base { return remote }
        if remote == base { return local }

        let baseParts = Set(base?.bodyPartsRaw ?? [])
        let localParts = Set(local.bodyPartsRaw)
        let remoteParts = Set(remote.bodyPartsRaw)
        let removed = baseParts.subtracting(localParts).union(baseParts.subtracting(remoteParts))
        let parts = localParts.union(remoteParts).subtracting(removed).sorted()

        var chosen = local.workout ?? remote.workout
        var alternatives = (local.alternateWorkouts ?? []) + (remote.alternateWorkouts ?? [])
        if local.workout == base?.workout, remote.workout != nil {
            chosen = remote.workout
        } else if let lhs = local.workout, let rhs = remote.workout, lhs != rhs, rhs != base?.workout {
            // Prefer the fuller workout, then use stable byte ordering on every device.
            let sorted = ordered([lhs, rhs])
            chosen = sorted.first
            alternatives += sorted.dropFirst()
        }
        let distinctAlternatives = ordered(alternatives.filter { $0 != chosen })
        return Self(workout: chosen,
                    memo: mergeMemo(base: base?.memo, local: local.memo, remote: remote.memo),
                    bodyPartsRaw: parts,
                    alternateWorkouts: distinctAlternatives.isEmpty ? nil : distinctAlternatives)
    }

    private static func mergeMemo(base: String?, local: String?, remote: String?) -> String? {
        if local == remote || remote == base { return local }
        if local == base { return remote }
        return Array(Set([local, remote].compactMap(\.self))).sorted().joined(separator: "\n\n")
    }

    private static func ordered(_ workouts: [Workout]) -> [Workout] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let encoded = workouts.compactMap { workout in
            (try? encoder.encode(workout)).map { (workout, $0) }
        }
        var seen: Set<Data> = []
        return encoded.sorted { lhs, rhs in
            if lhs.0.segments.count != rhs.0.segments.count { return lhs.0.segments.count > rhs.0.segments.count }
            return lhs.1.lexicographicallyPrecedes(rhs.1)
        }.filter { seen.insert($0.1).inserted }.map(\.0)
    }
}
