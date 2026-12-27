import Foundation
import IronroadCore
import Testing

struct TrainPayloadTests {
    @Test("A part this app does not hear about is off, and one it has never heard of is ignored")
    func parts() throws {
        let nothing = try APIJSONCoding.decode(TrainParts.self, from: Data("{}".utf8))
        #expect(TrainPart.allCases.allSatisfy { !nothing[$0] })
        let newer = try APIJSONCoding.decode(TrainParts.self, from: Data(#"{"lift": true, "boats": true}"#.utf8))
        #expect(newer == TrainParts([.lift]))
        #expect(newer[.lift] && !newer[.run])
        let sent = try JSONDecoder().decode([String: Bool].self, from: APIJSONCoding.encode(TrainParts([.run, .lockScreen])))
        #expect(sent == ["lift": false, "run": true, "watch": false, "lockScreen": true, "watchRun": false, "machines": false])
    }

    @Test("The credited XP splits by skill and adds up to the one total")
    func credited() throws {
        typealias Context = XPForecastScoringContextPayload
        let done = Date(timeIntervalSince1970: 1_798_000_000)
        let context = Context(
            scoringVersion: ScoringVersion.current.id, occurredAt: done, bodyMassKilograms: 80, energyMultiplier: 1.1,
            trainingMultiplier: 1.5, comebackMultiplier: nil, drinkMultiplier: 1.1,
            // A faded skill, so there is muscle memory in it too.
            totalsBefore: [.init(skill: Skill.chest.rawValue, earned: 90_000, granted: 0, decayed: 30_000, muscleMemory: 0)],
            rollingBests: [.init(exerciseID: "press", peak: 100, referenceValue: 100, lastObservation: done.addingTimeInterval(-86_400))],
            modifiers: [.init(exerciseID: "press", skill: Skill.chest.rawValue, multiplier: 1.05)],
            exercises: [.init(id: "press", attribution: [.init(skill: Skill.chest.rawValue, share: 1),
                                                         .init(skill: Skill.triceps.rawValue, share: 0.33)],
                              sets: [.init(weightKilograms: 80, repetitions: 8, kind: "normal"),
                                     .init(weightKilograms: 0, repetitions: 8, kind: "normal"),
                                     .init(weightKilograms: 82.5, repetitions: 7, kind: "failure")])])
        let split = try context.credited(), whole = try context.creditedXP()
        #expect(whole.total > 0 && abs(split.total - whole.total) < 1e-9 && split.bySet == whole.bySet)
        #expect(abs(split.xpBySkill.values.reduce(0, +) - split.total) < 1e-9)
        #expect(Set(split.xpBySkill.keys) == [.chest, .triceps])
        // The same sets much later, when the best they are weighed against has faded.
        #expect(try context.credited(at: done.addingTimeInterval(200 * 86_400)).total != split.total)
    }
}
