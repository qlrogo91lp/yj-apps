import SwiftUI

/// "소주 4  위스키 1". 이름과 잔 수는 한 덩어리라 줄이 그 사이에서 끊기지 않는다.
/// 두 줄을 넘으면 글자를 조금 줄이고, 그래도 넘치면 뒤쪽 종류를 "외 2종"으로 줄여 아래 버튼과 겹치지 않게 한다.
struct KindCounts: View {
    let counts: [KindCount]
    let fontSize: CGFloat
    let spacing: CGFloat
    var lineSpacing: CGFloat = 1

    var body: some View {
        HeightProposal(height: fontSize * 2.6 + lineSpacing) {
            ViewThatFits(in: .vertical) {
                flow(hidden: 0, size: fontSize)
                ForEach(0 ..< max(counts.count, 1), id: \.self) { hidden in
                    flow(hidden: hidden, size: fontSize * 0.85)
                }
            }
        }
    }

    private func flow(hidden: Int, size: CGFloat) -> some View {
        CenteredFlowLayout(spacing: spacing, lineSpacing: lineSpacing) {
            ForEach(counts.dropLast(hidden), id: \.kindId) { count in
                HStack(spacing: size * 0.25) {
                    Text(count.name).foregroundStyle(Color(white: 0.84))
                    Text("\(count.count)").fontWeight(.bold).foregroundStyle(BrandColor.amber).layoutPriority(1)
                }
                .lineLimit(1)
            }
            if hidden > 0 {
                Text("외 \(hidden)종").foregroundStyle(Color(white: 0.84)).lineLimit(1)
            }
        }
        .font(.system(size: size, weight: .medium))
    }
}

/// 안의 뷰에 정해진 높이를 제안하고, 크기는 고른 뷰의 것을 그대로 쓴다. `ViewThatFits` 가 그 높이에 맞는 것을 고른다.
private struct HeightProposal: Layout {
    let height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: height)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: height))
    }
}

#Preview {
    KindCounts(counts: [KindCount(kindId: UUID(), name: "소주", count: 4), KindCount(kindId: UUID(), name: "위스키", count: 1)],
               fontSize: 17, spacing: 13)
}
