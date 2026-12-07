import Foundation

/// Tracks whether the app should still introduce its sticker-copy shortcut.
@MainActor
public struct StickerShortcutHint {
    private static let presentationCountKey = "workoutShare.stickerShortcutHint.presentationCount"
    private static let finishedKey = "workoutShare.stickerShortcutHint.finished"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    static func shouldPresent(isFinished: Bool, presentationCount: Int) -> Bool {
        !isFinished && presentationCount < 3
    }

    func recordPresentationIfEligible() -> Bool {
        let count = defaults.integer(forKey: Self.presentationCountKey)
        guard Self.shouldPresent(isFinished: defaults.bool(forKey: Self.finishedKey),
                                 presentationCount: count) else { return false }
        defaults.set(count + 1, forKey: Self.presentationCountKey)
        return true
    }

    /// Call when the shortcut runs or the user opens the Shortcuts link.
    public func finish() {
        defaults.set(true, forKey: Self.finishedKey)
    }
}
