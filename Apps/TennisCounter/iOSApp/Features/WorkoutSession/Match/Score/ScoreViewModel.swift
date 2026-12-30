import Combine
import Foundation

@MainActor
final class ScoreViewModel: ObservableObject {
    @Published private(set) var options: MatchOptions

    @Published var score = Score()
    @Published var myGameScore: Int = 0
    @Published var yourGameScore: Int = 0
    @Published var mySetScore: Int = 0
    @Published var yourSetScore: Int = 0
    @Published var currentSetNumber: Int = 1
    @Published var completedSets: [(my: Int, your: Int)] = []
    @Published private(set) var matchResult: MatchResult?

    /// 포인트 하나마다 쌓이는 경기 전체 상태. 게임·세트 경계를 넘어 되돌리기 위해
    /// Score뿐 아니라 게임·세트 스코어와 완료 세트까지 함께 봉인한다.
    private struct Snapshot {
        let score: Score.Snapshot
        let myGameScore: Int
        let yourGameScore: Int
        let mySetScore: Int
        let yourSetScore: Int
        let currentSetNumber: Int
        let completedSets: [(my: Int, your: Int)]
        let tieBreakInProgress: Bool
        let matchTieBreakInProgress: Bool
        let matchResult: MatchResult?
    }

    private var snapshots: [Snapshot] = []
    private let undoGuardInterval: TimeInterval
    private let now: () -> Date
    private var lastUndoAt: Date?

    var isMatchOver: Bool {
        matchResult != nil
    }

    var didWin: Bool {
        matchResult == .win
    }

    var isTieBreak: Bool {
        score.gameMode == .tieBreak
    }

    var isMatchTieBreakShown: Bool {
        score.gameMode == .tieBreak && myGameScore == 0 && yourGameScore == 0
    }

    var canUndo: Bool {
        !snapshots.isEmpty
    }

    /// undo 연타가 득점으로 떨어지지 않게, undo 직후 짧은 시간 득점 입력을 무시한다.
    private var isWithinUndoGuard: Bool {
        guard let lastUndoAt else { return false }
        return now().timeIntervalSince(lastUndoAt) < undoGuardInterval
    }

    var hasProgress: Bool {
        myGameScore > 0 || yourGameScore > 0 ||
            mySetScore > 0 || yourSetScore > 0 ||
            !completedSets.isEmpty ||
            canUndo
    }

    /// 시작 직후 0:0을 제외하고 세트·게임·현재 포인트까지 모두 같을 때만 무승부로 끝낸다.
    var canFinishAsDraw: Bool {
        !isMatchOver &&
            mySetScore == yourSetScore &&
            myGameScore == yourGameScore &&
            score.myDisplayScore == score.yourDisplayScore &&
            (myGameScore > 0 || !completedSets.isEmpty)
    }

    func finishAsDraw() {
        guard canFinishAsDraw else { return }
        // 진행 중 세트도 저장해야 5:5가 결과·전송·기록에서 사라지지 않는다.
        // 매치 TB 중엔 게임 스코어가 0:0으로 고정되어 있어 타이브레이크 점수를 따로 본다.
        if matchTieBreakInProgress {
            if score.myTieBreak > 0 {
                completedSets.append((my: score.myTieBreak, your: score.yourTieBreak))
            }
        } else if myGameScore > 0 {
            completedSets.append((my: myGameScore, your: yourGameScore))
        }
        matchResult = .draw
    }

    private var tieBreakInProgress = false
    private var matchTieBreakInProgress = false
    private var cancellables = Set<AnyCancellable>()

    var onStateChanged: (() -> Void)?

