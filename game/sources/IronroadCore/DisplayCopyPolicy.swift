import Foundation

/// The app-wide speech rule: no screen may name a training action — an
/// exercise, a load, a rep or set count, a frequency, or a session — while
/// skill names, muscle words, modality words and world requirements stay
/// allowed. This is deliberately looser than `FightSurfaceStyle` (the fight's
/// own stricter style, which also bans muscle and modality words and every
/// skill name; it never widens to the rest of the app).
///
/// Allowed by construction, and asserted by `DisplayCopyPolicyTests`: every
/// `Skill.displayName` (`chest`, `back`, `shoulders`, `biceps`, `triceps`,
/// `forearms`, `quads`, `hamstrings`, `glutes`, `calves`, `core`,
/// `endurance`, `conditioning`, `flexibility`, `prayer`), the words
/// `muscle`, `cardio`, `lift`, `lifting`, `run`, `running`, `walk`, `swim`,
/// `cycle`, `stretch`, `meditate`, and the Hevy muscle-group words
/// (`abdominals`, `abductors`, `adductors`, `full body`, `lats`,
/// `lower back`, `neck`, `quadriceps`, `traps`, `upper back`, `other`).
///
/// `row`, `raise`, `press`, `lunge`, `thrust`, `slam`, `plate` and `pound`
/// are ambiguous English, and some of them are also fight move names or
/// item names (`SpeciesRegistry`'s "Lunge", "Thrust" and "Pound",
/// `ItemCatalog`'s "Slam" and its "Plate …" armour): only the specific
/// compound exercise names below are banned, and the bare words stay
/// allowed. `DisplayCopyPolicyTests.phraseFormsOnly` names the choice for
/// `row`, `raise` and `press`; the plural or phrase-only treatment of
/// `lunge`/`thrust`/`slam` is asserted by `curatedListCoversTheFixture` and
/// `listsAreNamedAndDisjoint`'s allowed-word check; `plate` and `pound`
/// (coordinator ruling on this task's report) are allowed bare with no
/// banned phrase form at all — they never named a real exercise on their
/// own, only "Plate Press" and "Plate Squeeze (Svend Press)" needed a
/// phrase to keep `curatedListCoversTheFixture` green once the bare words
/// stopped catching them.
///
/// **Context tiers.** The four banned groups above are "instruction copy"'s
/// full strictness — copy that could read as the app telling the player
/// what training action to take. Narrower tiers exist for copy that
/// only *names what already happened*, never instructs (coordinator ruling,
/// this task's report): `ContextTier.record` (a strength standard, the
/// collection log, the movement-name table it reads from — legitimate
/// retrospective surfaces the spec itself carves out) may name the movement
/// and the load/rep/set threshold it was met at, but never a frequency;
/// `ContextTier.quest` (a clue scroll) may name a skill and a numeric
/// target, but never the specific movement to use. `Contexts.tier(for:)`
/// looks a `DisplayCopyRegistry` context name up against the two named
/// context sets below; every context not listed is `.instruction`, the
/// strict default. `violations(in:)` (no context) always means instruction
/// copy, so every pre-existing call site's meaning is unchanged;
/// `violations(in:context:)` is the tier-aware entry point
/// `DisplayCopyRegistryTests` uses.
///
/// **The registration convention.** This type only judges strings it is
/// handed; nothing makes a new display-string table hand itself in.
/// `DisplayCopyRegistryTests.everyRegisteredStringPasses` only enumerates
/// what `DisplayCopyRegistry.registeredContexts()` returns, so a table that
/// never calls `DisplayCopyRegistry.register(context:strings:)` is
/// invisible to it — this is exactly how `EquipmentCatalog`'s lore shipped
/// unchecked (this task's report). Not yet a mechanism, so stated here as
/// the convention it must be until it is one: a shipped display string
/// table registers with `DisplayCopyRegistry`, and the required-contexts
/// list in `DisplayCopyRegistryTests` is the only thing holding that —
/// every new table needs its context added there or it ships unchecked.
/// Scanning `app/sources/`'s SwiftUI string literals directly is out of this
/// plan's scope and is being recorded elsewhere.
public enum DisplayCopyPolicy {

