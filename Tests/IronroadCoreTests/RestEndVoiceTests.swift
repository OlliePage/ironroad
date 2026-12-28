import Foundation
import Testing

@testable import IronroadCore

@Suite("Who says that rest is over")
struct RestEndVoiceTests {
    struct Case: Sendable {
        let secondsLeft: Double, voice: RestEndVoice
        var isActive = false, isShown = true
    }

    /// Of a rest that ends at 18:02:30, with the app able to stay awake for 30 seconds.
    @Test("The panel if the app can stay awake until then, else the notice, and nobody in the app", arguments: [
        Case(secondsLeft: 150, voice: .notice), Case(secondsLeft: 29, voice: .notice), Case(secondsLeft: 28, voice: .panel),
        Case(secondsLeft: 25, voice: .notice, isShown: false), Case(secondsLeft: 25, voice: .none, isActive: true), Case(secondsLeft: 0, voice: .none),
    ])
    func voice(_ of: Case) {
        let end = Date(timeIntervalSince1970: 1_798_394_550)
        #expect(RestEndVoice.choose(endsAt: end, now: end - of.secondsLeft, appIsActive: of.isActive, panelIsShown: of.isShown, awakeFor: 30) == of.voice)
        #expect(RestEndVoice.choose(endsAt: nil, now: end, appIsActive: false, panelIsShown: true, awakeFor: 30) == .none)
    }

    @Test("Nobody here while the Watch is heard, because it taps the wrist", arguments: [2.0, 30, 150], [true, false])
    func watchIsHeard(secondsLeft: Double, panelIsShown: Bool) {
        let end = Date(timeIntervalSince1970: 1_798_394_550)
        #expect(RestEndVoice.choose(endsAt: end, now: end - secondsLeft, appIsActive: false, panelIsShown: panelIsShown, awakeFor: 30,
                                    watchIsHeard: true) == .none)
    }
}
