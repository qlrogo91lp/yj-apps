import Foundation
@testable import TennisCounter_Watch_App
import Testing

struct SavedMatchStoreTests {
    private let defaults = makeEmptyDefaults()
    private var store: SavedMatchStore {
        SavedMatchStore(defaults: defaults)
    }

    private func options(_ mode: MatchFormat = .oneSet, noAd: Bool = true, tie: Int? = 5, games: Int = 6, matchTie: Bool = false) -> MatchOptions {
        MatchOptions(mode: mode, noAdRule: noAd, tieBreakAt: tie, gameThreshold: games, matchTieBreak: matchTie)
    }

    /// 서로 다른 설정 다섯 개.
    private var five: [MatchOptions] {
        [options(), options(.bestOfThree, tie: 6, matchTie: true), options(tie: nil, games: 4), options(tie: 5, games: 5), options(noAd: false)]
    }

    private func rawEntries() -> [Any] {
        defaults.array(forKey: SavedMatchStore.storageKey) ?? []
    }

    private func rawEntry(_ changes: [String: Any] = [:], removing: [String] = []) -> [String: Any] {
        var entry: [String: Any] = [
            "id": UUID().uuidString, "mode": "one_set", "noAdRule": false, "tieBreakAt": 5, "gameThreshold": 6, "matchTieBreak": false,
        ]
        entry.merge(changes) { $1 }
        removing.forEach { entry[$0] = nil }
        return entry
    }

    // MARK: - 저장

    @Test func newInstall_hasNoMatches() {
        #expect(store.matches.isEmpty)
    }

    @Test func add_keepsEverySettingAfterRelaunch() {
        five.forEach { store.add($0) }
        #expect(SavedMatchStore(defaults: defaults).matches.map(\.options) == five)
    }

    @Test func add_returnsTheStoredMatch() throws {
        let added = try #require(store.add(options()))
        #expect(store.match(id: added.id) == added)
    }

    @Test func add_rejectsSameSettings() {
        store.add(options())
        #expect(store.add(options()) == nil)
        #expect(store.matches.count == 1)
    }

    @Test func add_fiveFiveAndSixSixAreDifferentMatches() {
        store.add(options(tie: 5))
        #expect(store.add(options(tie: 6)) != nil)
    }

    @Test func add_ignoresMatchTieBreakInOneSet() {
        store.add(options(.oneSet, matchTie: false))
        #expect(store.add(options(.oneSet, matchTie: true)) == nil)
        store.add(options(.bestOfThree, matchTie: false))
        #expect(store.add(options(.bestOfThree, matchTie: true)) != nil)
    }

    @Test func add_rejectsSixth() {
        five.forEach { store.add($0) }
        #expect(store.add(options(noAd: false, tie: nil)) == nil)
        #expect(store.matches.map(\.options) == five)
    }

    // MARK: - 고치기와 지우기

    @Test func update_keepsIdAndPosition() {
        five.prefix(3).forEach { store.add($0) }
        let ids = store.matches.map(\.id)
        #expect(store.update(id: ids[1], options: options(noAd: false)))
        #expect(store.matches.map(\.id) == ids)
        #expect(store.matches[1].options == options(noAd: false))
    }

    @Test func update_acceptsUnchangedSettings() throws {
        let added = try #require(store.add(options()))
        #expect(store.update(id: added.id, options: options()))
    }

    @Test func update_rejectsSettingsOfAnotherMatch() throws {
        store.add(options())
        let other = try #require(store.add(options(tie: 6)))
        #expect(!store.update(id: other.id, options: options()))
        #expect(store.match(id: other.id)?.options == options(tie: 6))
    }

    @Test func update_ofRemovedMatchDoesNotBringItBack() throws {
        let added = try #require(store.add(options()))
        store.remove(id: added.id)
        #expect(!store.update(id: added.id, options: options(tie: 6)))
        #expect(store.matches.isEmpty)
    }

    @Test func remove_deletesOnlyThatMatchAndMakesRoom() {
        five.forEach { store.add($0) }
        store.remove(id: store.matches[2].id)
        #expect(store.matches.map(\.options) == [five[0], five[1], five[3], five[4]])
        #expect(store.add(five[2]) != nil)
        #expect(store.matches.last?.options == five[2])
    }

    // MARK: - 다른 버전이 적은 값 읽기

    @Test func read_keepsMatchWithUnknownField() {
        defaults.set([rawEntry(["courtType": "clay"])], forKey: SavedMatchStore.storageKey)
        #expect(store.matches.map(\.options) == [options(noAd: false)])
    }

    @Test func update_keepsUnknownField() throws {
        defaults.set([rawEntry(["courtType": "clay"])], forKey: SavedMatchStore.storageKey)
        let id = try #require(store.matches.first?.id)
        store.update(id: id, options: options(tie: 6))
        #expect((rawEntries().first as? [String: Any])?["courtType"] as? String == "clay")
    }

    @Test func read_fillsMissingFieldsWithAppDefaults() {
        let keys = ["noAdRule", "tieBreakAt", "gameThreshold", "matchTieBreak"]
        defaults.set([rawEntry(removing: keys)], forKey: SavedMatchStore.storageKey)
        #expect(store.matches.map(\.options) == [options(noAd: true, tie: nil)])
    }

    /// 모르는 규칙을 다른 규칙으로 바꿔 시작하지 않는다. 보이지 않을 뿐 저장소에는 남는다.
    @Test(arguments: [["mode": "best_of_5"], ["gameThreshold": 8], ["tieBreakAt": 3]] as [[String: any Sendable]])
    func unknownValue_isHiddenButSurvivesEveryChange(changes: [String: any Sendable]) throws {
        let unknown = rawEntry(changes)
        defaults.set([unknown, rawEntry()], forKey: SavedMatchStore.storageKey)
        #expect(store.matches.count == 1)

        store.update(id: store.matches[0].id, options: options(tie: 6))
        let added = try #require(store.add(options(.bestOfThree)))
        store.remove(id: added.id)

        #expect(rawEntries().count == 2)
        #expect(try NSDictionary(dictionary: #require(rawEntries().first as? [String: Any])) == NSDictionary(dictionary: unknown))
    }

    @Test func malformedElement_doesNotHideOrEraseTheOthers() {
        defaults.set(["???", rawEntry()] as [Any], forKey: SavedMatchStore.storageKey)
        #expect(store.matches.count == 1)
        store.add(options(tie: 6))
        #expect(store.matches.count == 2)
        #expect(rawEntries().first as? String == "???")
    }
}
