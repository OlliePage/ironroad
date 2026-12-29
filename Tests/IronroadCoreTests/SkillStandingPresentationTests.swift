import Foundation
import Testing
@testable import IronroadCore

@Suite("Skill standing presentation")
struct SkillStandingPresentationTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("Current grace is safe until its exact canonical deadline")
    func graceBoundary() {
        let date = now.addingTimeInterval(86_401)
        let safe = make(date: date)
        #expect(safe.decay.value == "Safe")
        #expect(safe.decay.caption == "2 days until atrophy")
        let decaying = make(date: now)
        #expect(decaying.decay.value == "In atrophy")
        #expect(decaying.decay.caption == "1,234 XP lost")
    }

    @Test("Only Settings pause takes precedence; missing metadata remains unknown")
    func pauseAndUnknown() {
        #expect(make(date: now, paused: true).decay.value == "Paused")
        let unknown = SkillStandingPresentation(level: 12, best: nil, peakLevel: nil, decayedXP: nil,
            decayStartsAt: nil, decayClockIsKnown: false, isPaused: false, now: now)
        #expect(unknown.peak.value == "—")
        #expect(unknown.memory.value == "—")
        #expect(unknown.decay.value == "—")
        #expect(make(date: nil).decay.caption == "No training yet")
    }

    @Test("Memory uses permanent level and known peak, not cumulative decay or a fight level")
    func memoryAndPeak() {
        let below = make(date: now)
        #expect(below.peak.value == "15")
        #expect(below.peak.caption == "3 levels below")
        #expect(below.memory.value == "Active")
        #expect(below.memory.caption == "Double XP to peak")
        let recovered = SkillStandingPresentation(level: 15, best: 15, peakLevel: 15, decayedXP: 1234,
            decayStartsAt: nil, decayClockIsKnown: true, isPaused: false, now: now)
        #expect(recovered.memory.value == "None")
        #expect(recovered.peak.caption == "At peak")
    }

    @Test("Double XP can go on past the best, and says to what level and why")
    func memoryPastTheBest() {
        let standing = SkillStandingPresentation(level: 14, best: 14, peakLevel: 15, decayedXP: 1234,
            decayStartsAt: nil, decayClockIsKnown: true, isPaused: false, now: now)
        #expect(standing.peak == .init(value: "14", caption: "At peak"))
        #expect(standing.memory == .init(value: "Active", caption: "Double XP to 15, for faded XP"))
    }

    @Test("Double XP can end under the best, and then never says that nothing was lost")
    func memoryUnderTheBest() {
        func standing(level: Int) -> SkillStandingPresentation {
            .init(level: level, best: 15, peakLevel: 13, decayedXP: 1234, decayStartsAt: nil,
                  decayClockIsKnown: true, isPaused: false, now: now)
        }
        #expect(standing(level: 12).memory == .init(value: "Active", caption: "Double XP to 13"))
        #expect(standing(level: 13).peak == .init(value: "15", caption: "2 levels below"))
        #expect(standing(level: 13).memory == .init(value: "None", caption: "No double XP"))
    }

    private func make(date: Date?, paused: Bool = false) -> SkillStandingPresentation {
        .init(level: 12, best: 15, peakLevel: 15, decayedXP: 1234, decayStartsAt: date,
              decayClockIsKnown: true, isPaused: paused, now: now)
    }
}
