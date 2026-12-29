import Testing

@testable import IronroadCore

/// Aura sight, `docs/product/2026-09-23-item-concepts-and-drop-table.md`: the
/// weakness from Prayer 40, the resistances from 60 and what moves mean from
/// 80, on top of whatever fights have earned. The levels are written out here
/// rather than read from `AuraSight`, so moving one fails.
@Suite("Aura sight")
struct AuraSightTests {

    /// W for the weakness, R for the resistances, M for what moves mean, and a
    /// dash for each one still hidden.
    static func shown(_ sight: SpeciesSight) -> String {
        (sight.showsWeakness ? "W" : "-")
            + (sight.showsResistances ? "R" : "-")
            + (sight.showsMoveMeanings ? "M" : "-")
    }

    @Test("Prayer alone shows the weakness from 40, the resistances from 60 and what moves mean from 80",
          arguments: [
            (level: 1, shown: "---"), (level: 39, shown: "---"),
            (level: 40, shown: "W--"), (level: 59, shown: "W--"),
            (level: 60, shown: "WR-"), (level: 79, shown: "WR-"),
            (level: 80, shown: "WRM"), (level: 99, shown: "WRM")
          ])
    func prayerAlone(level: Int, shown: String) {
        #expect(Self.shown(AuraSight.sight(prayerLevel: level)) == shown)
    }

    @Test("Bonus levels count as Prayer levels, so twenty of them bring every step twenty levels closer",
          arguments: [
            (level: 19, shown: "---"), (level: 20, shown: "W--"),
            (level: 39, shown: "W--"), (level: 40, shown: "WR-"),
            (level: 59, shown: "WR-"), (level: 60, shown: "WRM"), (level: 99, shown: "WRM")
          ])
    func bonusLevels(level: Int, shown: String) {
        #expect(Self.shown(AuraSight.sight(prayerLevel: level, bonusLevels: 20)) == shown)
        #expect(Self.shown(AuraSight.sight(prayerLevel: level, bonusLevels: 20, revealState: .undiscovered)) == shown)
    }

    /// What shows at Prayer 39, 40, 59, 60, 79 and 80 for each reveal state.
    static let shownByState: [RevealState: [String]] = [
        .undiscovered: ["---", "W--", "W--", "WR-", "WR-", "WRM"],
        .encountered: ["WR-", "WR-", "WR-", "WR-", "WR-", "WRM"],
        .killed: ["WR-", "WR-", "WR-", "WR-", "WR-", "WRM"],
        .killedRepeatedly: ["WRM", "WRM", "WRM", "WRM", "WRM", "WRM"]
    ]

    @Test("Whichever shows more wins, so no Prayer level hides what fights have earned",
          arguments: RevealState.allCases)
    func withRevealState(state: RevealState) throws {
        let expected = try #require(Self.shownByState[state])
        let actual = [39, 40, 59, 60, 79, 80].map {
            Self.shown(AuraSight.sight(prayerLevel: $0, revealState: state))
        }
        #expect(actual == expected)
    }

    @Test("Beating a boss once shows what its moves mean at any Prayer level; one kill of anything else does not",
          arguments: [
            (id: "anvil", killed: 0, shown: ["WR-", "WR-", "WR-", "WR-", "WR-", "WRM"]),
            (id: "anvil", killed: 1, shown: ["WRM", "WRM", "WRM", "WRM", "WRM", "WRM"]),
            (id: "moor_bandit", killed: 1, shown: ["WR-", "WR-", "WR-", "WR-", "WR-", "WRM"])
          ] as [(id: SpeciesID, killed: Int, shown: [String])])
    func afterOneFight(id: SpeciesID, killed: Int, shown: [String]) throws {
        let compendium = Compendium.build(records: [
            SpeciesRecordCounts(speciesID: id, fought: 1, killed: killed, killedYou: 0, dropsSeen: [])
        ])
        let state = try #require(compendium.records.first { $0.speciesID == id.rawValue }).revealState
        let actual = [39, 40, 59, 60, 79, 80].map {
            Self.shown(AuraSight.sight(prayerLevel: $0, revealState: state))
        }
        #expect(actual == shown)
    }
}
