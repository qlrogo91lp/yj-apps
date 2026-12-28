import SwiftUI

struct SessionRing: View {
    let session: LiveSession
    let notice: String?
    let diameter: CGFloat
    let countSize: CGFloat
    let limitSize: CGFloat
    let noticeSize: CGFloat
    /// 원과 짠 점 사이.
    let spacing: CGFloat
    /// 짠 점과 안내 문구 사이.
    let noticeSpacing: CGFloat

    var body: some View {
        let equivalent = session.ledger.sojuEquivalent()
        let exceeded = LimitLevel.of(equivalent: equivalent, limit: session.limit) == .exceeded
        VStack(spacing: spacing) {
            ZStack {
                Circle().stroke(.white.opacity(0.12), lineWidth: 14)
                Circle()
                    .trim(from: 0, to: exceeded ? 1 : min(equivalent / max(session.limit, 0.01), 1))
                    .stroke(exceeded ? BrandColor.danger : BrandColor.amber, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(SojuFormat.string(equivalent)).font(.system(size: countSize, weight: .bold))
                    Text("/ \(SojuFormat.string(session.limit))잔").font(.system(size: limitSize)).foregroundStyle(.secondary)
                }
                .lineLimit(1).minimumScaleFactor(0.35)
                .padding(.horizontal, 18)
            }.frame(width: diameter, height: diameter)
            VStack(spacing: noticeSpacing) {
                // 짠 모드가 꺼져 있어도 점 자리를 남겨, 켜고 끌 때 원과 지난 시간이 움직이지 않게 한다.
                HStack(spacing: 12) {
                    if let progress = session.toastProgress {
                        ForEach(0 ..< progress.total, id: \.self) { index in
                            Circle()
                                .fill(index < progress.filled ? BrandColor.amber : .clear)
                                .overlay(Circle().strokeBorder(BrandColor.amber, lineWidth: 2))
                                .frame(width: 16, height: 16)
                        }
                    }
                }
                .frame(height: 16)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(session.toastProgress.map { ToastDotsLabel.text(filled: $0.filled, total: $0.total) } ?? "")
                .accessibilityHidden(session.toastProgress == nil)
                // 문구가 없어도 자리를 남겨 아래 화면이 움직이지 않게 한다.
                Text(notice ?? " ")
                    .font(.system(size: noticeSize, weight: .semibold)).foregroundStyle(BrandColor.amber)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .accessibilityHidden(notice == nil)
            }
        }
    }
}
