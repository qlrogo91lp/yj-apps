import Foundation

/// 홈 대시보드의 표시 규칙 (제품 스펙 02절). 잔디 규칙은 `GrassAggregator` · `GrassIntensity` 가 갖고,
/// 이 타입은 스탯 · 이번 주 구성 · 마일스톤만 낸다.
///
/// 주의 경계는 `calendar` 의 `.weekOfYear` 를 따른다 — 기록 목록의 `이번 주` · 잔디 그리드와 같은 규칙이다.
enum HomeDashboardBuilder {
    /// 이 횟수 미만이면 구성 바 대신 마일스톤을 보인다. 데이터 3개로 그린 비율 바는 노이즈다.
    static let compositionThreshold = 3

    static func dashboard(from records: [WorkoutRecord],
                          now: Date = Date(),
                          calendar: Calendar = .current,
                          locale: Locale = .current) -> HomeDashboard
    {
        let records = WorkoutRecord.recordsForAggregation(records)
        let month = calendar.dateInterval(of: .month, for: now)
        let thisMonth = records.filter { month?.contains($0.startedAt) ?? false }

        var week: HomeDashboard.WeekComposition?
        var milestone: String?
        var emptyWeekText: String?
        if records.count < compositionThreshold {
            milestone = milestoneText(recordCount: records.count)
        } else {
            let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)
            let weekRecords = records.filter { thisWeek?.contains($0.startedAt) ?? false }
            if weekRecords.isEmpty {
                emptyWeekText = String(localized: "home_empty_week", table: "Shared")
            } else {
                week = composition(of: weekRecords)
            }
        }

        return HomeDashboard(monthTitle: DisplayDateFormat.homeMonthTitle(for: now, calendar: calendar, locale: locale),
                             monthStat: stat(of: thisMonth),
                             streak: streak(of: records, now: now, calendar: calendar),
                             week: week,
                             milestone: milestone,
                             emptyWeekText: emptyWeekText)
    }

    /// 오늘이 든 주를 오른쪽 끝에 두고 `weeks` 주를 거슬러 올라간다. 왼쪽 위가 가장 오래된 날이다.
    static func gridDays(weeks: Int, now: Date = Date(), calendar: Calendar = .current) -> [Date] {
        let today = calendar.startOfDay(for: now)
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: today)?.start,
              let start = calendar.date(byAdding: .weekOfYear, value: -(weeks - 1), to: thisWeek)
        else { return [] }
        return (0 ..< weeks * 7).compactMap {
            calendar.date(byAdding: .day, value: $0, to: start)
        }
    }

    private static func milestoneText(recordCount: Int) -> String {
        if recordCount == 0 { return String(localized: "home_milestone_first", table: "Shared") }
        return String(localized: "home_milestone_progress \(compositionThreshold) \(compositionThreshold - recordCount)", table: "Shared")
    }

    /// 기록이 하나라도 있는 주를 "채운 주"로 보고 이번 주부터 거슬러 센다.
    /// **이번 주가 아직 비어 있으면 지난주부터 센다** — 주가 끝나기 전에 0 으로 떨어뜨리지 않는다.
    static func streak(of records: [WorkoutRecord], now: Date, calendar: Calendar) -> HomeDashboard.Streak {
        let weeks = Set(records.filter { $0.startedAt <= now }
            .compactMap { calendar.dateInterval(of: .weekOfYear, for: $0.startedAt)?.start })
        let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start
        var cursor = thisWeek.flatMap { weeks.contains($0) ? $0 : previousWeek(of: $0, calendar: calendar) }
        var current = 0
        while let week = cursor, weeks.contains(week) {
            current += 1
            cursor = previousWeek(of: week, calendar: calendar)
        }

        var best = 0
        var run = 0
        var previous: Date?
        for week in weeks.sorted() {
            run = previous.flatMap { calendar.date(byAdding: .weekOfYear, value: 1, to: $0) } == week ? run + 1 : 1
            best = max(best, run)
            previous = week
        }

        return .init(countText: String(localized: "streak_weeks \(current)", table: "Shared"),
                     detailText: current == 0
                         ? String(localized: "streak_start", table: "Shared")
                         : String(localized: "streak_best \(best)", table: "Shared"))
    }

    private static func previousWeek(of week: Date, calendar: Calendar) -> Date? {
        calendar.date(byAdding: .weekOfYear, value: -1, to: week)
    }

    private static func stat(of records: [WorkoutRecord]) -> HomeDashboard.Stat {
        .init(countText: DisplayText.workouts(records.count),
              durationText: DisplayText.duration(seconds: records.reduce(0) { $0 + $1.totalSeconds }))
    }

    private static func composition(of records: [WorkoutRecord]) -> HomeDashboard.WeekComposition {
        var strength = 0
        var cardio = 0
        for segment in records.flatMap(\.orderedSegments) {
            switch segment.kind {
            case .strength: strength += segment.durationSeconds
            case .cardio: cardio += segment.durationSeconds
            }
        }
        let legend = [(SegmentKind.strength, strength), (.cardio, cardio)]
            .filter { $0.1 > 0 }
            .map { HomeDashboard.Legend(kind: $0.0, text: "\($0.0.title) \(hoursText(seconds: $0.1))") }
        return .init(totalText: hoursText(seconds: records.reduce(0) { $0 + $1.totalSeconds }),
                     strengthSeconds: strength,
                     cardioSeconds: cardio,
                     legend: legend)
    }

    private static func hoursText(seconds: Int) -> String {
        String(format: "%.1fh", Double(seconds) / 3600)
    }
}
