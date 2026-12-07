import Foundation
import Testing
@testable import WorkoutShareUI

@MainActor
struct StickerShortcutHintTests {
    @Test
    func eligibilityEndsAfterThreePresentationsOrExplicitCompletion() {
        for count in 0 ..< 3 {
            #expect(StickerShortcutHint.shouldPresent(isFinished: false, presentationCount: count))
        }
        #expect(!StickerShortcutHint.shouldPresent(isFinished: false, presentationCount: 3))
        #expect(!StickerShortcutHint.shouldPresent(isFinished: false, presentationCount: 4))
        #expect(!StickerShortcutHint.shouldPresent(isFinished: true, presentationCount: 0))
    }

    @Test
    func presentationLimitPersistsAcrossInstances() throws {
        let suiteName = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        for _ in 0 ..< 3 {
            #expect(StickerShortcutHint(defaults: defaults).recordPresentationIfEligible())
        }
        #expect(!StickerShortcutHint(defaults: defaults).recordPresentationIfEligible())
    }

    @Test
    func completionPersistsBeforeFirstPresentation() throws {
        let suiteName = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        StickerShortcutHint(defaults: defaults).finish()

        #expect(!StickerShortcutHint(defaults: defaults).recordPresentationIfEligible())
    }
}
