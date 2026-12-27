import Foundation

/// 둘째 페이지에 보이는 값. 화면에서 나눠 그리는 지난 시간과 VoiceOver 가 읽는 한 문장을 만든다.
nonisolated struct SessionSummary {
    /// 1시간이 안 되면 nil.
    let hours: Int?
    let minutes: Int
    let counts: [KindCount]
    private let startHour: Int
    private let startMinute: Int

    init(startedAt: Date, now: Date, counts: [KindCount], calendar: Calendar = .current) {
        let total = max(0, Int(now.timeIntervalSince(startedAt)) / 60)
        hours = total >= 60 ? total / 60 : nil
        minutes = total % 60
        self.counts = counts
        let start = calendar.dateComponents([.hour, .minute], from: startedAt)
        startHour = start.hour ?? 0
        startMinute = start.minute ?? 0
    }

    var spokenText: String {
        let elapsed = hours.map { "\($0)시간 \(minutes)분" } ?? "\(minutes)분"
        let drinks = counts.map { "\($0.name) \($0.count)잔" }
        return (["\(elapsed) 지남", "\(startHour)시 \(startMinute)분 시작"] + drinks).joined(separator: ", ")
    }
}
