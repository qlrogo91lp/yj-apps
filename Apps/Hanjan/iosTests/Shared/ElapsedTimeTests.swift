import Foundation
@testable import Hanjan
import Testing

struct ElapsedTimeTests {
    private func text(after minutes: Int) -> String {
        let start = Date(timeIntervalSince1970: 100)
        return ElapsedTime(since: start, now: start.addingTimeInterval(TimeInterval(minutes * 60))).text
    }

    @Test func underOneHour_showsMinutesOnly() {
        #expect(text(after: 0) == "0분")
        #expect(text(after: 53) == "53분")
        #expect(text(after: 59) == "59분")
    }

    @Test func fromOneHour_showsBothParts() {
        #expect(text(after: 60) == "1시간 0분")
        #expect(text(after: 65) == "1시간 5분")
    }

    @Test func clockBeforeStart_isZeroMinutes() {
        #expect(text(after: -3) == "0분")
    }
}
