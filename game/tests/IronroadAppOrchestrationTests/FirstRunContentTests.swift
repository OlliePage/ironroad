import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("First-run content")
struct FirstRunContentTests {
    @Test("Three taps are one session, and take Chest from 1 to 17")
    func lift() {
        var lift = FirstRunLift()
        var levels = [lift.level], hints = [lift.hint]
        for _ in 0..<3 { lift.tap(); lift.finishPress(); levels.append(lift.level); hints.append(lift.hint) }
        #expect(levels == [1, 9, 13, 17])
        #expect(hints == ["Tap the bar", "And again", "And again", "That was one session"])
        #expect(lift.isDone)
        lift.tap()
        #expect(lift == FirstRunLift())
    }

    @Test("Quick taps wait their turn, and none is lost or one too many")
    func quickTaps() {
        var lift = FirstRunLift()
        lift.tap()
        #expect(lift.setsDone == 0 && lift.hint == "Tap the bar", "the set counts when the bar is up again")
        for _ in 0..<5 { lift.tap() }
        #expect(lift.waiting == 3)
        lift.finishPress()
        lift.tap()
        #expect(lift.setsDone == 1 && lift.waiting == 2)
        for _ in 0..<4 { lift.finishPress() }
        #expect(lift.isDone && lift.waiting == 0)
    }

    @Test("Weight moves by half a kilo and stays within what the server takes")
    func weight() {
        var weight = FirstRunWeight()
        #expect(weight.figure == "78.0")
        weight.heavier()
        #expect(weight.figure == "78.5")
        weight.lighter(); weight.lighter()
        #expect(weight.figure == "77.5")
        weight.set(81.3)
        #expect(weight.kilograms == 81.5)
        weight.set(12)
        #expect(weight.kilograms == BodyMass.minimumKilograms)
        #expect(!weight.canGoLighter)
        weight.set(400)
        #expect(weight.kilograms == BodyMass.maximumKilograms)
        #expect(!weight.canGoHeavier)
        weight.set(.nan)
        #expect(BodyMass.validate(kilograms: weight.kilograms))
    }

    @Test("The slider only offers weights the server takes")
    func slider() {
        #expect(FirstRunWeight.range.contains(FirstRunWeight.sliderRange.lowerBound))
        #expect(FirstRunWeight.range.contains(FirstRunWeight.sliderRange.upperBound))
    }

    @Test("The last screen names the day a person would", arguments: [
        (0, "Today's session counts"), (1, "Yesterday's session counts"),
        (3, "Wednesday's session counts"), (6, "Sunday's session counts"),
        (7, "Your last session counts"), (13, "Your last session counts"),
    ])
    func headline(daysAgo: Int, expected: String) {
        // Saturday 26 December 2026, noon in London.
        let now = Date(timeIntervalSince1970: 1_798_286_400)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        calendar.locale = Locale(identifier: "en_GB")
        let session = FirstRunSession(title: "Full Body", endedAt: now.addingTimeInterval(-86_400 * Double(daysAgo)),
                                      xp: 1, gains: [])
        #expect(session.headline(now: now, calendar: calendar) == expected)
    }

    @Test("At most eight tiles, the highest level first")
    func tiles() {
        let gains = Skill.allCases.enumerated().map { index, skill in
            FirstRunSession.SkillGain(skill: skill, from: 1, to: index % 12 + 2, progress: 0)
        }
        let shown = FirstRunSession(title: "", endedAt: .now, xp: 0, gains: gains).gains
        #expect(shown.count == 8)
        #expect(shown.map(\.to) == shown.map(\.to).sorted(by: >))
    }

    @Test("The gate says why it is shut, in the words Ollie approved")
    func shutGate() {
        #expect(FirstRunCopy.gateShutTitle == "THE ROAD BEYOND IS BEING BUILT.")
        #expect(FirstRunCopy.gateShutLine == "Every level you earn now comes with you.")
    }

    @Test("The words to send are the words on the screen")
    func message() {
        #expect(FirstRunCopy.waitingMessage(["amber", "otter"]) == "Let me into Ironroad: amber otter")
    }
}
