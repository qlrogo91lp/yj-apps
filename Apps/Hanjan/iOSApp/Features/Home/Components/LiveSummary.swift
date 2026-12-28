import SwiftUI

/// 진행 중 화면의 가운데: 지난 시간 · 원 · 짠 점과 안내 · 술별 잔 수.
/// 자리가 넉넉하면 큰 글자를 쓰고, 모자라면 작은 글자에 원과 간격을 줄인다 (375×667 화면).
struct LiveSummary: View {
    let session: LiveSession
    let notice: String?

    private struct Metrics {
        let ring, ringCount, ringLimit: CGFloat
        let start, notice, counts: CGFloat
        let timeGap, ringGap, slotGap, countsGap: CGFloat

        static let large = Metrics(ring: 250, ringCount: 72, ringLimit: 26, start: 24, notice: 24, counts: 24,
                                   timeGap: 24, ringGap: 18, slotGap: 8, countsGap: 12)
        static let largeTight = Metrics(ring: 220, ringCount: 72, ringLimit: 26, start: 24, notice: 24, counts: 24,
                                        timeGap: 22, ringGap: 18, slotGap: 8, countsGap: 10)
        static let small = Metrics(ring: 180, ringCount: 64, ringLimit: 22, start: 20, notice: 20, counts: 18,
                                   timeGap: 22, ringGap: 18, slotGap: 8, countsGap: 10)
        static let smallest = Metrics(ring: 140, ringCount: 64, ringLimit: 22, start: 20, notice: 20, counts: 18,
                                      timeGap: 16, ringGap: 14, slotGap: 4, countsGap: 4)
    }

    var body: some View {
        ViewThatFits(in: .vertical) {
            content(.large)
            content(.largeTight)
            content(.small)
            content(.smallest)
        }
    }

    private func content(_ metrics: Metrics) -> some View {
        VStack(spacing: 0) {
            TimelineView(.periodic(from: .now, by: 60)) { timeline in
                ElapsedHeader(startedAt: session.startedAt, now: shownTime(timeline.date), startSize: metrics.start)
            }
            SessionRing(session: session, notice: notice, diameter: metrics.ring,
                        countSize: metrics.ringCount, limitSize: metrics.ringLimit, noticeSize: metrics.notice,
                        spacing: metrics.ringGap, noticeSpacing: metrics.slotGap)
                .padding(.top, metrics.timeGap)
            counts(size: metrics.counts)
                .padding(.horizontal, 24)
                .padding(.top, metrics.countsGap)
        }
        // 눌린 높이에 맞추려고 글자를 줄이지 않는다. 자리는 위의 `ViewThatFits` 가 고른다.
        .fixedSize(horizontal: false, vertical: true)
    }

    private func shownTime(_ date: Date) -> Date {
        #if DEBUG
            DemoLaunch.now ?? date
        #else
            date
        #endif
    }

    /// 두 줄 자리를 늘 잡아 둬, 술 종류가 늘어도 원이 움직이지 않는다.
    private func counts(size: CGFloat) -> some View {
        Text(" ")
            .font(.system(size: size, weight: .bold))
            .lineLimit(2, reservesSpace: true)
            .frame(maxWidth: .infinity)
            .hidden()
            .overlay(alignment: .top) {
                let counts = session.ledger.countsByKind()
                KindCounts(counts: counts, fontSize: size, spacing: size * 0.75)
                    // "외 2종"으로 줄여도 VoiceOver 는 전부 읽는다.
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(counts.map { "\($0.name) \($0.count)" }.joined(separator: ", "))
            }
    }
}
