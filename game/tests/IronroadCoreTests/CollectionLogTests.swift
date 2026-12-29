import Foundation
import Testing

@testable import IronroadCore

@Suite("Collection log")
struct CollectionLogTests {

    // MARK: - Fixtures

    private func template(
        _ id: String,
        title: String? = nil,
        muscleGroup: String = "lats",
        skill: Skill? = .back,
        isCustom: Bool = false
    ) -> CollectionLogTemplate {
        CollectionLogTemplate(
            id: id,
            title: title ?? "Exercise \(id)",
            muscleGroup: muscleGroup,
            skill: skill,
            isCustom: isCustom
        )
    }

    private func statistics(
        sessions: Int,
        bestE1RM: Double? = 100,
        volume: Double = 1_000,
        firstLoggedAt: Date? = Date(timeIntervalSince1970: 1_700_000_000)
    ) -> CollectionLogTemplateStatistics {
        CollectionLogTemplateStatistics(
            sessions: sessions,
            bestEstimatedOneRepMaxKilograms: bestE1RM,
            lifetimeVolumeKilograms: volume,
            firstLoggedAt: firstLoggedAt
        )
    }

    private func group(_ key: String, in payload: CollectionLogPayload) -> CollectionLogGroupPayload? {
        payload.groups.first { $0.key == key }
    }

    // MARK: - Tiers

    @Test("Tier boundaries follow the spec's once / 10 / 100", arguments: [
        (0, 0), (1, 1), (9, 1), (10, 2), (99, 2), (100, 3), (1_000, 3)
    ])
    func tierBoundaries(sessions: Int, expected: Int) {
        #expect(CollectionLog.tier(sessions: sessions) == expected)
    }

    @Test("A custom threshold list changes the tiers")
    func customThresholds() {
        let constants = CollectionLogConstants(tierSessionThresholds: [3, 5])
        #expect(CollectionLog.tier(sessions: 0, constants: constants) == 0)
        #expect(CollectionLog.tier(sessions: 2, constants: constants) == 0)
        #expect(CollectionLog.tier(sessions: 3, constants: constants) == 1)
        #expect(CollectionLog.tier(sessions: 4, constants: constants) == 1)
        #expect(CollectionLog.tier(sessions: 5, constants: constants) == 2)
        #expect(CollectionLog.tier(sessions: 50, constants: constants) == 2)
    }

    @Test("The default constants are the spec's thresholds")
    func defaultConstants() {
        #expect(CollectionLogConstants.default.tierSessionThresholds == [1, 10, 100])
    }

    // The initialiser's precondition (non-empty, strictly increasing, first
    // >= 1) is documented on `CollectionLogConstants.init` and deliberately
    // not exercised here: swift-testing has no way to catch a trap.

    // MARK: - Shape

    @Test("Back: 23/61 — sixty-one back templates, twenty-three logged")
    func backTwentyThreeOfSixtyOne() {
        let groups = ["lats", "upper_back", "traps", "lower_back"]
        let templates = (0..<61).map { index in
            template("back-\(index)", muscleGroup: groups[index % groups.count], skill: .back)
        }
        var stats: [String: CollectionLogTemplateStatistics] = [:]
        for index in 0..<23 {
            stats["back-\(index)"] = statistics(sessions: index + 1)
        }

        let payload = CollectionLog.build(templates: templates, statistics: stats)
        let back = group("back", in: payload)

        #expect(back?.title == "Back")
        #expect(back?.filled == 23)
        #expect(back?.total == 61)
        #expect(back?.entries.count == 61)
        #expect(payload.filled == 23)
        #expect(payload.total == 61)
    }

    @Test("A filled entry carries its statistics and tier")
    func filledEntryCarriesStatistics() {
        let first = Date(timeIntervalSince1970: 1_600_000_000)
        let payload = CollectionLog.build(
            templates: [template("row", title: "Barbell Row", muscleGroup: "upper_back")],
            statistics: ["row": statistics(sessions: 12, bestE1RM: 132.5, volume: 48_000, firstLoggedAt: first)]
        )
        let entry = group("back", in: payload)?.entries.first

        #expect(entry?.templateID == "row")
        #expect(entry?.id == "row")
        #expect(entry?.title == "Barbell Row")
        #expect(entry?.muscleGroup == "upper_back")
        #expect(entry?.sessions == 12)
        #expect(entry?.bestEstimatedOneRepMaxKilograms == 132.5)
        #expect(entry?.lifetimeVolumeKilograms == 48_000)
        #expect(entry?.firstLoggedAt == first)
        #expect(entry?.tier == 2)
    }