    /// The four named, disjoint groups of banned training-action
    /// vocabulary. Multi-word entries (containing a space) are matched as
    /// phrases by `CopyTokeniser`; everything else matches as a whole
    /// token. No stemming: each entry matches only its exact spelling.
    public enum Banned {

        /// Exercise nouns and verbs: names of specific lifts, movements
        /// and cardio machines. Curated against the 451 built-in Hevy
        /// exercise templates in `tools/qa/fixtures/exercise-templates.json`
        /// (`DisplayCopyPolicyTests.curatedListCoversTheFixture` checks
        /// this list against that fixture; production code never reads
        /// it). `row`, `raise` and `press` are handled as described in
        /// this file's top-level doc comment.
        public static let exercises: Set<String> = [
            // Core curated list from the decision record (verbatim), minus
            // "lunge" and "thrust" (see the "lunge"/"thrust"/"slam" phrase
            // block below — both are ambiguous English and fight move
            // names, so only their plural and compound-phrase forms ban).
            "squat", "squats", "bench", "deadlift", "deadlifts", "curl", "curls",
            "pullup", "chin up", "chin ups",
            "dip", "dips", "lunges", "plank", "planks",
            "burpee", "burpees", "crunch", "crunches",
            "sit up", "sit ups", "pushup", "push up", "push ups",
            "shrug", "shrugs", "extension", "extensions",
            "fly", "flyes", "flys", "thruster", "thrusters",
            "clean", "cleans", "snatch", "jerk", "jerks", "swing", "swings",
            "sprint", "sprints", "jog", "jogging", "treadmill", "rower", "erg",
            // "row" phrase forms only (bare "row" stays allowed).
            "barbell row", "barbell rows", "cable row", "cable rows",
            "dumbbell row", "dumbbell rows", "bent over row", "incline row",
            "t bar row", "gorilla row", "inverted row", "high row", "low row",
            "lateral row", "landmine row", "meadows rows", "pendlay row",
            "renegade row", "seal row", "seated row", "upright row",
            // "raise" phrase forms only (bare "raise" stays allowed).
            "lateral raise", "lateral raises", "leg raise", "leg raises",
            "calf raise", "calf raises", "front raise", "y raise",
            "glute ham raise", "knee raise", "lever raise", "plate raise",
            // "press" phrase forms only (bare "press"/"presses" stay
            // allowed — the ruling in this task's report: "Press End Turn"
            // is ordinary interface English, the rule bans training
            // actions, not the verb). The first eleven are the named
            // ruling; the rest are the additional named-exercise forms
            // needed for `curatedListCoversTheFixture` to stay green.
            "bench press", "overhead press", "leg press", "shoulder press",
            "chest press", "incline press", "floor press", "push press",
            "military press", "dumbbell press", "machine press",
            "pallof press", "squeeze press", "hex press", "jm press",
            "press under", "triceps press", "calf press", "arnold press",
            // "lunge", "thrust" and "slam" phrase/plural forms only (bare
            // "lunge"/"thrust"/"slam" stay allowed — coordinator ruling on
            // this task's review: they are ordinary English and fight move
            // names, the same reasoning as row/raise/press). The plurals
            // "lunges"/"slams" ban outright above/below; "hip thrust(s)"
            // and "ball slam(s)" are the named ruling. "lunge barbell",
            // "lunge dumbbell" and "dumbbell lunge" are the additional
            // forms needed for `curatedListCoversTheFixture` to stay
            // green — the one fixture title this can't reach, bare
            // "Lunge" with no other word at all, is a named, documented
            // exception in `DisplayCopyPolicyTests` (see this task's
            // report).
            "walking lunge", "reverse lunge", "lateral lunge", "curtsy lunge",
            "jumping lunge", "lunge barbell", "lunge dumbbell", "dumbbell lunge",
            "hip thrust", "hip thrusts", "ball slam", "ball slams",
            // "plate" phrase forms only (bare "plate"/"plates" stay allowed
            // — coordinator ruling on this task's report: they are ordinary
            // English, including "Plate Cuirass"/"Plate Helm"/"Plate
            // Greaves" armour names, the same reasoning as row/raise/press/
            // lunge/thrust/slam. "Overhead Plate Raise", "Plate Curl" and
            // "Plate Front Raise" are already covered by "plate raise",
            // "curl" and "front raise" respectively; "Plate Press" and
            // "Plate Squeeze (Svend Press)" needed their own phrase once
            // bare "plate" stopped catching them.
            "plate press", "plate squeeze",
            // Cardio machines and equipment (equipment nouns, not the
            // broader run/walk/swim/cycle modalities, which stay allowed —
            // "Rowing Machine" is the case named in the task brief).
            "rowing machine", "elliptical trainer", "recumbent bike",
            "stair machine", "air bike", "landmine",
            // Pull/push family and compound machine movements. Bare
            // "push" dropped (only "Sled Push" needed it, and "push" is
            // too ordinary a word to ban outright); "sled push" phrase
            // instead. Bare "hold"/"holds" dropped (three fixture titles
            // relied on them and every one is `<name> Hold`, all better
            // named as phrases) for "lever hold", "handstand hold" and
            // "l sit hold". Bare "crossovers" dropped: it earned
            // nothing (both "Crossovers" titles already carry "fly");
            // singular "crossover" stays for "Single Arm Cable Crossover".
            "pull", "pulldown", "pulldowns",
            "pushdown", "pushdowns", "pressdown", "pressdowns",
            "pullover", "pullovers", "pullaparts", "pull up", "pull ups",
            "kickback", "kickbacks", "crossover",
            "abduction", "adduction", "traction", "hyperextension",
            "skullcrusher", "lever hold", "handstand hold", "l sit hold",
            "sled push",
            "jump", "jumps", "jumping", "box jump",
            "step up", "muscle up", "get up", "warm up",
            "glute bridge", "wall ball", "wall sit",
            // Named bodyweight, kettlebell and carry movements the fixture
            // uses that are not covered by the words above.
            "scissors", "ab wheel", "battle ropes", "bear crawl",
            "bird dog", "butterfly", "clamshell", "dead bug", "dead hang",
            "downward dog", "dragon flag", "dragonfly", "elbow to knee",
            "farmers walk", "band walks", "around the world", "fire hydrants",
            "frog pumps", "flutter kicks", "good morning", "halo",
            "heel taps", "high knees", "knee skips", "hollow rock",
            "jack knife", "mountain climber", "rear kick", "russian twist",
            "shoulder taps", "side bend", "slams", "spiderman",
            "superman", "suitcase carry", "toe touch", "toes to bar",
            "torso rotation", "cable twist", "v up", "wrist roller",
        ]