    init(
        options: MatchOptions = MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false),
        undoGuardInterval: TimeInterval = 0.4,
        now: @escaping () -> Date = Date.init
    ) {
        self.options = options
        self.undoGuardInterval = undoGuardInterval
        self.now = now
        score.noAdRule = options.noAdRule

        score.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }

    func addPoint(_ side: PlayerSide) {
        guard !isMatchOver else { return }
        guard !isWithinUndoGuard else { return }
        snapshots.append(captureSnapshot())
        let gameWon = score.addPoint(side)
        if let winner = gameWon { finishGame(winner: winner) }
        onStateChanged?()
    }

    /// 경기 시작까지 되돌린다 — 게임·세트 경계를 넘는다.
    func undo() {
        lastUndoAt = now()
        guard let snapshot = snapshots.popLast() else { return }
        apply(snapshot)
        onStateChanged?()
    }

    func applyManualEdit(_ side: PlayerSide, increment: Bool) {
        guard !isMatchOver else { return }
        switch score.manualEdit(side, increment: increment) {
        case .unchanged:
            return
        case let .changed(winner):
            snapshots.removeAll()
            if let winner { finishGame(winner: winner) }
            onStateChanged?()
        }
    }

    private func finishGame(winner: PlayerSide) {
        if matchTieBreakInProgress {
            finalizeMatchTieBreak(winner: winner)
        } else {
            if winner == .me { myGameScore += 1 } else { yourGameScore += 1 }
            score.resetData()
            checkSetUpdate()
        }
    }

    func resetAll(options: MatchOptions) {
        self.options = options
        myGameScore = 0
        yourGameScore = 0
        mySetScore = 0
        yourSetScore = 0
        currentSetNumber = 1
        completedSets = []
        matchResult = nil
        tieBreakInProgress = false
        matchTieBreakInProgress = false
        snapshots.removeAll()
        lastUndoAt = nil
        score.noAdRule = options.noAdRule
        score.resetData()
    }

    func applyRemoteState(_ state: ScoreState) {
        myGameScore = state.myGameScore
        yourGameScore = state.yourGameScore
        mySetScore = state.mySetScore
        yourSetScore = state.yourSetScore
        completedSets = state.completedSets.map { (my: $0[0], your: $0[1]) }
        score.applyRemote(myScore: state.myScore, yourScore: state.yourScore, isTieBreak: state.isTieBreak)
        tieBreakInProgress = state.isTieBreak
        // mirror 측은 스스로 되돌릴 수 없다 — 권한은 driver에 있다.
        snapshots.removeAll()
    }

    func makeScoreState() -> ScoreState {
        let myS = score.gameMode == .tieBreak ? score.myTieBreak : score.myScore
        let yourS = score.gameMode == .tieBreak ? score.yourTieBreak : score.yourScore
        return ScoreState(
            myScore: myS, yourScore: yourS,
            myGameScore: myGameScore, yourGameScore: yourGameScore,
            mySetScore: mySetScore, yourSetScore: yourSetScore,
            completedSets: completedSets.map { [$0.my, $0.your] },
            isTieBreak: score.gameMode == .tieBreak
        )
    }

    // MARK: - Private

    private func captureSnapshot() -> Snapshot {
        Snapshot(
            score: score.makeSnapshot(),
            myGameScore: myGameScore,
            yourGameScore: yourGameScore,
            mySetScore: mySetScore,
            yourSetScore: yourSetScore,
            currentSetNumber: currentSetNumber,
            completedSets: completedSets,
            tieBreakInProgress: tieBreakInProgress,
            matchTieBreakInProgress: matchTieBreakInProgress,
            matchResult: matchResult
        )
    }

    private func apply(_ snapshot: Snapshot) {
        score.restore(snapshot.score)
        myGameScore = snapshot.myGameScore
        yourGameScore = snapshot.yourGameScore
        mySetScore = snapshot.mySetScore
        yourSetScore = snapshot.yourSetScore
        currentSetNumber = snapshot.currentSetNumber
        completedSets = snapshot.completedSets
        tieBreakInProgress = snapshot.tieBreakInProgress
        matchTieBreakInProgress = snapshot.matchTieBreakInProgress
        matchResult = snapshot.matchResult
    }

    /// 매치 타이브레이크(3세트 대체 10점)의 승자를 정한다. 게임 스코어는 올리지 않고
    /// 완료 세트에 타이브레이크 점수를 그대로 기록한다 (예: 10-7).
    private func finalizeMatchTieBreak(winner: PlayerSide) {
        let my = score.myTieBreak, your = score.yourTieBreak
        score.resetData()
        completedSets.append((my: my, your: your))
        if winner == .me { mySetScore += 1 } else { yourSetScore += 1 }
        matchTieBreakInProgress = false
        matchResult = winner == .me ? .win : .loss
    }

    private func checkSetUpdate() {
        let threshold = options.gameThreshold
        let my = myGameScore, your = yourGameScore

        if tieBreakInProgress {
            let tie = options.tieBreakAt ?? threshold
            if (my == tie + 1 && your == tie) || (your == tie + 1 && my == tie) {
                tieBreakInProgress = false
                finalizeSet(winner: my > your ? .me : .opponent)
            }
            return
        }

        if let tie = options.tieBreakAt, my == tie, your == tie {
            score.setTieBreakMode()
            tieBreakInProgress = true
            return
        }

        if options.noTieRule, my == threshold, your == threshold {
            completedSets.append((my: my, your: your))
            matchResult = .draw
            return
        }

        let maxG = max(my, your), minG = min(my, your)
        guard maxG >= threshold, (maxG - minG) >= 2 else { return }
        finalizeSet(winner: my > your ? .me : .opponent)
    }

    private func finalizeSet(winner: PlayerSide) {
        completedSets.append((my: myGameScore, your: yourGameScore))
        if winner == .me { mySetScore += 1 } else { yourSetScore += 1 }
        myGameScore = 0
        yourGameScore = 0
        currentSetNumber += 1

        if mySetScore >= options.mode.setsToWin {
            matchResult = .win
        } else if yourSetScore >= options.mode.setsToWin {
            matchResult = .loss
        } else if options.matchTieBreak, options.mode == .bestOfThree,
                  mySetScore == yourSetScore, mySetScore == options.mode.setsToWin - 1
        {
            score.setTieBreakMode(target: Score.matchTieBreakTarget)
            matchTieBreakInProgress = true
        }
    }
}
