import Foundation

/// The one-time note shown to a player who opens Ironroad with VoiceOver running:
/// the app is built for sighted play, and a VoiceOver-first version is planned
/// (owner decision, 4 October 2026). The app reads whether VoiceOver is running;
/// this type owns what happens next so it can be tested without a device.
public struct ScreenReaderPointer {
    public static let title = "Ironroad for VoiceOver"
    public static let message = "A VoiceOver-first version of Ironroad is on its way. This app is built for sighted play."
    public static let shownKey = "ironroad.screenReaderPointerShown"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// True only when VoiceOver is running and the note has not been dismissed before.
    public func shouldShow(screenReaderActive: Bool) -> Bool {
        screenReaderActive && !defaults.bool(forKey: Self.shownKey)
    }

    public func markShown() {
        defaults.set(true, forKey: Self.shownKey)
    }
}