        /// Words that name a specific load: mass units and the word for
        /// training with only body mass. Not verbatim from the decision
        /// record any more: `pound`, `pounds`, `plate` and `plates` were
        /// dropped (coordinator ruling on this task's report) — they are
        /// ordinary English (armour plate, `SpeciesRegistry`'s move named
        /// "Pound") with no training-specific meaning of their own, the
        /// same reasoning as `press`/`row`/`raise`. No separate numeric
        /// pattern was ever needed for a unit written hard against a
        /// number ("5kg"): `CopyTokeniser` splits on digits as separators,
        /// so "5kg" already tokenises to the bare word "kg", which these
        /// unit tokens catch directly. `bodyweight` stays: `ContextTier
        /// .record` is the one tier exempt from it (a bodyweight-based
        /// strength standard is exactly what that tier exists for).
        public static let loads: Set<String> = [
            "kg", "kgs", "kilogram", "kilograms", "lb", "lbs", "bodyweight",
        ]

        /// Words that name a rep or set count. Verbatim from the decision
        /// record; the shorthand patterns `x\d+` ("x5") and `\d+ ?x ?\d+`
        /// ("5x5", "5 x 5") are matched separately by
        /// `DisplayCopyPolicy.violations(in:)` rather than as words here,
        /// because the tokeniser drops digits as separators — a bare "x"
        /// token would be far too broad a ban on its own.
        public static let counts: Set<String> = [
            "rep", "reps", "set", "sets",
        ]

