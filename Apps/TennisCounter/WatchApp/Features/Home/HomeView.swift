import SwiftUI
import WorkoutCore

struct HomeView: View {
    @State private var navigateToWorkout = false
    @State private var remoteSession: SessionStartMessage?
    /// 운동을 시작하면 건강 권한 창이 뜬다. 이미 답한 사람에게는 false 라 화면이 그대로다.
    @State private var willAskPermission = false
    @Environment(\.scenePhase) private var scenePhase
    private let connectivity = MatchConnectivity.shared

    var body: some View {
        NavigationStack {
            VStack(spacing: willAskPermission ? 10 : 16) {
                Spacer()
                VStack(spacing: 4) {
                    Text(verbatim: "Ralli")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(.green)
                        .italic()
                    Text(verbatim: "Tennis Counter")
                        .font(.system(size: 14, weight: .semibold))
                }
                Button {
                    guard !navigateToWorkout else { return }
                    connectivity.receivedSessionStart = nil
                    connectivity.receivedWorkoutEnd = nil
                    connectivity.receivedMatchEnd = nil
                    connectivity.receivedMatchSaveResult = nil
                    navigateToWorkout = true
                } label: {
                    Text(String(localized: "watch_start_workout"))
                        .font(.system(size: 16, weight: .bold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)

                if willAskPermission { PermissionHint() }

                Spacer()
            }
            .padding()
            .navigationDestination(isPresented: $navigateToWorkout) {
                WorkoutSessionView(remoteSession: remoteSession)
            }
        }
        .task(id: navigateToWorkout) { await checkPermission() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await checkPermission() } }
        }
        .onReceive(connectivity.$receivedSessionStart.compactMap(\.self)) { msg in
            guard !navigateToWorkout else { return }
            remoteSession = msg
            connectivity.receivedSessionStart = nil
            connectivity.receivedWorkoutEnd = nil
            connectivity.receivedMatchEnd = nil
            connectivity.receivedMatchSaveResult = nil
            navigateToWorkout = true
        }
    }

    private func checkPermission() async {
        willAskPermission = await WorkoutSessionService(configuration: .tennis).shouldRequestAuthorization()
    }
}

#Preview {
    HomeView()
}
