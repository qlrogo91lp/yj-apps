import Combine
import SwiftUI

class ScoreViewModel: ObservableObject {
    @Published var score = Score()
    @Published var myGameScore: Int = 0
    @Published var yourGameScore: Int = 0
    @Published var mySetScore: Int = 0
    @Published var yourSetScore: Int = 0
    @Published var completedSets: [SetScore] = []

    @Published private(set) var options: MatchOptions
    var onMatchFinished: ((MatchResult, [SetScore]) -> Void)?

    /// 포인트 하나마다 쌓이는 경기 전체 상태. 게임·세트 경계를 넘어 되돌리기 위해
    /// Score뿐 아니라 게임·세트 스코어와 완료 세트까지 함께 봉인한다.
    private struct Snapshot {
        let score: Score.Snapshot
        let myGameScore: Int
        let yourGameScore: Int
        let mySetScore: Int
        let yourSetScore: Int
        let completedSets: [SetScore]
        let tieBreakInProgress: Bool
        let matchTieBreakInProgress: Bool
        let matchResult: MatchResult?
    }

    private var snapshots: [Snapshot] = []
    private var tieBreakInProgress: Bool = false
    private var matchTieBreakInProgress: Bool = false
    private var matchResult: MatchResult?
    private var cancellables = Set<AnyCancellable>()
    private let haptics: MatchHapticsPlaying
    private let undoGuardInterval: TimeInterval
    private let now: () -> Date
    private var lastUndoAt: Date?

    var onStateChanged: (() -> Void)?

    /// undo 연타가 득점으로 떨어지지 않게, undo 직후 짧은 시간 득점 입력을 무시한다.
    private var isWithinUndoGuard: Bool {
        guard let lastUndoAt else { return false }
        return now().timeIntervalSince(lastUndoAt) < undoGuardInterval
    }

    var isMatchTieBreakShown: Bool {
        score.gameMode == .tieBreak && myGameScore == 0 && yourGameScore == 0
    }

    var canUndo: Bool {
        !snapshots.isEmpty
    }

    /// 아직 한 점도 나지 않은 0:0. 입력을 따라가기만 하는 mirror 에서도 맞게 점수로 판단한다.
    var isBeforeFirstPoint: Bool {
        score.myScore == 0 && score.yourScore == 0 && score.myTieBreak == 0 && score.yourTieBreak == 0
            && myGameScore == 0 && yourGameScore == 0 && completedSets.isEmpty && mySetScore == 0 && yourSetScore == 0
    }

