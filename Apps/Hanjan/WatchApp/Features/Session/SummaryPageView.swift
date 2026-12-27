import SwiftUI

struct SummaryPageView: View {
    let session: LiveSession
    let now: Date
    let onEnd: () -> Void
    @State private var confirming = false
    /// 글자 크기 설정을 따라 함께 커진다. 기본 설정에서 1.
    @ScaledMetric(relativeTo: .body) private var textScale: CGFloat = 1

    var body: some View {
        let summary = SessionSummary(startedAt: session.startedAt, now: now, counts: session.ledger.countsByKind())
        GeometryReader { geometry in
            // 40mm · 41mm 는 글자를 한 단계 줄인다.
            let compact = geometry.size.width < 180
            // 종류가 많아 안 들어가면 간격을 줄이고, 그래도 안 되면(큰 글자) 스크롤한다.
            ViewThatFits(in: .vertical) {
                page(summary, compact: compact, tight: false)
                page(summary, compact: compact, tight: true)
                ScrollView { page(summary, compact: compact, tight: true) }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .ignoresSafeArea(.container, edges: .bottom)
        .sheet(isPresented: $confirming) { EndConfirmView(isEmpty: session.ledger.drinkEntries.isEmpty, onCancel: { confirming = false },
                                                          onEnd: { confirming = false; onEnd() }) }
    }

    /// 종료는 늘 아래에 붙는다.
    private func page(_ summary: SessionSummary, compact: Bool, tight: Bool) -> some View {
        VStack(spacing: 0) {
            info(summary, compact: compact, tight: tight)
            Spacer(minLength: tight ? 3 : 6)
            Button(role: .destructive) { confirming = true } label: { Label("종료", systemImage: "stop.fill") }
                .controlSize(tight ? .small : .regular)
        }
        // 페이지 점 바로 위.
        .padding(.bottom, compact ? 14 : 18)
        .frame(maxWidth: .infinity)
    }

    private func info(_ summary: SessionSummary, compact: Bool, tight: Bool) -> some View {
        let number = Font.system(size: ((compact ? 32 : 40) - (tight ? 4 : 0)) * textScale, weight: .bold)
        let unit = Font.system(size: (compact ? 17 : 20) * textScale, weight: .semibold)
        let minutes = Text("\(Text("\(summary.elapsed.minutes)").font(number))\(Text("분").font(unit))")
        let elapsed = summary.elapsed.hours.map { hours in
            Text("\(Text("\(hours)").font(number))\(Text("시간").font(unit)) \(minutes)")
        } ?? minutes
        return VStack(spacing: 0) {
            elapsed.lineLimit(1).minimumScaleFactor(0.6)
            Text("\(ClockFormat.string(session.startedAt)) 시작")
                .font(.system(size: (compact ? 14 : 16) * textScale, weight: .medium))
                .foregroundStyle(Color(red: 0.79, green: 0.79, blue: 0.81))
                .padding(.top, tight ? 0 : (compact ? 2 : 4))
            if !summary.counts.isEmpty {
                KindCounts(counts: summary.counts, fontSize: (compact ? 14 : 17) * textScale, spacing: compact ? 9 : 13)
                    .padding(.top, tight ? 3 : (compact ? 6 : 10))
                    .padding(.horizontal, 4)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary.spokenText)
    }
}
