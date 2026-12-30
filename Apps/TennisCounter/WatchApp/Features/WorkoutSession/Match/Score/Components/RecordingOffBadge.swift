import SwiftUI

/// 첫 점수 전, 되돌릴 것이 없어 비어 있는 취소 자리에 보이는 표시.
struct RecordingOffBadge: View {
    var body: some View {
        Text("recording_off_badge")
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.black.opacity(0.8), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.3), lineWidth: 1))
            .padding(10)
            .contentShape(Rectangle())
            // 탭이 밑의 득점 버튼으로 새지 않게 받는다 (UndoButton 과 같은 이유).
            .onTapGesture {}
    }
}

#Preview {
    RecordingOffBadge()
}
