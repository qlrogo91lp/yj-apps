import ConnectivityCore
import Foundation
@testable import Hanjan
import SwiftData
import Testing

/// 끝난 기록의 장소 이름 채우기. 지도 서비스는 가짜로 바꾸고, 저장소는 메모리에만 둔다.
@MainActor struct PlaceNameFillerTests {
    private final class Geocoder {
        var result: String? = "성수동"
        var calls: [Double] = []
        /// 조회가 도는 동안 끼워 넣을 일.
        var during: (() async -> Void)?

        func name(latitude: Double, longitude _: Double) async -> String? {
            calls.append(latitude)
            await during?()
            await Task.yield()
            return result
        }
    }

    private let geocoder = Geocoder()
    private let container: ModelContainer
    private let defaults: UserDefaults
    private let filler: PlaceNameFiller

    private var context: ModelContext {
        container.mainContext
    }

    init() throws {
        container = try ModelContainer(for: Schema(HanjanSchema.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        defaults = try #require(UserDefaults(suiteName: "PlaceNameFillerTests.\(UUID())"))
        filler = PlaceNameFiller(lookup: geocoder.name, defaults: defaults)
    }

    @discardableResult
    private func record(at time: TimeInterval = 0, latitude: Double? = 37.5, placeName: String? = nil) throws -> SessionRecord {
        let value = SessionRecord(startedAt: Date(timeIntervalSince1970: time), endedAt: Date(timeIntervalSince1970: time + 1))
        value.latitude = latitude
        value.longitude = latitude.map { _ in 127 }
        value.placeName = placeName
        context.insert(value)
        try context.save()
        return value
    }

    @Test func fill_savesTheNameOfAnEndedRecord() async throws {
        let value = try record()
        await filler.fill(sessionId: value.id, in: context)
        #expect(value.placeName == "성수동")
    }

    @Test func fill_triesAgainAfterAFailure() async throws {
        let value = try record()
        geocoder.result = nil
        await filler.fill(sessionId: value.id, in: context)
        #expect(value.placeName == nil)
        geocoder.result = "성수동"
        await filler.fillRecent(in: context)
        #expect(value.placeName == "성수동")
        #expect(geocoder.calls.count == 2)
    }

    @Test func fill_keepsTheNameTheUserTyped() async throws {
        let value = try record(placeName: "단골집")
        await filler.fill(sessionId: value.id, in: context)
        #expect(value.placeName == "단골집")
        #expect(geocoder.calls.isEmpty)
    }

    @Test func fill_keepsTheNameTypedWhileLookingUp() async throws {
        let value = try record()
        geocoder.during = { value.placeName = "단골집" }
        await filler.fill(sessionId: value.id, in: context)
        #expect(value.placeName == "단골집")
    }

    @Test func fill_skipsARecordWithoutCoordinates() async throws {
        let value = try record(latitude: nil)
        await filler.fill(sessionId: value.id, in: context)
        #expect(value.placeName == nil)
        #expect(geocoder.calls.isEmpty)
    }

    @Test func fill_doesNothingWhenTheRecordIsDeletedWhileLookingUp() async throws {
        let value = try record()
        geocoder.during = { [context] in
            context.delete(value)
            try? context.save()
        }
        await filler.fill(sessionId: value.id, in: context)
        #expect(try context.fetch(FetchDescriptor<SessionRecord>()).isEmpty)
    }

    @Test func sameRecordAtTheSameTime_isLookedUpOnce() async throws {
        let value = try record()
        let first = Task { await filler.fill(sessionId: value.id, in: context) }
        let second = Task { await filler.name(for: value.id, latitude: 37.5, longitude: 127) }
        await first.value
        let name = await second.value
        #expect(name == "성수동")
        #expect(geocoder.calls.count == 1)
    }

    @Test func fillRecent_looksUpOnlyTheThreeNewestRecords() async throws {
        for index in 1 ... 4 {
            try record(at: Double(index * 100), latitude: Double(index))
        }
        await filler.fillRecent(in: context)
        #expect(geocoder.calls == [4, 3, 2])
    }

    // MARK: - 종료 경로

    private final class Clock {
        var now = Date(timeIntervalSince1970: 100)
    }

    /// 앱과 같은 방식으로 저장소의 알림을 채우기에 잇고, 좌표가 있는 진행 중 술자리를 만든다.
    private func startedStore(_ clock: Clock, drinks: Bool, ended: @escaping (UUID) -> Void) throws -> (PhoneSessionStore, UUID) {
        let store = PhoneSessionStore(connectivity: ConnectivityService(), archive: SessionArchive(context: context, defaults: defaults),
                                      settings: AppSettings(defaults: defaults), now: { clock.now }, defaults: defaults,
                                      reminder: NoReminder())
        store.onRecordEnded = ended
        var live = session(100)
        live.latitude = 37.5; live.longitude = 127
        if drinks { live.ledger.add(entry(100, sessionId: live.id)) }
        store.receive(live)
        return (store, live.id)
    }

    private struct NoReminder: ReviewScheduling {
        func cancel(sessionId _: UUID) {}

        func schedule(sessionId _: UUID, endedAt _: Date) {}
    }

    private enum Ending: CaseIterable {
        case phone, watch, automatic
    }

    @Test func everyWayOfEnding_reportsTheRecord() throws {
        for ending in Ending.allCases {
            let clock = Clock()
            var reported: [UUID] = []
            let (store, id) = try startedStore(clock, drinks: true) { reported.append($0) }
            #expect(reported.isEmpty)
            switch ending {
            case .phone: store.end()
            case .watch: store.receiveEnd(SessionEndMessage(sessionId: id, endedAt: clock.now))
            case .automatic:
                clock.now += LiveSession.autoEndInterval
                store.tick()
            }
            #expect(reported == [id], "\(ending)")
            clock.now += 1
        }
    }

    @Test func endingWithoutADrink_reportsNothing() throws {
        var reported: [UUID] = []
        let (store, _) = try startedStore(Clock(), drinks: false) { reported.append($0) }
        store.end()
        #expect(reported.isEmpty)
    }

    /// 사용자가 일부러 비운 이름(빈 문자열)은 다시 채우지 않는다.
    @Test func fill_leavesANameTheUserCleared() async throws {
        let value = try record(placeName: "성수동")
        try RecordStore(context: context).saveReview(value, condition: nil, companions: [], placeName: " ", memo: "")
        #expect(value.placeName == "")
        await filler.fill(sessionId: value.id, in: context)
        await filler.fillRecent(in: context)
        #expect(value.placeName == "")
        #expect(geocoder.calls.isEmpty)
    }

    /// 회고 화면이 찾아서 보여 준 이름을 지우고 저장해도 비운 것이다.
    @Test func review_clearingAnOfferedName_staysEmpty() throws {
        let value = try record()
        let store = RecordStore(context: context)
        try store.saveReview(value, condition: nil, companions: [], placeName: "", memo: "", placeWasShown: true)
        #expect(value.placeName == "")
    }

    @Test func review_withNoPlaceEverShown_staysUnset() throws {
        let value = try record()
        try RecordStore(context: context).saveReview(value, condition: 3, companions: [], placeName: "", memo: "")
        #expect(value.placeName == nil)
    }
}
