import Charts
import SwiftUI

/// 주·월은 최근 세션 운동시간, 전체는 월별 세션 수를 그린다.
struct RecentTrendChart: View {
    /// 오래된 것부터. 비어 있으면 안내 문구를 대신 띄운다.
    var sessions: [MatchSessionGroup] = []
    var monthlyCounts: [(month: Date, count: Int)]?

    var body: some View {
        if let monthlyCounts {
            monthlyChart(monthlyCounts)
        } else if bars.isEmpty {
            Text(String(localized: "summary_trend_insufficient"))
                .font(.system(size: 14))
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Chart(bars, id: \.id) { bar in
                BarMark(
                    x: .value(String(localized: "summary_section_trend"), bar.label),
                    y: .value(String(localized: "summary_duration"), bar.minutes)
                )
                .foregroundStyle(Color.brand)
            }
            .chartLegend(.hidden)
            .frame(height: 140)
        }
    }

    private func monthlyChart(_ counts: [(month: Date, count: Int)]) -> some View {
        // 월 오름차순 중 첫 최댓값 하나만 강조한다. 동률에서도 라벨 위치가 흔들리지 않는다.
        let maximum = counts.map(\.count).max()
        let highlightedMonth = counts.first { $0.count == maximum }?.month
        // 건강 앱 운동을 가져오면 기간이 수년이 된다. 매달 라벨을 찍으면 겹치니 기간에 맞춰 간격을 넓힌다.
        let step = Self.axisMonthStride(monthCount: Self.monthSpan(counts))
        return Chart(counts, id: \.month) { entry in
            BarMark(
                x: .value(String(localized: "summary_period_month"), entry.month, unit: .month),
                y: .value(String(localized: "summary_session_count"), entry.count)
            )
            .foregroundStyle(Color.brand)
            .annotation(position: .top) {
                if entry.month == highlightedMonth {
                    Text(entry.count.formatted())
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .chartLegend(.hidden)
        .chartXAxis {
            AxisMarks(values: .stride(by: .month, count: step)) { _ in
                AxisValueLabel(format: .dateTime.year(.twoDigits).month(.abbreviated))
            }
        }
        .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) }
        .frame(height: 140)
    }

    /// 첫 달부터 마지막 달까지의 개월 수(양 끝 포함). 세션 없는 달은 배열에서 빠져 있어 count 로 세지 않는다.
    private static func monthSpan(_ counts: [(month: Date, count: Int)]) -> Int {
        guard let first = counts.first?.month, let last = counts.last?.month else { return 1 }
        let months = Calendar.current.dateComponents([.month], from: first, to: last).month ?? 0
        return months + 1
    }

    /// 라벨이 6개 이하가 되는 가장 작은 월 간격.
    private static func axisMonthStride(monthCount: Int) -> Int {
        let candidates = [1, 2, 3, 6, 12, 24, 60]
        return candidates.first { Int((Double(monthCount) / Double($0)).rounded(.up)) <= 6 } ?? 60
    }

    /// 누적값이 없는 세션은 건너뛴다 — 0 막대는 "그날 안 뛰었다"로 읽힌다.
    private var bars: [Bar] {
        sessions.compactMap { session in
            guard let seconds = session.elapsedSeconds else { return nil }
            return Bar(id: session.id, label: Self.axisLabel(session.date), minutes: seconds / 60)
        }
    }

    private struct Bar {
        let id: UUID
        let label: String
        let minutes: Int
    }

    /// "8/24" — 로케일이 월·일 순서를 정한다.
    private static func axisLabel(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("Md")
        return formatter.string(from: date)
    }
}
