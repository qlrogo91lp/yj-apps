import SwiftUI

struct CounterPageView: View {
    let session: LiveSession
    let notice: String?
    let onUndo: () -> Void
    let onDrink: () -> Void
    private var exceeded: Bool {
        LimitLevel.of(equivalent: session.ledger.sojuEquivalent(), limit: session.limit) == .exceeded
    }

    var body: some View {
        VStack(spacing: 7) {
            Spacer(minLength: 0)
            CountDisplay(equivalent: session.ledger.sojuEquivalent(), limit: session.limit, exceeded: exceeded)
            LimitBar(equivalent: session.ledger.sojuEquivalent(), limit: session.limit, exceeded: exceeded)
            // 짠 모드가 꺼져 있어도 점 자리를 남겨, 켜고 끌 때 숫자와 막대가 움직이지 않게 한다.
            HStack(spacing: 8) {
                if let progress = session.toastProgress {
                    ForEach(0 ..< progress.total, id: \.self) { index in
                        Circle().fill(index < progress.filled ? BrandColor.amber : BrandColor.amber.opacity(0.25)).frame(width: 10, height: 10)
                    }
                }
            }
            .frame(height: 10)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(session.toastProgress.map { ToastDotsLabel.text(filled: $0.filled, total: $0.total) } ?? "")
            .accessibilityHidden(session.toastProgress == nil)
            // 문구가 없어도 자리를 남겨 숫자 · 막대 · 버튼이 움직이지 않게 한다.
            Text(notice ?? " ")
                .font(.caption2).foregroundStyle(BrandColor.amber)
                .lineLimit(1).minimumScaleFactor(0.6)
                .accessibilityHidden(notice == nil)
            Spacer(minLength: 0)
            DrinkButtons(canUndo: session.ledger.last != nil, toastOnly: session.toastProgress.map { !$0.isDrinkTurn } ?? false,
                         exceeded: exceeded, onUndo: onUndo, onDrink: onDrink)
        }
    }
}
