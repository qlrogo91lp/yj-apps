import SwiftUI

/// 저장한 경기 하나. 누르면 바로 시작한다.
struct SavedMatchCard: View {
    let options: MatchOptions
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 3) {
                Text(options.name())
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(options.detail())
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.7))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(Color.green.opacity(0.32))
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    SavedMatchCard(options: MatchOptions(mode: .bestOfThree, noAdRule: true, tieBreakAt: 6, matchTieBreak: true), onTap: {})
}