        /// Words that name a training frequency, programme structure or
        /// session. Verbatim from the decision record.
        public static let schedules: Set<String> = [
            "daily", "weekly", "every day", "every week", "per week", "a week",
            "times a week", "twice a week", "session", "sessions",
            "workout", "workouts", "gym", "rest day", "train", "training",
            "programme", "program", "routine", "split",
        ]

        /// What `ContextTier.workoutLog` is still held to. Written as a
        /// subtraction so that a word added to `schedules` later is banned
        /// there too. "session" is out because the agreed board for a routine
        /// ready to start says "This session pays" (`PadPlan` in
        /// `design/contract/train`); the plural, which counts them, is not.
        /// "gym" is out because one of the exercises Ollie approved there is
        /// named "Gym bike".
        public static let schedulesInAWorkoutLog: Set<String> =
            schedules.subtracting(["workout", "workouts", "train", "routine", "session", "gym"])
    }

    /// The ways registered copy is judged (coordinator ruling on this
    /// task's report). Every context not named in `Contexts` is judged at `.instruction`, the strict default —
    /// this file's top-level doc comment explains the reasoning for each
    /// tier.
    public enum ContextTier: Sendable, Equatable {
        /// The default: all four banned groups apply
        /// (`exercises`, `loads`, `counts`, `schedules`).
        case instruction
        /// A retrospective record. Exempt from `exercises`, `loads` and
        /// `counts`; still bound by `schedules` — a record may name the
        /// movement it measures and the threshold it was met at, but never
        /// a training frequency or session. One narrow carve-out inside
        /// `schedules` itself: "split squat"/"split jerk" as written text,
        /// not as tokens (`Contexts.record`'s doc comment; R3).
        case record
        /// A generated quest. Exempt from `loads` and `counts`; still bound
        /// by `exercises` and `schedules` — a quest may name a skill and a
        /// numeric target, but never the specific movement to use.
        case quest
        /// Logging a workout in Ironroad (TRAIN and the live workout). It has
        /// to name the exercise, the load and the set on screen, so it is
        /// exempt from `exercises`, `loads` and `counts`, and from the few
        /// schedule words it is about (`Banned.schedulesInAWorkoutLog`). It
        /// still may not name a frequency or a programme, or tell the player
        /// when to come back.
        case workoutLog
    }

