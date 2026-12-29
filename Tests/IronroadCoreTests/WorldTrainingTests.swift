import Testing

@testable import IronroadCore

/// Ninety days of training as the generator reads it (`wd-generator-window`).
@Suite("Training that shapes a region")
struct WorldTrainingTests {
    private static func level(_ skill: Skill, in levels: [Int]) -> Int { levels[WorldRegistry.skillIndex(skill.rawValue)] }

    @Test("Each skill is measured against the busiest one")
    func measuredAgainstTheBusiest() {
        let levels = WorldTraining.levels(xpBySkill: [.back: 40_000, .quads: 20_000, .prayer: 400])
        #expect(levels.count == WorldRegistry.skillIDs.count)
        #expect(Self.level(.back, in: levels) == 99)
        #expect(Self.level(.quads, in: levels) == 50)
        #expect(Self.level(.prayer, in: levels) == 2)
        #expect(Self.level(.chest, in: levels) == 1)
    }

    @Test("Training twice as much of the same makes the same world")
    func amountMakesNoDifference() {
        let some: [Skill: Double] = [.chest: 900, .endurance: 350, .core: 120]
        #expect(WorldTraining.levels(xpBySkill: some) == WorldTraining.levels(xpBySkill: some.mapValues { $0 * 2 }))
    }

    @Test("A quarter without training still makes a region")
    func nothingTrained() throws {
        let levels = WorldTraining.levels(xpBySkill: [:])
        #expect(levels == Array(repeating: 1, count: 15))
        #expect(WorldTraining.levels(xpBySkill: [.chest: 0]) == levels)
        #expect(try !WorldGenerator.generate(seed: 7, levels: levels).nodes.isEmpty)
    }

    @Test("A winter of swimming brings a coast more often than a winter of pressing")
    func swimmingBringsACoast() throws {
        func coasts(_ xp: [Skill: Double]) throws -> Int {
            let levels = WorldTraining.levels(xpBySkill: xp)
            return try (0..<60).filter { seed in
                try WorldGenerator.generate(seed: UInt64(seed), levels: levels).biomeBands.contains { $0.biome == "shingle_coast" }
            }.count
        }
        let swimming = try coasts([.endurance: 30_000, .conditioning: 24_000, .back: 6_000])
        let pressing = try coasts([.chest: 30_000, .triceps: 24_000, .shoulders: 20_000, .endurance: 500])
        #expect(swimming > pressing)
        // A tendency, never a gate: every land stays within reach (decision 34).
        #expect(pressing > 0)
    }
}
