import SwiftUI

/// "소주 4  위스키 1". 이름과 잔 수는 한 덩어리라 줄이 그 사이에서 끊기지 않는다.
struct KindCounts: View {
    let counts: [KindCount]
    let fontSize: CGFloat
    let spacing: CGFloat
    var lineSpacing: CGFloat = 1

    var body: some View {
        CenteredFlowLayout(spacing: spacing, lineSpacing: lineSpacing) {
            ForEach(counts, id: \.kindId) { count in
                HStack(spacing: fontSize * 0.25) {
                    Text(count.name).foregroundStyle(Color(white: 0.84))
                    Text("\(count.count)").fontWeight(.bold).foregroundStyle(BrandColor.amber).layoutPriority(1)
                }
                .font(.system(size: fontSize, weight: .medium))
                .lineLimit(1)
            }
        }
    }
}

#Preview {
    KindCounts(counts: [KindCount(kindId: UUID(), name: "소주", count: 4), KindCount(kindId: UUID(), name: "위스키", count: 1)],
               fontSize: 17, spacing: 13)
}