    /// The named, `DisplayCopyRegistry`-context-keyed sets that decide a
    /// context's `ContextTier` — the one place that decision is made, so no
    /// call site scatters its own `if context == "…"` check.
    public enum Contexts {
        /// Retrospective surfaces the spec itself carves out: a strength
        /// standard, the collection log, and the curated movement-name
        /// table the collection log reads from (not yet registered as of
        /// this task — the context name is reserved for the card that
        /// builds it). Reserving a name here is not itself the
        /// justification: a tier is granted by choosing a name, so when
        /// `collectionLog` and `movementTable` are each first registered,
        /// the card that registers them must re-justify the `.record`
        /// exemption for that surface specifically — it must not be
        /// assumed to follow silently from the name already sitting in
        /// this set.
        ///
        /// `diaries` (`it-diaries`) joins on its own justification: a diary
        /// task is a permanent feat judged retrospectively from recorded
        /// sets and outings, the same kind of surface as a strength
        /// standard. It names the movement and the threshold it was met at
        /// ("Squat your body weight for five reps in one set") and
        /// never a frequency, a schedule or a session; its streak tasks say
        /// "weeks in a row", never a banned schedule word.
        ///
        /// Ruling (it-diaries, 2026-09-23; F2, narrowed by R3): at this tier
        /// only, "split squat(s)" and "split jerk(s)" are movement names,
        /// not programme language — Hevy's library carries "Bulgarian Split
        /// Squat" and "Split Jerk" among its stock titles, and an evidence
        /// summary quoting one is a record naming a movement, exactly what
        /// this tier exists to allow. `violations(in:tier:)` matches the raw
        /// text before tokenising — case-insensitively, "split" then
        /// exactly one space or one hyphen then "squat(s)"/"jerk(s)", at
        /// word boundaries — and removes only that matched span. Matching
        /// the raw text, not the token stream, matters because tokenising
        /// drops punctuation: "split - squat" (surrounded by spaces) and
        /// "split, squat" are two words apart, not one, so the exemption
        /// must not cross that punctuation (R3, fixing a gap the first cut
        /// left: "Upper/lower split - squat day" and "Push pull split,
        /// squat focus" wrongly passed at this tier under the token-wise
        /// version). Any other "split" — a bare "split", "training split",
        /// "push pull split" — still fails here exactly as it does
        /// everywhere else.
        ///
        /// `skillRecords` (plan 2026-09-27, `LiftRecordCopy`): a lift's
        /// page, its list row and the OSRS-style count line after a
        /// workout. Re-justified here as the doc comment above demands:
        /// every string in this context names only what the player already
        /// did — a movement, a load, a lifetime count, a milestone reached
        /// — never what to do next, and it still may not name a training
        /// frequency or a session (`Banned.schedules` still applies at
        /// every tier). That is why the unit these screens print is
        /// "times" rather than "sessions": the record vocabulary they are
        /// exempt from is `exercises`, `loads` and `counts`, not
        /// `schedules`.
        public static let record: Set<String> = [
            "collectionLog", "strengthStandards", "movementTable", "diaries",
            "skillRecords",
        ]
        /// Generated quests: clue scroll condition text, and a random-event
        /// visitor's challenge text (`it-random-events`), which is the same
        /// kind of sentence — a skill and a numeric target, never a movement,
        /// a schedule or a session. A visitor's name and arrival line are
        /// *not* here: they register under `randomEventVisitors`, an
        /// instruction-tier context, because they also appear on
        /// notifications.
        public static let quest: Set<String> = ["clueScrolls", "randomEvents"]
        /// The words of TRAIN and of a workout being logged (`WorkoutLogCopy`),
        /// and of a run being recorded (`RunCopy`).
        public static let workoutLog: Set<String> = ["workoutLog", "trainRun"]

        /// `context`'s tier: `.record`, `.quest` or `.workoutLog` if named above,
        /// `.instruction` for everything else, including a context this
        /// type has never heard of — an unrecognised context is never
        /// assumed to be looser than the default.
        public static func tier(for context: String) -> ContextTier {
            if record.contains(context) { return .record }
            if quest.contains(context) { return .quest }
            if workoutLog.contains(context) { return .workoutLog }
            return .instruction
        }
    }

    /// Matches shorthand rep-by-set notation ("5x5", "5 x 5") that the
    /// exact-token scan cannot see: tokenisation drops digits as
    /// separators, which would otherwise force a ban on the bare letter
    /// "x" — far too broad, since it would flag any text that happens to
    /// contain a lone "x". The decision record's `\d+ ?x ?\d+` pattern.
    private static let repsBySetsPattern = try! NSRegularExpression(
        pattern: "\\d+\\s*x\\s*\\d+", options: [.caseInsensitive]
    )

    /// The decision record's other counts pattern, `x\d+`: a bare set
    /// count with the number written first ("x5", "x12"), not just the
    /// two-sided "5x5" shorthand above. Bounded on the left so it matches
    /// only where "x" isn't itself part of a longer word ("box5" does not
    /// count).
    private static let xCountPattern = try! NSRegularExpression(
        pattern: "(?<![a-z])x\\d+", options: [.caseInsensitive]
    )

