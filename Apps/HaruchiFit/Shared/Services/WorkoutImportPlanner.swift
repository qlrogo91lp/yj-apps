import Foundation

/// 적용할 건강 운동을 UUID당 하나로 접고 건너뛸 UUID를 거른다.
/// 백업이 있는 앱은 앱에서 삭제한 UUID를 넘기고, 로컬의 기존 운동에는 지표만 보충한다.
nonisolated enum WorkoutImportPlanner {
    static func inserts(from imported: [ImportedWorkout],
                        existing: Set<UUID>) -> [ImportedWorkout]
    {
        // 순서를 지키며 중복을 접는다 — Set 으로 바꾸면 삽입 순서가 실행마다 달라진다.
        var seen = Set<UUID>()
        return imported.filter { workout in
            guard !existing.contains(workout.uuid) else { return false }
            return seen.insert(workout.uuid).inserted
        }
    }
}
