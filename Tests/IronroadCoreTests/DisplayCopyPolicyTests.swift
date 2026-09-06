import Foundation
import Testing

@testable import IronroadCore

// `DisplayCopyPolicy` is the app-wide speech rule: no screen may name a
// training action (an exercise, a load, a rep or set count, a frequency, a
// session), while skill names, muscle words, modality words and world
// requirements stay allowed. It is deliberately looser than
// `FightCopyPolicy` (the fight's stricter style rule, which also bans
// muscle and modality words and every skill name) — see
// `.superpowers/sdd/2026-09-07-vocabulary-scan/task-1-brief.md` for the
// decision record this suite implements.
@Suite("Display copy policy")
struct DisplayCopyPolicyTests {

    @Test("Skill names, muscle words, modality words and world requirements all pass")
    func allowsSkillNamesAndRequirements() {
        #expect(DisplayCopyPolicy.violations(in: "Haul · Back 60").isEmpty)
        #expect(DisplayCopyPolicy.violations(in: "Flee · Endurance 30").isEmpty)
        #expect(DisplayCopyPolicy.violations(in: "Chest is 58").isEmpty)
        #expect(DisplayCopyPolicy.violations(in: "soft to blunt").isEmpty)
        #expect(DisplayCopyPolicy.violations(in: "Steady-state effort").isEmpty)
    }

    @Test("Exercise vocabulary is refused; bare modality words like \"run\" are not")
    func refusesExercises() {
        #expect(!DisplayCopyPolicy.violations(in: "do some calf raises").isEmpty)
        #expect(!DisplayCopyPolicy.violations(in: "three sets of eight").isEmpty)
        #expect(!DisplayCopyPolicy.violations(in: "bench day").isEmpty)
        // "run" is a modality, allowed by the ruling in the task brief.
        #expect(DisplayCopyPolicy.violations(in: "go for a run").isEmpty)
    }

    @Test("Load vocabulary is refused")
    func refusesLoads() {
        #expect(!DisplayCopyPolicy.violations(in: "add 5 kg").isEmpty)
        #expect(!DisplayCopyPolicy.violations(in: "two plates").isEmpty)
    }

    @Test("Rep and set count vocabulary is refused")
    func refusesCounts() {
        #expect(!DisplayCopyPolicy.violations(in: "5x5").isEmpty)
        #expect(!DisplayCopyPolicy.violations(in: "12 reps").isEmpty)
        #expect(!DisplayCopyPolicy.violations(in: "3 sets").isEmpty)
    }

    @Test("Schedule and frequency vocabulary is refused")
    func refusesSchedules() {
        #expect(!DisplayCopyPolicy.violations(in: "train legs twice a week").isEmpty)
        #expect(!DisplayCopyPolicy.violations(in: "your session").isEmpty)
        #expect(!DisplayCopyPolicy.violations(in: "rest day tomorrow").isEmpty)
    }

    @Test("\"row\", \"raise\" and \"press\" are ambiguous English: only the named phrase forms are banned")
    func phraseFormsOnly() {
        #expect(!DisplayCopyPolicy.violations(in: "barbell row").isEmpty)
        #expect(DisplayCopyPolicy.violations(in: "a row of tiles").isEmpty)
        #expect(!DisplayCopyPolicy.violations(in: "lateral raise").isEmpty)
        #expect(DisplayCopyPolicy.violations(in: "raise the banner").isEmpty)
        // "press" the interface verb is ordinary English, not a training
        // action; "bench press" the exercise is (coordinator ruling on
        // this task's concern 1: bare "press"/"presses" are allowed).
        #expect(DisplayCopyPolicy.violations(in: "press End Turn").isEmpty)
        #expect(!DisplayCopyPolicy.violations(in: "bench press").isEmpty)
    }