    /// `Contexts.record`'s F2/R3 ruling: "split" then exactly one space or
    /// one hyphen then "squat(s)"/"jerk(s)", case-insensitively, at word
    /// boundaries — matched against the raw text (see the doc comment on
    /// `Contexts.record` for why: tokenising drops the punctuation that
    /// must stop the match). `[ -]` is a one-character class, so it never
    /// matches the multi-character gaps in "split - squat" or "split,
    /// squat".
    private static let recordTierMovementPattern = try! NSRegularExpression(
        pattern: "\\bsplit[ -](squats?|jerks?)\\b", options: [.caseInsensitive]
    )

    /// `text` with every `recordTierMovementPattern` match blanked out
    /// (replaced with a single space, so surrounding words never fuse)
    /// before the normal tokenise-and-scan runs.
    private static func removingRecordTierMovementPhrases(from text: String) -> String {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return recordTierMovementPattern.stringByReplacingMatches(in: text, range: range, withTemplate: " ")
    }

    /// The banned words and phrases found in `text` under the
    /// `.instruction` tier — every pre-existing call site's meaning is
    /// unchanged. Equivalent to `violations(in: text, tier: .instruction)`.
    public static func violations(in text: String) -> [String] {
        violations(in: text, tier: .instruction)
    }

    /// The banned words and phrases found in `text`, judged under
    /// `context`'s tier (`Contexts.tier(for:)`) rather than the strict
    /// default. The tier-aware entry point `DisplayCopyRegistryTests` uses.
    public static func violations(in text: String, context: String) -> [String] {
        violations(in: text, tier: Contexts.tier(for: context))
    }

    /// The banned words and phrases found in `text` under `tier`,
    /// case-insensitively, in alphabetical order (the numeric shorthand
    /// matches, if any, are appended after the word-list matches; a tier
    /// exempt from `counts` skips the numeric shorthand check too, since
    /// both patterns exist only to catch `counts` vocabulary a plain
    /// word-token scan cannot see). Empty when `text` is clean under that
    /// tier.
    public static func violations(in text: String, tier: ContextTier) -> [String] {
        var bannedWords = tier == .workoutLog ? Banned.schedulesInAWorkoutLog : Banned.schedules
        if tier == .instruction || tier == .quest {
            bannedWords.formUnion(Banned.exercises)
        }
        if tier == .instruction {
            bannedWords.formUnion(Banned.loads)
            bannedWords.formUnion(Banned.counts)
        }
        let scanned = tier == .record ? removingRecordTierMovementPhrases(from: text) : text
        var found = CopyTokeniser.violations(in: scanned, bannedWords: bannedWords)
        guard tier == .instruction else { return found }

        let lowered = text.lowercased()
        let range = NSRange(lowered.startIndex..<lowered.endIndex, in: lowered)
        for pattern in [repsBySetsPattern, xCountPattern] {
            for match in pattern.matches(in: lowered, range: range) {
                if let matchRange = Range(match.range, in: lowered) {
                    found.append(String(lowered[matchRange]))
                }
            }
        }
        return found
    }
}

/// Words that name how the app is built rather than what the player did. They
/// never appear in player-facing copy ("XP LEDGER" was audit finding F22).
/// One list, read by both `DisplayCopyRegistryTests` (the content tables) and
/// `PlayerCopyDeveloperWordScanTests` (the literals in `app/sources/`), so the two
/// checks cannot drift apart.
public enum DeveloperWords {
    public static let list: [String] = ["ledger", "payload", "snapshot", "evidence"]

    /// The listed words found in `text`, matched case-insensitively as whole
    /// words, so "evidenced" and "snapshots" are not caught, but "XP LEDGER" is.
    public static func found(in text: String) -> [String] {
        list.filter { word in
            text.range(of: "\\b\(word)\\b", options: [.regularExpression, .caseInsensitive]) != nil
        }
    }
}
