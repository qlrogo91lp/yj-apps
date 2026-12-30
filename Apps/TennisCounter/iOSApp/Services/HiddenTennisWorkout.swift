import Foundation
import SwiftData

/// A user-deleted session stays hidden if HealthKit retains the workout (e.g. another app owns it).
@Model
final class HiddenTennisWorkout {
    @Attribute(.unique) var uuid: UUID
    /// 이 운동을 앞 구간으로 합친 세션. 세션을 지울 때 건강 앱에서 함께 지운다. 사용자가 지운 기록이면 nil.
    var mergedInto: UUID?

    init(uuid: UUID, mergedInto: UUID? = nil) {
        self.uuid = uuid
        self.mergedInto = mergedInto
    }
}
