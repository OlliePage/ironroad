import Foundation
import Testing

@testable import IronroadCore

// `DisplayCopyPolicy` is the app-wide speech rule: no screen may name a
// training action (an exercise, a load, a rep or set count, a frequency, a
// session), while skill names, muscle words, modality words and world
// requirements stay allowed. It is deliberately looser than
// `FightSurfaceStyle` (the fight's stricter style rule, which also bans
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
        #expect(!DisplayCopyPolicy.violations(in: "10 lbs").isEmpty)
        // Isolated on the bare word: "train at bodyweight" below also fails
        // because "train" is itself a `schedules` word, so it alone proves
        // nothing about "bodyweight"'s membership in `loads`.
        #expect(!DisplayCopyPolicy.violations(in: "bodyweight").isEmpty)
        #expect(!DisplayCopyPolicy.violations(in: "train at bodyweight").isEmpty)
    }

    @Test("\"plate\" and \"pound\" are ambiguous English: bare stays allowed, only the named phrase forms are banned")
    func plateAndPoundPhraseFormsOnly() {
        // Coordinator ruling on this task's report: "plate" and "pound" are
        // ordinary English (armour plate, a fight move named "Pound") with
        // no training-specific meaning of their own — the same reasoning as
        // row/raise/press/lunge/thrust/slam. Only the two fixture titles
        // that genuinely needed a phrase to stay covered are banned.
        #expect(DisplayCopyPolicy.violations(in: "Plate Cuirass").isEmpty)
        #expect(DisplayCopyPolicy.violations(in: "two plates").isEmpty)
        #expect(DisplayCopyPolicy.violations(in: "The golem's Pound connects").isEmpty)
        #expect(!DisplayCopyPolicy.violations(in: "Plate Press").isEmpty)
        #expect(!DisplayCopyPolicy.violations(in: "Plate Squeeze").isEmpty)
    }

    @Test("Rep and set count vocabulary is refused")
    func refusesCounts() {
        #expect(!DisplayCopyPolicy.violations(in: "5x5").isEmpty)
        #expect(!DisplayCopyPolicy.violations(in: "12 reps").isEmpty)
        #expect(!DisplayCopyPolicy.violations(in: "3 sets").isEmpty)
        // The decision record's other counts pattern, `x\d+`: a bare count
        // with the number written first, not just the two-sided "5x5".
        #expect(!DisplayCopyPolicy.violations(in: "x5").isEmpty)
        #expect(!DisplayCopyPolicy.violations(in: "x12").isEmpty)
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
        for word in [
            "muscle", "chest", "back", "endurance", "row", "raise", "press",
            "lunge", "thrust", "slam", "plate", "pound",
        ] {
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

    /// The words the task brief binds as "allowed by construction": every
    /// `Skill.displayName`, the modality words, and the Hevy muscle-group
    /// words (`FightSurfaceStyle.swift`'s Appendix D list). This is the
    /// assertion the brief describes but the first round of this task
    /// never actually wrote — `DisplayCopyPolicy`'s own top-doc comment
    /// names the same three groups.
    @Test("Every Skill.displayName, every modality word and every Hevy muscle-group word pass")
    func allowsEveryConstructedAllowedWord() {
        for skill in Skill.allCases {
            #expect(
                DisplayCopyPolicy.violations(in: skill.displayName).isEmpty,
                "Skill.displayName \"\(skill.displayName)\" should pass"
            )
        }

        let modalityWords = [
            "muscle", "cardio", "lift", "lifting", "run", "running",
            "walk", "swim", "cycle", "stretch", "meditate",
        ]
        for word in modalityWords {
            #expect(DisplayCopyPolicy.violations(in: word).isEmpty, "\"\(word)\" should pass")
        }

        let hevyMuscleGroupWords = [
            "abdominals", "abductors", "adductors", "full body", "lats",
            "lower back", "neck", "quadriceps", "traps", "upper back", "other",
        ]
        for word in hevyMuscleGroupWords {
            #expect(DisplayCopyPolicy.violations(in: word).isEmpty, "\"\(word)\" should pass")
        }
    }

    // MARK: - Context tiers

    @Test("Contexts.tier looks the two named context sets up, defaulting to instruction")
    func contextsTierLookup() {
        #expect(DisplayCopyPolicy.Contexts.tier(for: "strengthStandards") == .record)
        #expect(DisplayCopyPolicy.Contexts.tier(for: "collectionLog") == .record)
        #expect(DisplayCopyPolicy.Contexts.tier(for: "movementTable") == .record)
        #expect(DisplayCopyPolicy.Contexts.tier(for: "clueScrolls") == .quest)
        #expect(DisplayCopyPolicy.Contexts.tier(for: "outcomeContent") == .instruction)
        #expect(DisplayCopyPolicy.Contexts.tier(for: "someBrandNewContextNobodyRegisteredYet") == .instruction)
    }

    @Test("A record context is exempt from exercises, loads and counts, but not schedules")
    func recordContextTier() {
        // A strength standard, the collection log, and the movement table it
        // reads from may name their movement and the load/rep/set threshold
        // it took to meet it, outright — the retrospective record the
        // coordinator ruling on this task's report carves out.
        #expect(DisplayCopyPolicy.violations(in: "Bodyweight bench", context: "strengthStandards").isEmpty)
        #expect(DisplayCopyPolicy.violations(in: "1.5× squat", context: "strengthStandards").isEmpty)
        #expect(DisplayCopyPolicy.violations(in: "Ten strict pull-ups", context: "strengthStandards").isEmpty)
        #expect(DisplayCopyPolicy.violations(in: "12 reps at 100 kg", context: "collectionLog").isEmpty)
        // A record still may never name a frequency or session.
        #expect(!DisplayCopyPolicy.violations(in: "Bench three times a week", context: "strengthStandards").isEmpty)
        #expect(!DisplayCopyPolicy.violations(in: "your session", context: "movementTable").isEmpty)
    }

    @Test("At the record tier, \"split squat\" and \"split jerk\" are movement names; any other \"split\" still fails")
    func recordTierExemptsSplitSquatAndSplitJerk() {
        // F2 ruling: Hevy's stock titles "Bulgarian Split Squat" and "Split
        // Jerk" name a stance, not a programme, so an evidence summary
        // quoting one must pass at the record tier even though "split" is
        // banned everywhere as a `schedules` word.
        #expect(DisplayCopyPolicy.violations(in: "Bulgarian Split Squat (Dumbbell), 20 kg × 8", context: "diaries").isEmpty)
        #expect(DisplayCopyPolicy.violations(in: "Split Jerk, 60 kg × 3", context: "diaries").isEmpty)
        #expect(!DisplayCopyPolicy.violations(in: "A training split", context: "diaries").isEmpty)
        #expect(!DisplayCopyPolicy.violations(in: "Split", context: "diaries").isEmpty)
        // The instruction tier (no exemption from `exercises`) still fails
        // "Split squat" outright — tightened (R3) to assert it is "split"
        // itself doing the failing, not just that the array is non-empty.
        #expect(DisplayCopyPolicy.violations(in: "Split squat").contains("split"))
    }

    @Test("R3: the record-tier carve-out matches raw text, not tokens, so it never crosses punctuation")
    func recordTierCarveOutNeverCrossesPunctuation() {
        // The token-wise version (round 1) tokenised before matching, and
        // tokenising drops punctuation, so these two wrongly passed: the
        // words are two apart, not one, once you look at what was actually
        // written.
        #expect(!DisplayCopyPolicy.violations(in: "Upper/lower split - squat day", context: "diaries").isEmpty)
        #expect(!DisplayCopyPolicy.violations(in: "Push pull split, squat focus", context: "diaries").isEmpty)
        // Exactly one space or one hyphen still passes.
        #expect(DisplayCopyPolicy.violations(in: "Bulgarian Split Squat (Dumbbell)", context: "diaries").isEmpty)
        #expect(DisplayCopyPolicy.violations(in: "split-squat", context: "diaries").isEmpty)
    }

    @Test("A quest context is exempt from loads and counts, but not exercises or schedules")
    func questContextTier() {
        // A clue scroll may name a skill and a numeric target outright.
        #expect(DisplayCopyPolicy.violations(in: "Move 1100 kg for Shoulders in one sitting", context: "clueScrolls").isEmpty)
        #expect(DisplayCopyPolicy.violations(in: "Log 10 scored efforts for Chest in one sitting", context: "clueScrolls").isEmpty)
        // A quest still may never name the specific movement to use, or a
        // frequency.
        #expect(!DisplayCopyPolicy.violations(in: "barbell row", context: "clueScrolls").isEmpty)
        #expect(!DisplayCopyPolicy.violations(in: "your session", context: "clueScrolls").isEmpty)
    }

    @Test("An unrecognised context stays at the strict instruction default")
    func unrecognisedContextDefaultsToInstruction() {
        let baseline = DisplayCopyPolicy.violations(in: "Bodyweight bench")
        #expect(!baseline.isEmpty)
        #expect(DisplayCopyPolicy.violations(in: "Bodyweight bench", context: "outcomeContent") == baseline)
        #expect(
            DisplayCopyPolicy.violations(in: "Bodyweight bench", context: "someBrandNewContextNobodyRegisteredYet")
                == baseline
        )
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

    /// One fixture title the word/phrase scan genuinely cannot reach, kept
    /// separate from `fixtureTitlesThatAreNotExercises` above because it
    /// *is* an exercise (unlike that list, which is purely modalities):
    /// "Lunge", with no other word in the title at all. `lunge` cannot ban
    /// bare (it is also a fight move name — `SpeciesRegistry.swift`'s
    /// "Lunge" — and ordinary English, the same ambiguity as `row`/
    /// `raise`/`press`), and a phrase needs at least two words, so there is
    /// no way to write a rule that catches this exact four-letter title
    /// without also catching the move name it is deliberately built not to
    /// touch. Every other `*Lunge*` fixture title (12 total) has some other
    /// qualifying word and is caught by a phrase in
    /// `DisplayCopyPolicy.Banned.exercises` (`walking lunge`, `reverse
    /// lunge`, `lateral lunge`, `curtsy lunge`, `jumping lunge`, `lunge
    /// barbell`, `lunge dumbbell`, `dumbbell lunge`) — see this task's
    /// report for the full reasoning, and for the coordinator ruling that
    /// made bare `lunge` (along with `thrust` and `slam`) allowed.
    private static let fixtureTitlesExemptFromTheWordScan: Set<String> = [
        "lunge",
    ]

    private static let fixtureURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // IronroadCoreTests
        .deletingLastPathComponent()   // Tests
        .deletingLastPathComponent()   // repository root
        .appendingPathComponent("qa", isDirectory: true)
        .appendingPathComponent("fixtures", isDirectory: true)
        .appendingPathComponent("exercise-templates.json", isDirectory: false)

    @Test("Every built-in Hevy exercise template title is either caught by the banned exercise vocabulary or named as not an exercise")
    func curatedListCoversTheFixture() throws {
        try #require(
            FileManager.default.fileExists(atPath: Self.fixtureURL.path),
            "qa/fixtures/exercise-templates.json is not present in this checkout"
        )
        let data = try Data(contentsOf: Self.fixtureURL)
        let rows = try JSONDecoder().decode([FixtureRow].self, from: data)
        let builtIn = rows.filter { !$0.isCustom }
        #expect(builtIn.count == 451)

        var uncovered: [String] = []
        for row in builtIn {
            let lowered = row.title.lowercased()
            if Self.fixtureTitlesThatAreNotExercises.contains(lowered) { continue }
            if Self.fixtureTitlesExemptFromTheWordScan.contains(lowered) { continue }
            if DisplayCopyPolicy.violations(in: row.title).isEmpty {
                uncovered.append(row.title)
            }
        }
        #expect(uncovered.isEmpty, "Uncovered built-in exercise titles: \(uncovered)")
    }
}