    @Test("A token matches banned only at its exact spelling — no stemming")
    func wholeTokensNoStemming() {
        // "deadlifts" is banned outright; "deadlifting" is a different
        // token and is not in any banned list, so it passes.
        #expect(DisplayCopyPolicy.violations(in: "three deadlifts").contains("deadlifts"))
        #expect(DisplayCopyPolicy.violations(in: "deadlifting today").isEmpty)
        // Likewise "squats" is banned outright; "squatting" is not.
        #expect(DisplayCopyPolicy.violations(in: "squats today").contains("squats"))
        #expect(DisplayCopyPolicy.violations(in: "squatting today").isEmpty)
    }

    @Test("The four banned groups are named constants with no word shared between them")
    func listsAreNamedAndDisjoint() {
        let groups: [(name: String, words: Set<String>)] = [
            ("exercises", DisplayCopyPolicy.Banned.exercises),
            ("loads", DisplayCopyPolicy.Banned.loads),
            ("counts", DisplayCopyPolicy.Banned.counts),
            ("schedules", DisplayCopyPolicy.Banned.schedules),
        ]
        for word in ["muscle", "chest", "back", "endurance"] {
            for group in groups {
                #expect(!group.words.contains(word), "\(group.name) should not ban the allowed word \"\(word)\"")
            }
        }
        for i in 0..<groups.count {
            for j in (i + 1)..<groups.count {
                let overlap = groups[i].words.intersection(groups[j].words)
                #expect(overlap.isEmpty, "\(groups[i].name) and \(groups[j].name) share \(overlap)")
            }
        }
    }

    // MARK: - Fixture coverage

    /// A minimal decode of `qa/fixtures/exercise-templates.json`'s rows.
    /// Test-only: production code must never read this fixture.
    private struct FixtureRow: Decodable {
        let title: String
        let isCustom: Bool

        enum CodingKeys: String, CodingKey {
            case title
            case isCustom = "is_custom"
        }
    }

    /// Fixture titles that are modalities or cardio activities, not
    /// exercises — the ruling in the task brief allows `run`, `walk`,
    /// `swim`, `cycle`, `stretch` and their `-ing` forms, plus the classes
    /// and sports below, none of which name a specific training action.
    /// Cardio *machines* (treadmill, rower/erg, "Rowing Machine",
    /// "Elliptical Trainer", "Recumbent Bike", "Stair Machine", "Air Bike")
    /// are deliberately not here: they are equipment names, and are exercise
    /// tokens in `DisplayCopyPolicy.Banned.exercises` instead.
    private static let fixtureTitlesThatAreNotExercises: Set<String> = [
        "aerobics", "boxing", "climbing", "cycling", "hiit", "hiking", "pilates",
        "running", "skating", "skiing", "snowboarding", "spinning", "stretching",
        "swimming", "walking", "yoga",
    ]

    private static let fixtureURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // IronroadCoreTests
        .deletingLastPathComponent()   // Tests
        .deletingLastPathComponent()   // repository root
        .appendingPathComponent("qa", isDirectory: true)
        .appendingPathComponent("fixtures", isDirectory: true)
        .appendingPathComponent("exercise-templates.json", isDirectory: false)

    @Test(
        "Every built-in Hevy exercise template title is either caught by the banned exercise vocabulary or named as not an exercise",
        .enabled(if: FileManager.default.fileExists(atPath: DisplayCopyPolicyTests.fixtureURL.path),
                 "qa/fixtures/exercise-templates.json is not present in this checkout")
    )
    func curatedListCoversTheFixture() throws {
        let data = try Data(contentsOf: Self.fixtureURL)
        let rows = try JSONDecoder().decode([FixtureRow].self, from: data)
        let builtIn = rows.filter { !$0.isCustom }
        #expect(builtIn.count == 451)

        var uncovered: [String] = []
        for row in builtIn {
            let lowered = row.title.lowercased()
            if Self.fixtureTitlesThatAreNotExercises.contains(lowered) { continue }
            if DisplayCopyPolicy.violations(in: row.title).isEmpty {
                uncovered.append(row.title)
            }
        }
        #expect(uncovered.isEmpty, "Uncovered built-in exercise titles: \(uncovered)")
    }
}
