import SwiftUI

/// 워치 설정에서 운동 기록을 켜는 길. 앱이 워치 설정을 열 공식 방법이 없어 글로 알린다.
struct RecordingHowToView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("recording_how_to_title")
                    .font(.system(size: 16, weight: .bold))
                    .fixedSize(horizontal: false, vertical: true)
                step(1, "recording_how_to_step1")
                step(2, "recording_how_to_step2")
                step(3, "recording_how_to_step3")
                Text("recording_how_to_footer")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.65))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
        }
    }

    private func step(_ number: Int, _ text: LocalizedStringResource) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: "\(number)")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.green)
            Text(text)
                .font(.system(size: 14, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

#Preview {
    NavigationStack { RecordingHowToView() }
}
