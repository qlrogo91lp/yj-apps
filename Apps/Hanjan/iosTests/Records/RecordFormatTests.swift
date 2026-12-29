import Foundation
@testable import Hanjan
import Testing

struct RecordFormatTests {
    /// 홈의 최근 기록, 달력, 상세가 같이 쓰는 날짜 글자.
    @Test func day_isKorean() throws {
        let date = try #require(RecordFormat.calendar.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 12)))
        #expect(RecordFormat.day(date) == "12월 28일 월요일")
    }

    private func date(_ day: Int, _ hour: Int, _ minute: Int) throws -> Date {
        try #require(RecordFormat.calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)))
    }

    @Test func timeRange_endedSession_showsStartAndEnd() throws {
        #expect(try RecordFormat.timeRange(date(28, 19, 30), date(28, 21, 0)) == "19:30 – 21:00")
    }

    @Test func timeRange_overMidnight_showsClockTimesOnly() throws {
        #expect(try RecordFormat.timeRange(date(28, 23, 40), date(29, 1, 5)) == "23:40 – 01:05")
    }

    @Test func dayCardTime_singleSessionDay_isHidden() throws {
        #expect(try RecordFormat.dayCardTime(date(28, 19, 30), date(28, 21, 0), sessionsThatDay: 1) == nil)
    }

    @Test func dayCardTime_twoSessionsDay_showsTimeRange() throws {
        #expect(try RecordFormat.dayCardTime(date(28, 19, 30), date(28, 21, 0), sessionsThatDay: 2) == "19:30 – 21:00")
    }

    /// 목록 둘째 줄의 앞부분. 장소도 사람도 없으면 시간만 남는다.
    @Test func subtitle_joinsPlaceAndCompanions() {
        #expect(RecordFormat.subtitle(placeName: "잠실동", companions: ["지민", "민수"]) == "잠실동 · 지민, 민수")
        #expect(RecordFormat.subtitle(placeName: "", companions: []) == nil)
        #expect(RecordFormat.subtitle(placeName: nil, companions: []) == nil)
    }
}
