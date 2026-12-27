import Foundation
import Testing
@testable import IronroadCore

@Suite("Which workout holds what is fading")
struct HoldingWorkoutTests {
    private let now = Date(timeIntervalSince1970: 1_798_400_000)
    private func fades(in days: Double?) -> SkillFading {
        SkillFading(level: 40, peakLevel: 41, decayStartsAt: now, dropsAt: days.map { now.addingTimeInterval($0 * 86_400) }, now: now)!
    }
    private func workout(_ title: String, _ skills: [Skill], daysAgo: Double? = nil) -> HoldingWorkout {
        .init(id: title, title: title, skills: skills, lastDoneAt: daysAgo.map { now.addingTimeInterval(-$0 * 86_400) })
    }

    @Test("The one that holds most comes first, then the one with the soonest drop, then the latest done")
    func ranking() {
        let fading: [Skill: SkillFading] = [.chest: fades(in: 9), .back: fades(in: 1), .biceps: fades(in: 5), .quads: fades(in: nil)]
        let ranked = HoldingWorkout.ranked([
            workout("Legs", [.quads, .glutes]), workout("Old chest", [.chest], daysAgo: 20), workout("Chest", [.chest], daysAgo: 8),
            workout("Pull", [.back, .biceps]), workout("Rows", [.back]), workout("Stretch", [.flexibility]),
        ], fading: fading)
        #expect(ranked.map(\.title) == ["Pull", "Rows", "Chest", "Old chest", "Legs"])
    }

    @Test("What it holds is only what is fading, the soonest to drop first")
    func held() {
        let fading: [Skill: SkillFading] = [.chest: fades(in: 9), .triceps: fades(in: 2)]
        #expect(workout("Push", [.chest, .shoulders, .triceps]).holds(fading) == [.triceps, .chest])
    }

    @Test("A skill this build does not know is left out")
    func unknownSkill() throws {
        let saved = Data(#"{"id":"routine:a","title":"Push","skills":["chest","grip"]}"#.utf8)
        #expect(try JSONDecoder().decode(HoldingWorkout.self, from: saved) == workout("Push", [.chest]).with(id: "routine:a"))
    }
}

private extension HoldingWorkout {
    func with(id: String) -> HoldingWorkout { .init(id: id, title: title, skills: skills, lastDoneAt: lastDoneAt) }
}
