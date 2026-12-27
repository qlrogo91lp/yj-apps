import SwiftUI

/// 진행 중 화면의 가운데: 지난 시간 · 원 · 짠 점과 안내 · 술별 잔 수.
/// 세로가 모자라면 글자는 두고 원과 간격만 줄인다 (375×667 화면).
struct LiveSummary: View {
    let session: LiveSession
    let notice: String?

    var body: some View {
        ViewThatFits(in: .vertical) {
            content(ring: 220, timeGap: 32, ringGap: 22, slotGap: 10, countsGap: 16)
            content(ring: 180, timeGap: 22, ringGap: 18, slotGap: 8, countsGap: 10)
            content(ring: 140, timeGap: 16, ringGap: 14, slotGap: 4, countsGap: 4)
        }
    }

    private func content(ring: CGFloat, timeGap: CGFloat, ringGap: CGFloat, slotGap: CGFloat, countsGap: CGFloat) -> some View {
        VStack(spacing: 0) {
            TimelineView(.periodic(from: .now, by: 60)) { timeline in
                ElapsedHeader(startedAt: session.startedAt, now: timeline.date)
            }
            SessionRing(session: session, notice: notice, diameter: ring, spacing: ringGap, noticeSpacing: slotGap)
                .padding(.top, timeGap)
            // 두 줄 자리를 늘 잡아 둬, 술 종류가 늘어도 원이 움직이지 않는다.
            Text(counts)
                .font(.system(size: 18)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2, reservesSpace: true)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 24)
                .padding(.top, countsGap)
        }
        // 눌린 높이에 맞추려고 글자를 줄이지 않는다. 자리는 위의 `ViewThatFits` 가 고른다.
        .fixedSize(horizontal: false, vertical: true)
    }

    /// 이름과 잔 수, 가운뎃점은 줄이 갈리지 않게 붙여 둔다.
    private var counts: String {
        session.ledger.countsByKind().map { "\($0.name)\u{00A0}\($0.count)" }.joined(separator: "\u{00A0}· ")
    }
}
