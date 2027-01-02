import SwiftUI
import WorkoutCore
import WorkoutUI

struct WorkoutSessionView: View {
    let remoteSession: SessionStartMessage?

    @StateObject private var viewModel: WorkoutSessionViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab = 1
    @State private var hasAppeared = false
    @State private var isSavedMatchSheetOpen = false

    init(remoteSession: SessionStartMessage? = nil) {
        self.remoteSession = remoteSession
        _viewModel = StateObject(wrappedValue: WorkoutSessionViewModel())
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            controlsTab
                .tag(0)
            centerView
                .tag(1)
            metricsTab
                .tag(2)
        }
        .tabViewStyle(.page)
        .navigationBarBackButtonHidden()
        .onAppear {
            // 안내를 닫고 돌아와도 다시 불릴 수 있다. 원격 경기를 또 시작하면 점수가 지워진다.
            guard !hasAppeared else { return }
            hasAppeared = true
            viewModel.startWorkout()
            if let remote = remoteSession {
                viewModel.startMatch(options: remote.options, sessionId: remote.sessionId, matchId: remote.matchId, isRemote: true)
            }
        }
        .onChange(of: viewModel.remoteWorkoutEnded) {
            if viewModel.remoteWorkoutEnded { dismiss() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { viewModel.recording.appBecameActive() }
        }
        .sheet(item: noticeBinding) { notice in
            NavigationStack { noticeView(notice) }
        }
    }

    /// 고르는 화면에서 저장한 경기 시트가 열려 있으면 닫힐 때까지 미룬다. 시트가 두 겹일 때 띄우면 안내가 보이지 않고 사라진다.
    private var noticeBinding: Binding<WorkoutRecordingNotice?> {
        Binding(
            get: {
                if case .modeSelection = viewModel.phase, isSavedMatchSheetOpen { return nil }
                return viewModel.recordingNotice
            },
            set: { if $0 == nil { viewModel.recording.dismissNotice() } }
        )
    }

    @ViewBuilder
    private func noticeView(_ notice: WorkoutRecordingNotice) -> some View {
        switch notice {
        case .permissionOff:
            recordingNotice(.permissionOff)
        case .startFailed:
            recordingNotice(.startFailed)
        case .howToTurnOn:
            RecordingHowToView()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { viewModel.recording.dismissNotice() } label: { Image(systemName: "chevron.left") }
                    }
                }
        }
    }

    private func recordingNotice(_ kind: RecordingNotice.Kind) -> some View {
        RecordingNotice(
            kind: kind,
            onScoreOnly: { viewModel.recording.dismissNotice() },
            onRetry: { viewModel.recording.retry() }
        )
    }

    private var controlsTab: some View {
        WorkoutControlsView(
            isPaused: viewModel.isPaused,
            onPauseResume: {
                if viewModel.isPaused {
                    viewModel.resumeWorkout()
                } else {
                    viewModel.pauseWorkout()
                }
            },
            onEnd: {
                viewModel.endWorkout()
                dismiss()
            }
        )
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Color.clear.frame(width: 36, height: 36)
            }
        }
    }

    private var metricsTab: some View {
        metricsView
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Color.clear.frame(width: 36, height: 36)
                }
            }
    }

    @ViewBuilder
    private var metricsView: some View {
        switch viewModel.recordingState {
        case .preparing, .recording:
            WorkoutMetricsView(metrics: viewModel.currentMetrics, isPaused: viewModel.isPaused, elapsedDisplay: viewModel.elapsedDisplay)
        case .permissionOff:
            recordingOffMetrics(.permissionOff) { viewModel.recording.showHowToTurnOn() }
        case .startFailed:
            recordingOffMetrics(.startFailed) { viewModel.recording.retry() }
        case .interrupted:
            recordingOffMetrics(.interrupted) { viewModel.recording.retry() }
        }
    }

    private func recordingOffMetrics(_ reason: RecordingOffMetricsView.Reason, onAction: @escaping () -> Void) -> some View {
        RecordingOffMetricsView(
            reason: reason,
            elapsedDisplay: viewModel.elapsedDisplay,
            isPaused: viewModel.isPaused,
            onAction: onAction
        )
    }

    @ViewBuilder
    private var centerView: some View {
        switch viewModel.phase {
        case .modeSelection:
            ModeView(
                onStart: { viewModel.startSelectedMatch(options: $0) },
                onSheetChange: { isSavedMatchSheetOpen = $0 }
            )
        case .playing:
            ScoreView(
                viewModel: viewModel.scoreVM,
                isDriver: viewModel.isDriver,
                isRecordingOff: viewModel.recordingState == .permissionOff,
                onExit: { viewModel.startNewMatch() }
            )
        case let .finished(session):
            MatchResultView(
                session: session,
                saveState: saveButtonState,
                onSave: { viewModel.saveCurrentMatch() },
                onRematch: { viewModel.restartMatch() },
                onBack: { viewModel.startNewMatch() }
            )
        }
    }

    private var saveButtonState: SaveButtonState {
        switch viewModel.saveAckState {
        case .idle: .idle
        case .pending: .pending
        case .waiting: .waiting
        case .succeeded: .saved
        case .failed: .failed
        }
    }
}
