import SwiftUI

struct CounterPageView: View {
    let session: LiveSession
    let kinds: [DrinkKind]
    let notice: String?
    let onSelect: (UUID) -> Void
    let onToast: () -> Void
    let onUndo: () -> Void
    let onDrink: () -> Void
    @State private var picking = false
    private var exceeded: Bool {
        LimitLevel.of(equivalent: session.ledger.sojuEquivalent(), limit: session.limit) == .exceeded
    }

    private var kindName: String {
        kinds.first(where: { $0.id == session.currentKindId })?.name ?? "술"
    }

    var body: some View {
        VStack(spacing: 7) {
            Spacer(minLength: 0)
            CountDisplay(equivalent: session.ledger.sojuEquivalent(), limit: session.limit, exceeded: exceeded)
            LimitBar(equivalent: session.ledger.sojuEquivalent(), limit: session.limit, exceeded: exceeded)
            if let progress = session.toastProgress {
                HStack(spacing: 8) {
                    ForEach(0 ..< progress.total, id: \.self) { index in
                        Circle().fill(index < progress.filled ? BrandColor.amber : BrandColor.amber.opacity(0.25)).frame(width: 10, height: 10)
                    }
                }.accessibilityElement(children: .ignore)
                    .accessibilityLabel(ToastDotsLabel.text(filled: progress.filled, total: progress.total))
            }
            // 문구가 없어도 자리를 남겨 숫자 · 막대 · 버튼이 움직이지 않게 한다.
            Text(notice ?? " ")
                .font(.caption2).foregroundStyle(BrandColor.amber)
                .lineLimit(1).minimumScaleFactor(0.6)
                .accessibilityHidden(notice == nil)
            Spacer(minLength: 0)
            DrinkButtons(canUndo: session.ledger.last != nil, toastOnly: session.toastProgress.map { !$0.isDrinkTurn } ?? false,
                         exceeded: exceeded, onUndo: onUndo, onDrink: onDrink)
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { picking = true } label: {
                    // 화살표를 뺀 만큼 여백을 둬 누르는 영역과 캡슐 모양을 유지한다.
                    Text(kindName).padding(.horizontal, 8)
                }
                .accessibilityLabel("술 종류 고르기")
                .accessibilityValue(kindName)
            }
            ToolbarItem(placement: .topBarTrailing) {
                ToastButton(every: session.toast.every, action: onToast)
            }
        }
        .sheet(isPresented: $picking) { KindPickerView(kinds: kinds, selected: session.currentKindId) { id in onSelect(id); picking = false } }
    }
}
