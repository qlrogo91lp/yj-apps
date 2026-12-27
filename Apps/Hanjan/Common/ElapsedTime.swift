import Foundation

/// 술자리가 시작한 뒤 지난 시간. iPhone 홈과 워치 둘째 페이지가 같이 쓴다.
nonisolated struct ElapsedTime {
    /// 1시간이 안 되면 nil.
    let hours: Int?
    let minutes: Int

    init(since startedAt: Date, now: Date) {
        let total = max(0, Int(now.timeIntervalSince(startedAt)) / 60)
        hours = total >= 60 ? total / 60 : nil
        minutes = total % 60
    }

    /// "53분" · "1시간 0분"
    var text: String {
        hours.map { "\($0)시간 \(minutes)분" } ?? "\(minutes)분"
    }
}
