import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("Watch gear words")
struct WatchGearCopyTests {
    @Test("The Watch says what the iPhone's guide says about when gear counts")
    func whatCounts() {
        #expect(WatchGearCopy.whatCounts == "What you have on when your lifts arrive is what counts.")
        #expect(OutfitCopy.guide().contains { $0.hasSuffix(WatchGearCopy.whatCounts) })
        #expect(WatchGearCopy.whatCounts(for: "leather_hood") == WatchGearCopy.whatCounts)
        #expect(WatchGearCopy.whatCounts(for: nil) == WatchGearCopy.whatCounts)
        #expect(WatchGearCopy.whatCounts(for: "abbey_robe") == "What you have on when your mindful minutes arrive is what counts.")
        #expect(WatchGearCopy.whatCounts(for: "fellrunners_vest") == "What you have on when your activity arrives is what counts.")
    }

    @Test("A list that could not be read is never called empty")
    func finds() {
        #expect(WatchGearCopy.noFinds == "No saved finds here yet.")
        #expect(WatchGearCopy.findsNotRead == "Your finds couldn't be read. Refresh to try again.")
    }

    @Test("Every line is registered and passes the app's speech rule")
    func registered() {
        WatchGearCopy.registerDisplayStrings()
        let lines = DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "watchGear" }.map(\.text)
        #expect(lines.count == 8)
        for line in lines {
            #expect(DisplayCopyPolicy.violations(in: line, context: "watchGear").isEmpty, "\(line)")
            #expect(DeveloperWords.found(in: line).isEmpty, "\(line)")
        }
    }
}
