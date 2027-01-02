import SwiftUI

/// 운동 기록 없이 시작하게 됐을 때의 안내. 닫아도 점수는 셀 수 있다.
struct RecordingNotice: View {
    enum Kind {
        case permissionOff
        case startFailed
    }

    let kind: Kind
    let onScoreOnly: () -> Void
    let onRetry: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(.system(size: 16, weight: .bold))
                    .fixedSize(horizontal: false, vertical: true)
                Text(message)
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
                buttons
                    .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
        }
    }

    private var buttons: some View {
        VStack(spacing: 6) {
            switch kind {
            case .permissionOff:
                Button(action: onScoreOnly) { label("recording_score_only") }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                NavigationLink { RecordingHowToView() } label: { label("recording_how_to") }
            case .startFailed:
                Button(action: onRetry) { label("recording_try_again") }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                Button(action: onScoreOnly) { label("recording_score_only") }
            }
        }
    }

    private func label(_ key: LocalizedStringResource) -> some View {
        Text(key)
            .font(.system(size: 15, weight: .semibold))
            .frame(maxWidth: .infinity)
    }

    private var title: LocalizedStringResource {
        switch kind {
        case .permissionOff: "recording_off_title"
        case .startFailed: "recording_start_failed_title"
        }
    }

    private var message: LocalizedStringResource {
        switch kind {
        case .permissionOff: "recording_off_message"
        case .startFailed: "recording_start_failed_message"
        }
    }
}

#Preview("권한 꺼짐") {
    NavigationStack { RecordingNotice(kind: .permissionOff, onScoreOnly: {}, onRetry: {}) }
}

#Preview("시작 실패") {
    NavigationStack { RecordingNotice(kind: .startFailed, onScoreOnly: {}, onRetry: {}) }
}
