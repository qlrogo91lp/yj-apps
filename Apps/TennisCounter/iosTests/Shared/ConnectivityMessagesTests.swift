import Foundation
@testable import TennisCounter
import Testing

struct ConnectivityMessagesTests {
    @Test func workoutEndMessageRoundTrips() {
        let id = UUID()
        let decoded = WorkoutEndMessage(from: WorkoutEndMessage(sessionId: id).toDictionary())
        #expect(decoded?.sessionId == id)
    }

    @Test func matchResetMessageRoundTrips() {
        let id = UUID()
        let decoded = MatchResetMessage(from: MatchResetMessage(sessionId: id).toDictionary())
        #expect(decoded?.sessionId == id)
    }

    @Test func workoutEndMessageRejectsMalformedSessionId() {
        #expect(WorkoutEndMessage(from: ["sessionId": "not-a-uuid"]) == nil)
    }

    @Test func matchSaveMessageRoundTripsThroughSaveDictionary() {
        let base = MatchEndMessage(
            sessionId: UUID(), result: "win", completedSets: [[6, 3]],
            startedAt: Date(timeIntervalSince1970: 1000), endedAt: Date(timeIntervalSince1970: 2000),
            durationSeconds: 1000, calories: 120, averageHeartRate: 130, mode: "oneSet", noAdRule: true
        )
        let decoded = MatchSaveMessage(from: MatchSaveMessage(base: base).toDictionary())
        #expect(decoded?.base.sessionId == base.sessionId)
        #expect(decoded?.base.result == "win")
        #expect(decoded?.base.completedSets == [[6, 3]])
    }

    @Test func matchSaveMessageRejectsMatchEndDictionary() {
        let base = MatchEndMessage(
            sessionId: UUID(), result: "win", completedSets: [],
            startedAt: Date(), endedAt: Date(),
            durationSeconds: 0, calories: 0, averageHeartRate: nil, mode: "oneSet", noAdRule: true
        )
        // toDictionary()는 type=matchEnd — matchSave 라우팅용 디코드는 거부해야 한다
        #expect(MatchSaveMessage(from: base.toDictionary()) == nil)
    }

    @Test func sessionStartMessageRoundTripsMatchId() {
        let matchId = UUID()
        let original = SessionStartMessage(
            sessionId: UUID(),
            matchId: matchId,
            options: MatchOptions(mode: .bestOfThree, noAdRule: true, noTieRule: false),
            workoutStartDate: Date(timeIntervalSince1970: 1_000_000)
        )
        guard let decoded = SessionStartMessage(from: original.toDictionary()) else {
            Issue.record("SessionStartMessage 파싱 실패")
            return
        }
        #expect(decoded.matchId == matchId)
        #expect(decoded.sessionId == original.sessionId)
    }

    /// 구버전 워치는 matchId 키를 보내지 않는다. 이때 파싱이 실패하면 세션 미러링이
    /// 통째로 깨지므로, nil로 읽히되 메시지 자체는 살아 있어야 한다.
    @Test func sessionStartMessageFromLegacyPayloadHasNilMatchId() {
        let legacy: [String: Any] = [
            "type": "sessionStart",
            "sessionId": UUID().uuidString,
            "mode": "one_set",
            "noAdRule": true,
            "noTieRule": false,
            "gameThreshold": 6,
            "workoutStartDate": 1_000_000.0,
        ]
        guard let decoded = SessionStartMessage(from: legacy) else {
            Issue.record("구버전 페이로드가 거부됨 — 세션 미러링이 깨진다")
            return
        }
        #expect(decoded.matchId == nil)
    }

    @Test func sessionStart_roundTripsMatchTieBreak() {
        let original = SessionStartMessage(
            sessionId: UUID(),
            options: MatchOptions(mode: .bestOfThree, noAdRule: true, noTieRule: false, matchTieBreak: true),
            workoutStartDate: Date(timeIntervalSince1970: 1_000_000)
        )
        guard let decoded = SessionStartMessage(from: original.toDictionary()) else {
            Issue.record("SessionStartMessage 파싱 실패")
            return
        }
        #expect(decoded.options.matchTieBreak == true)
    }

    @Test func sessionStart_withoutMatchTieBreakKeyDefaultsToFalse() {
        let legacy: [String: Any] = [
            "type": "sessionStart",
            "sessionId": UUID().uuidString,
            "mode": "best_of_3",
            "noAdRule": true,
            "noTieRule": false,
            "gameThreshold": 6,
            "workoutStartDate": 1_000_000.0,
        ]
        guard let decoded = SessionStartMessage(from: legacy) else {
            Issue.record("구버전 페이로드가 거부됨 — 세션 미러링이 깨진다")
            return
        }
        #expect(decoded.options.matchTieBreak == false)
    }

    // MARK: - 타이 시작 게임 (한쪽만 업데이트된 경우 포함)

    private func startPayload(tieBreakAt: Int?, gameThreshold: Int = 6) -> [String: Any] {
        SessionStartMessage(
            sessionId: UUID(),
            options: MatchOptions(mode: .oneSet, noAdRule: true, tieBreakAt: tieBreakAt, gameThreshold: gameThreshold)
        ).toDictionary()
    }

    /// 예전 버전이 보내는 메시지 — 새 키가 없다.
    private func legacyPayload(noTieRule: Bool, gameThreshold: Int) -> [String: Any] {
        [
            "type": "sessionStart", "sessionId": UUID().uuidString, "mode": "one_set",
            "noAdRule": true, "noTieRule": noTieRule, "gameThreshold": gameThreshold,
            "matchTieBreak": false, "workoutStartDate": 1_000_000.0,
        ]
    }

    @Test(arguments: [nil, 5, 6])
    func sessionStart_roundTripsTieBreakAt(tieBreakAt: Int?) {
        let decoded = SessionStartMessage(from: startPayload(tieBreakAt: tieBreakAt))
        #expect(decoded != nil)
        #expect(decoded?.options.tieBreakAt == tieBreakAt)
        #expect(decoded?.options.gameThreshold == 6)
    }

    @Test func sessionStart_tieAtFiveStillSendsLegacyKeys() {
        let payload = startPayload(tieBreakAt: 5)
        #expect(payload["noTieRule"] as? Bool == false)
        #expect(payload["gameThreshold"] as? Int == 6)
        #expect(payload["tieBreakAt"] as? Int == 5)
    }

    @Test func sessionStart_noTieSendsLegacyKeyOnly() {
        let payload = startPayload(tieBreakAt: nil)
        #expect(payload["noTieRule"] as? Bool == true)
        #expect(payload["tieBreakAt"] == nil)
    }

    @Test(arguments: [4, 5, 6])
    func sessionStart_fromLegacyPeerKeepsOldMeaning(games: Int) {
        let tie = SessionStartMessage(from: legacyPayload(noTieRule: false, gameThreshold: games))
        #expect(tie?.options.tieBreakAt == games)
        let noTie = SessionStartMessage(from: legacyPayload(noTieRule: true, gameThreshold: games))
        #expect(noTie != nil)
        #expect(noTie?.options.tieBreakAt == nil)
    }

    @Test(arguments: [0, 3, 7])
    func sessionStart_unknownTieBreakAtFallsBackToLegacyMeaning(value: Int) {
        var payload = legacyPayload(noTieRule: false, gameThreshold: 6)
        payload["tieBreakAt"] = value
        #expect(SessionStartMessage(from: payload)?.options.tieBreakAt == 6)
    }
}
