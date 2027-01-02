import Foundation

/// "운동 기록이 꺼져 있어요" 안내는 처음 한 번만 띄운다. 켜진 것을 본 뒤 다시 꺼지면 한 번 더 띄운다.
struct RecordingOffNoticeStore {
    private static let key = "hasShownRecordingOffNotice"

    var defaults: UserDefaults = .standard

    /// 지금 띄워야 하면 true. 부르는 순간 띄운 것으로 적는다.
    func consume() -> Bool {
        guard !defaults.bool(forKey: Self.key) else { return false }
        defaults.set(true, forKey: Self.key)
        return true
    }

    func reset() {
        defaults.removeObject(forKey: Self.key)
    }
}
