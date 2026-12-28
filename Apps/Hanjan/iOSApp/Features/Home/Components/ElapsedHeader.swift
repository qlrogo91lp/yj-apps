import SwiftUI

/// 진행 중 화면의 지난 시간과 시작 시각. 워치 둘째 페이지처럼 숫자는 크게, `시간`·`분`은 작게 보인다.
struct ElapsedHeader: View {
    let startedAt: Date
    let now: Date
    let startSize: CGFloat

    var body: some View {
        let elapsed = ElapsedTime(since: startedAt, now: now)
        let number = Font.system(size: 44, weight: .bold)
        let unit = Font.system(size: 24, weight: .semibold)
        let minutes = Text("\(Text("\(elapsed.minutes)").font(number))\(Text("분").font(unit))")
        let text = elapsed.hours.map { hours in
            Text("\(Text("\(hours)").font(number))\(Text("시간").font(unit)) \(minutes)")
        } ?? minutes
        VStack(spacing: 2) {
            text.lineLimit(1).minimumScaleFactor(0.6)
            Text("\(ClockFormat.string(startedAt)) 시작")
                .font(.system(size: startSize, weight: .medium)).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview { ElapsedHeader(startedAt: Date().addingTimeInterval(-45240), now: Date(), startSize: 24) }
