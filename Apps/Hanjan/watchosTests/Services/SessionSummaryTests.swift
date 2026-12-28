import Foundation
@testable import Hanjan_Watch_App
import Testing

struct SessionSummaryTests {
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return value
    }

    /// 서울 17:36.
    private let startedAt = Date(timeIntervalSince1970: 1_798_360_560)

    private func summary(after minutes: Int, counts: [KindCount] = []) -> SessionSummary {
        SessionSummary(startedAt: startedAt, now: startedAt.addingTimeInterval(TimeInterval(minutes * 60)), counts: counts, calendar: calendar)
    }

    @Test func underOneHour_showsMinutesOnly() {
        #expect(summary(after: 24).elapsed.hours == nil)
        #expect(summary(after: 24).elapsed.minutes == 24)
    }

    @Test func overTenHours_keepsBothParts() {
        #expect(summary(after: 11 * 60 + 5).elapsed.hours == 11)
        #expect(summary(after: 11 * 60 + 5).elapsed.minutes == 5)
    }

    @Test func clockBeforeStart_isZeroMinutes() {
        #expect(summary(after: -3).elapsed.minutes == 0)
    }

    @Test func spokenText_readsElapsedStartAndCounts() {
        let counts = [KindCount(kindId: UUID(), name: "소주", count: 4), KindCount(kindId: UUID(), name: "위스키", count: 1)]
        #expect(summary(after: 84, counts: counts).spokenText == "1시간 24분 지남, 17시 36분 시작, 소주 4잔, 위스키 1잔")
    }

    @Test func spokenText_withoutDrinks() {
        #expect(summary(after: 24).spokenText == "24분 지남, 17시 36분 시작")
    }
}
