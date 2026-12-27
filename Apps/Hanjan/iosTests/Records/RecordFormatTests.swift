import Foundation
@testable import Hanjan
import Testing

struct RecordFormatTests {
    /// 홈의 최근 기록, 달력, 상세가 같이 쓰는 날짜 글자.
    @Test func day_isKorean() throws {
        let date = try #require(RecordFormat.calendar.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 12)))
        #expect(RecordFormat.day(date) == "12월 28일 월요일")
    }
}