    @Test("An empty slot has zeroes, nils and tier 0")
    func emptySlot() {
        let payload = CollectionLog.build(templates: [template("a")], statistics: [:])
        let entry = group("back", in: payload)?.entries.first

        #expect(entry?.sessions == 0)
        #expect(entry?.bestEstimatedOneRepMaxKilograms == nil)
        #expect(entry?.lifetimeVolumeKilograms == 0)
        #expect(entry?.firstLoggedAt == nil)
        #expect(entry?.tier == 0)
        #expect(group("back", in: payload)?.filled == 0)
    }

    @Test("Statistics with zero sessions leave the slot unfilled")
    func zeroSessionsIsUnfilled() {
        let payload = CollectionLog.build(
            templates: [template("a")],
            statistics: ["a": statistics(sessions: 0)]
        )
        #expect(group("back", in: payload)?.filled == 0)
        #expect(group("back", in: payload)?.entries.first?.tier == 0)
        #expect(payload.filled == 0)
    }

    @Test("Custom templates are excluded and counted")
    func customTemplatesExcluded() {
        let payload = CollectionLog.build(
            templates: [
                template("a"),
                template("custom-1", isCustom: true),
                template("custom-2", skill: nil, isCustom: true)
            ],
            statistics: ["custom-1": statistics(sessions: 5)]
        )

        #expect(payload.customTemplatesExcluded == 2)
        #expect(payload.total == 1)
        #expect(payload.filled == 0)
        #expect(group("other", in: payload) == nil)
        #expect(payload.groups.flatMap(\.entries).map(\.templateID) == ["a"])
    }

    @Test("Unmapped templates go to 'other'")
    func unmappedGoesToOther() {
        let payload = CollectionLog.build(
            templates: [template("cardio-1", muscleGroup: "cardio", skill: nil), template("a")],
            statistics: ["cardio-1": statistics(sessions: 2)]
        )
        let other = group("other", in: payload)

        #expect(other?.key == CollectionLog.otherGroupKey)
        #expect(other?.title == CollectionLog.otherGroupTitle)
        #expect(other?.total == 1)
        #expect(other?.filled == 1)
        #expect(other?.entries.first?.muscleGroup == "cardio")
        #expect(payload.groups.last?.key == "other")
    }

    @Test("'other' is absent when it has no templates")
    func otherAbsentWhenEmpty() {
        let payload = CollectionLog.build(templates: [template("a")], statistics: [:])
        #expect(group("other", in: payload) == nil)
        #expect(payload.groups.count == Skill.lifting.count)
    }

    @Test("Every lifting skill has a group, in grid order, even when empty")
    func everyLiftingSkillPresent() {
        let payload = CollectionLog.build(templates: [], statistics: [:])

        #expect(payload.groups.map(\.key) == Skill.lifting.map(\.rawValue))
        #expect(payload.groups.map(\.title) == Skill.lifting.map(\.displayName))
        for group in payload.groups {
            #expect(group.filled == 0)
            #expect(group.total == 0)
            #expect(group.entries.isEmpty)
        }
        #expect(payload.filled == 0)
        #expect(payload.total == 0)
        #expect(payload.customTemplatesExcluded == 0)
    }

    @Test("Cardio and passive skills never get a group")
    func noCardioOrPassiveGroups() {
        let payload = CollectionLog.build(templates: [template("a")], statistics: [:])
        let keys = Set(payload.groups.map(\.key))

        for skill in Skill.allCases where !skill.isLifting {
            #expect(!keys.contains(skill.rawValue))
        }
    }

    @Test("Entries sort by title case-insensitively, then by id")
    func sorting() {
        let payload = CollectionLog.build(
            templates: [
                template("z", title: "pull-up"),
                template("b", title: "Deadlift"),
                template("a", title: "Deadlift"),
                template("c", title: "chin-up"),
                template("d", title: "Pull-up")
            ],
            statistics: [:]
        )
        let ids = group("back", in: payload)?.entries.map(\.templateID)
        #expect(ids == ["c", "a", "b", "d", "z"])
    }

