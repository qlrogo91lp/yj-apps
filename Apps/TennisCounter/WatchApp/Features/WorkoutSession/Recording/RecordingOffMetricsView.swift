import SwiftUI
import WorkoutCore
import WorkoutUI

/// 옆으로 밀면 나오는 운동 화면. 기록이 없을 때는 0 과 -- 대신 까닭과 할 일을 보인다. 시간은 그대로 간다.
struct RecordingOffMetricsView: View {
    enum Reason {
        case permissionOff
        case startFailed
        case interrupted
    }

    let reason: Reason
    let elapsedDisplay: WorkoutElapsedDisplay?
    let isPaused: Bool
    let onAction: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            elapsed
                .font(.system(size: 45, weight: .semibold, design: .rounded))
                .foregroundStyle(isPaused ? Color.yellow.opacity(0.5) : .yellow)
                .monospacedDigit()
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
            Text("recording_keep_scoring")
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.7))
                .fixedSize(horizontal: false, vertical: true)
            Button(action: onAction) {
                Text(actionTitle)
                    .font(.system(size: 14, weight: .semibold))
                    .frame(maxWidth: .infinity)
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .background(Color.black.ignoresSafeArea())
    }

    @ViewBuilder
    private var elapsed: some View {
        if let elapsedDisplay {
            WorkoutElapsedText(display: elapsedDisplay)
        } else {
            Text(verbatim: WorkoutMetrics.formatSeconds(0))
        }
    }

    private var title: LocalizedStringResource {
        switch reason {
        case .permissionOff: "recording_off_title"
        case .startFailed: "recording_start_failed_title"
        case .interrupted: "recording_interrupted_title"
        }
    }

    private var actionTitle: LocalizedStringResource {
        switch reason {
        case .permissionOff: "recording_how_to"
        case .startFailed: "recording_try_again"
        case .interrupted: "recording_start_again"
        }
    }
}

#Preview("권한 꺼짐") {
    RecordingOffMetricsView(reason: .permissionOff, elapsedDisplay: WorkoutElapsedDisplay(referenceDate: Date().addingTimeInterval(-756)),
                            isPaused: false, onAction: {})
}

#Preview("도중에 멈춤") {
    RecordingOffMetricsView(reason: .interrupted, elapsedDisplay: WorkoutElapsedDisplay(referenceDate: Date().addingTimeInterval(-2294)),
                            isPaused: false, onAction: {})
}
