import Foundation
import Testing
@testable import IronroadCore

@Suite("Screen reader pointer")
struct ScreenReaderPointerTests {
    private func isolatedDefaults() -> UserDefaults {
        let name = "ScreenReaderPointerTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test("a first launch with VoiceOver running shows the note")
    func showsOnFirstLaunchWithVoiceOver() {
        #expect(ScreenReaderPointer(defaults: isolatedDefaults()).shouldShow(screenReaderActive: true))
    }

    @Test("a launch without VoiceOver never shows it, and does not use up the note")
    func silentWithoutVoiceOver() {
        let pointer = ScreenReaderPointer(defaults: isolatedDefaults())
        #expect(!pointer.shouldShow(screenReaderActive: false))
        #expect(pointer.shouldShow(screenReaderActive: true))
    }

    @Test("once dismissed it stays dismissed across launches")
    func showsOnlyOnce() {
        let defaults = isolatedDefaults()
        ScreenReaderPointer(defaults: defaults).markShown()
        #expect(!ScreenReaderPointer(defaults: defaults).shouldShow(screenReaderActive: true))
    }

    @Test("the wording is the owner's")
    func wording() {
        #expect(ScreenReaderPointer.title == "Ironroad for VoiceOver")
        #expect(ScreenReaderPointer.message
            == "A VoiceOver-first version of Ironroad is on its way. This app is built for sighted play.")
    }
}