    @Test("Sorting ignores the order templates arrive in")
    func sortingIsDeterministic() {
        let templates = [
            template("a", title: "Deadlift"),
            template("b", title: "Row"),
            template("c", title: "Chin-up")
        ]
        let forward = CollectionLog.build(templates: templates, statistics: [:])
        let reversed = CollectionLog.build(templates: templates.reversed(), statistics: [:])
        #expect(forward == reversed)
    }

    @Test("Statistics for a template not in the library are ignored")
    func unknownStatisticsIgnored() {
        let payload = CollectionLog.build(
            templates: [template("a")],
            statistics: ["ghost": statistics(sessions: 100)]
        )

        #expect(payload.total == 1)
        #expect(payload.filled == 0)
        #expect(payload.groups.flatMap(\.entries).map(\.templateID) == ["a"])
    }

    // MARK: - Sanitising

    @Test("A non-finite best e1RM becomes nil", arguments: [Double.nan, .infinity, -.infinity])
    func nonFiniteE1RM(value: Double) {
        let payload = CollectionLog.build(
            templates: [template("a")],
            statistics: ["a": statistics(sessions: 1, bestE1RM: value)]
        )
        #expect(group("back", in: payload)?.entries.first?.bestEstimatedOneRepMaxKilograms == nil)
    }

    @Test("A non-finite or negative volume becomes 0", arguments: [Double.nan, .infinity, -.infinity, -1])
    func badVolume(value: Double) {
        let payload = CollectionLog.build(
            templates: [template("a")],
            statistics: ["a": statistics(sessions: 1, volume: value)]
        )
        #expect(group("back", in: payload)?.entries.first?.lifetimeVolumeKilograms == 0)
    }

    @Test("A negative session count counts as an empty slot")
    func negativeSessions() {
        let payload = CollectionLog.build(
            templates: [template("a")],
            statistics: ["a": statistics(sessions: -3)]
        )
        let entry = group("back", in: payload)?.entries.first
        #expect(entry?.sessions == 0)
        #expect(entry?.tier == 0)
        #expect(payload.filled == 0)
    }

    // MARK: - Totals and wire format

    @Test("Payload filled and total equal the sums over groups")
    func totalsSumOverGroups() {
        let templates = [
            template("a", skill: .back),
            template("b", skill: .back),
            template("c", muscleGroup: "calves", skill: .calves),
            template("d", muscleGroup: "chest", skill: .chest),
            template("e", muscleGroup: "cardio", skill: nil)
        ]
        let payload = CollectionLog.build(
            templates: templates,
            statistics: [
                "a": statistics(sessions: 1),
                "c": statistics(sessions: 10),
                "e": statistics(sessions: 100)
            ]
        )

        #expect(payload.filled == payload.groups.reduce(0) { $0 + $1.filled })
        #expect(payload.total == payload.groups.reduce(0) { $0 + $1.total })
        #expect(payload.filled == 3)
        #expect(payload.total == 5)
        for group in payload.groups {
            #expect(group.total == group.entries.count)
            #expect(group.filled == group.entries.filter { $0.sessions > 0 }.count)
        }
    }

    @Test("The payload round-trips through JSON")
    func jsonRoundTrip() throws {
        let payload = CollectionLog.build(
            templates: [
                template("row", title: "Barbell Row", muscleGroup: "upper_back"),
                template("empty", title: "Meadows Row", muscleGroup: "lats"),
                template("raise", title: "Calf Raise", muscleGroup: "calves", skill: .calves),
                template("odd", title: "Rowing Machine", muscleGroup: "cardio", skill: nil),
                template("mine", title: "My Thing", muscleGroup: "", skill: nil, isCustom: true)
            ],
            statistics: [
                "row": statistics(sessions: 12, bestE1RM: 132.5, volume: 48_000),
                "raise": statistics(sessions: 1, bestE1RM: nil, volume: 0, firstLoggedAt: Date(timeIntervalSince1970: 1_650_000_000))
            ]
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let data = try encoder.encode(payload)
        let decoded = try decoder.decode(CollectionLogPayload.self, from: data)
        #expect(decoded == payload)
        #expect(decoded.customTemplatesExcluded == 1)
    }

    @Test("Group and entry identities are their keys")
    func identifiable() {
        let payload = CollectionLog.build(templates: [template("a")], statistics: [:])
        for group in payload.groups {
            #expect(group.id == group.key)
            for entry in group.entries {
                #expect(entry.id == entry.templateID)
            }
        }
    }
}
