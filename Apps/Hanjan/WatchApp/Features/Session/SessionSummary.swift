import Foundation

/// 둘째 페이지에 보이는 값. 화면에서 나눠 그리는 지난 시간과 VoiceOver 가 읽는 한 문장을 만든다.
nonisolated struct SessionSummary {
    let elapsed: ElapsedTime
    let counts: [KindCount]
    private let startHour: Int
    private let startMinute: Int

    init(startedAt: Date, now: Date, counts: [KindCount], calendar: Calendar = .current) {
        elapsed = ElapsedTime(since: startedAt, now: now)
        self.counts = counts
        let start = calendar.dateComponents([.hour, .minute], from: startedAt)
        startHour = start.hour ?? 0
        startMinute = start.minute ?? 0
    }

    var spokenText: String {
        let drinks = counts.map { "\($0.name) \($0.count)잔" }
        return (["\(elapsed.text) 지남", "\(startHour)시 \(startMinute)분 시작"] + drinks).joined(separator: ", ")
    }
}
