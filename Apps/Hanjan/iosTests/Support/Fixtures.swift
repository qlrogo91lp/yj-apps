import Foundation
@testable import Hanjan

func entry(
    _ time: TimeInterval = 0,
    kind: DrinkKind = DrinkPresets.soju,
    toast: Bool = false,
    source: DrinkEntry.Source = .phone,
    sessionId: UUID = UUID()
) -> DrinkEntry {
    DrinkEntry(
        id: UUID(),
        sessionId: sessionId,
        kindId: kind.id,
        kindName: kind.name,
        alcoholGrams: toast ? 0 : kind.alcoholGrams,
        loggedAt: Date(timeIntervalSince1970: time),
        source: source,
        isToastOnly: toast
    )
}

func session(_ time: TimeInterval = 0) -> LiveSession {
    LiveSession(id: UUID(), startedAt: Date(timeIntervalSince1970: time), limit: 8, currentKindId: DrinkPresets.soju.id)
}

/// 순서를 섞는 테스트가 실패했을 때 같은 순서로 다시 돌릴 수 있게 씨앗을 고정한다.
struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state ^ (state >> 33)
    }
}