    /// 시작 직후 0:0을 제외하고 세트·게임·현재 포인트까지 모두 같을 때만 무승부로 끝낸다.
    var canFinishAsDraw: Bool {
        matchResult == nil &&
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
                completedSets.append(SetScore(my: score.myTieBreak, your: score.yourTieBreak))
            }
        } else if myGameScore > 0 {
            completedSets.append(SetScore(my: myGameScore, your: yourGameScore))
        }
        matchResult = .draw
        haptics.play(.matchFinished(.draw))
        onMatchFinished?(.draw, completedSets)
    }

    init(
        options: MatchOptions,
        haptics: MatchHapticsPlaying = MatchHaptics(),
        undoGuardInterval: TimeInterval = 0.4,
        now: @escaping () -> Date = Date.init
    ) {
        self.options = options
        self.haptics = haptics
        self.undoGuardInterval = undoGuardInterval
        self.now = now
        score.noAdRule = options.noAdRule

        score.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }

    func addPoint(_ side: PlayerSide) {
        guard matchResult == nil else { return }
        guard !isWithinUndoGuard else { return }
        snapshots.append(captureSnapshot())
        var event: MatchHapticEvent = .point
        if let winner = score.addPoint(side) {
            if matchTieBreakInProgress {
                event = finalizeMatchTieBreak(winner: winner)
            } else {
                withAnimation(.bouncy) {
                    if side == .me { myGameScore += 1 } else { yourGameScore += 1 }
                }
                score.reset()
                // 게임 → 세트 → 매치가 한 포인트에 겹칠 수 있다. 가장 상위 이벤트 하나만 울린다.
                event = checkSetUpdate() ?? .gameWon
            }
        }
        haptics.play(event)
        onStateChanged?()
    }

    /// 경기 시작까지 되돌린다 — 게임·세트 경계를 넘는다.
    func undo() {
        lastUndoAt = now()
        guard let snapshot = snapshots.popLast() else { return }
        apply(snapshot)
        haptics.play(.undo)
        onStateChanged?()
    }

    func makeScoreState() -> ScoreState {
        let myScore = score.gameMode == .tieBreak ? score.myTieBreak : score.myScore
        let yourScore = score.gameMode == .tieBreak ? score.yourTieBreak : score.yourScore
        return ScoreState(
            myScore: myScore, yourScore: yourScore,
            myGameScore: myGameScore, yourGameScore: yourGameScore,
            mySetScore: mySetScore, yourSetScore: yourSetScore,
            completedSets: completedSets.map { [$0.my, $0.your] },
            isTieBreak: score.gameMode == .tieBreak
        )
    }

    func resetAll(options: MatchOptions) {
        self.options = options
        myGameScore = 0
        yourGameScore = 0
        mySetScore = 0
        yourSetScore = 0
        completedSets = []
        tieBreakInProgress = false
        matchTieBreakInProgress = false
        matchResult = nil
        snapshots.removeAll()
        lastUndoAt = nil
        score.noAdRule = options.noAdRule
        score.reset()
    }

    func applyRemoteState(_ state: ScoreState) {
        myGameScore = state.myGameScore
        yourGameScore = state.yourGameScore
        mySetScore = state.mySetScore
        yourSetScore = state.yourSetScore
        completedSets = state.completedSets.map { SetScore(my: $0[0], your: $0[1]) }
        score.applyRemote(myScore: state.myScore, yourScore: state.yourScore, isTieBreak: state.isTieBreak)
        tieBreakInProgress = state.isTieBreak
        // mirror 측은 스스로 되돌릴 수 없다 — 권한은 driver에 있다.
        snapshots.removeAll()
    }

    private func captureSnapshot() -> Snapshot {
        Snapshot(
            score: score.makeSnapshot(),
            myGameScore: myGameScore,
            yourGameScore: yourGameScore,
            mySetScore: mySetScore,
            yourSetScore: yourSetScore,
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
        completedSets = snapshot.completedSets
        tieBreakInProgress = snapshot.tieBreakInProgress
        matchTieBreakInProgress = snapshot.matchTieBreakInProgress
        matchResult = snapshot.matchResult
    }

    /// 매치 타이브레이크(3세트 대체 10점)의 승자를 정한다. 기존 `finalizeSet`처럼
    /// `onMatchFinished`·햅틱 이벤트를 정확히 한 번 반환한다.
    private func finalizeMatchTieBreak(winner: PlayerSide) -> MatchHapticEvent {
        let my = score.myTieBreak, your = score.yourTieBreak
        score.reset()
        completedSets.append(SetScore(my: my, your: your))
        if winner == .me { mySetScore += 1 } else { yourSetScore += 1 }
        matchTieBreakInProgress = false
        let result: MatchResult = winner == .me ? .win : .loss
        matchResult = result
        onMatchFinished?(result, completedSets)
        return .matchFinished(result)
    }

    /// 세트·매치 판정. 세트나 매치가 끝났으면 그 이벤트를, 아니면 nil 을 돌려준다.
    /// 타이브레이크 진입은 nil — 게임 획득 햅틱으로 충분하다 (2026-09-07 보류 결정).
    private func checkSetUpdate() -> MatchHapticEvent? {
        let threshold = options.gameThreshold
        let my = myGameScore, your = yourGameScore

        if tieBreakInProgress {
            let tie = options.tieBreakAt ?? threshold
            if (my == tie + 1 && your == tie) || (your == tie + 1 && my == tie) {
                tieBreakInProgress = false
                let winner: PlayerSide = my > your ? .me : .opponent
                return finalizeSet(winner: winner)
            }
            return nil
        }

        if let tie = options.tieBreakAt, my == tie, your == tie {
            score.setTieBreakMode()
            tieBreakInProgress = true
            return nil
        }

        if options.noTieRule, my == threshold, your == threshold {
            completedSets.append(SetScore(my: my, your: your))
            matchResult = .draw
            onMatchFinished?(.draw, completedSets)
            return .matchFinished(.draw)
        }

        let maxG = max(my, your), minG = min(my, your)
        guard maxG >= threshold, (maxG - minG) >= 2 else { return nil }
        return finalizeSet(winner: my > your ? .me : .opponent)
    }

    private func finalizeSet(winner: PlayerSide) -> MatchHapticEvent {
        completedSets.append(SetScore(my: myGameScore, your: yourGameScore))
        if winner == .me { mySetScore += 1 } else { yourSetScore += 1 }
        myGameScore = 0
        yourGameScore = 0

        let setsToWin = options.mode.setsToWin
        if mySetScore >= setsToWin {
            matchResult = .win
            onMatchFinished?(.win, completedSets)
            return .matchFinished(.win)
        } else if yourSetScore >= setsToWin {
            matchResult = .loss
            onMatchFinished?(.loss, completedSets)
            return .matchFinished(.loss)
        } else if options.matchTieBreak, options.mode == .bestOfThree,
                  mySetScore == yourSetScore, mySetScore == setsToWin - 1
        {
            score.setTieBreakMode(target: Score.matchTieBreakTarget)
            matchTieBreakInProgress = true
        }
        return .setWon
    }
}
