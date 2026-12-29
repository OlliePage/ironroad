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
        #expect(sent == ["lift": false, "run": true, "watch": false, "lockScreen": true, "watchRun": false, "machines": false, "stretch": false])
    }

    @Test("A field a later server adds, at any depth, leaves this app reading all that it knows")
    func newerServer() throws {
        let instant = Date(timeIntervalSince1970: 1_798_000_000)
        let card = TrainRoutineCard(
            routineID: "push", title: "Push", folderTitle: "Split", source: "hevy", exerciseCount: 1, setCount: 4, minutes: 50, lastXP: 900,
            lastDoneAt: instant, skills: ["chest"], templateIDs: ["press"],
            inReach: XPForecastLevelUpPayload.rows(before: [.chest: 4], after: [.chest: 5]),
            recordInReach: .init(templateID: "press", title: "Press", weightKilograms: 80, repetitions: 9))
        #expect(!card.inReach.isEmpty)
        let home = TrainHomePayload(schemaVersion: 1, parts: TrainParts([.lift]), suggested: card, routines: [card], fetchedAt: instant)
        let set = LoggedSet(kind: "normal", weightKilograms: 80, repetitions: 8)
        let start = TrainStartPayload(
            schemaVersion: 1, routineID: "push", title: "Push",
            exercises: [.init(templateID: "press", title: "Press", notes: nil, supersetID: 0, restSeconds: 90, targets: [set])],
            figures: .init(
                player: .init(schemaVersion: 1, scoringVersion: 9, instant: instant, bodyMassKilograms: 80, energyMultiplier: 1,
                              trainingMultiplier: nil, comebackMultiplier: 2, drinkMultiplier: nil, flexibilityMinutesEarlierToday: 40,
                              totalsBefore: [.init(skill: "chest", earned: 1, granted: 0, decayed: 0, muscleMemory: 0)]),
                exercises: [.init(
                    templateID: "press", title: "Press", entryKind: .weighted, activity: .init(type: .running, countsDistance: true),
                    shares: [.init(skill: "chest", share: 1)],
                    rollingBest: .init(exerciseID: "press", peak: 100, referenceValue: 100, lastObservation: instant),
                    modifiers: [.init(exerciseID: "press", skill: "chest", multiplier: 1.05)], lastSets: [set], lastDoneAt: instant, marks: .init(standing: LiftRecordMarks(group: "chest|press", sets: [.init(type: "normal", weightKilograms: 80, repetitions: 8)])))]),
            lastXP: 900)
        #expect(try APIJSONCoding.decode(TrainHomePayload.self, from: Self.withMore(home)) == home)
        #expect(try APIJSONCoding.decode(TrainStartPayload.self, from: Self.withMore(start)) == start)
        #expect(try APIJSONCoding.decode(TrainFiguresPayload.self, from: Self.withMore(start.figures)) == start.figures)
    }

    /// `value`'s JSON with a key nobody knows in every object of it.
    private static func withMore(_ value: some Encodable) throws -> Data {
        func more(_ json: Any) -> Any {
            if let list = json as? [Any] { return list.map(more) }
            guard let object = json as? [String: Any] else { return json }
            return object.mapValues(more).merging(["addedLater": ["value": 1]]) { known, _ in known }
        }
        return try JSONSerialization.data(withJSONObject: more(JSONSerialization.jsonObject(with: APIJSONCoding.encode(value))))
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
