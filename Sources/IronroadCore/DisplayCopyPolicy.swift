import Foundation

/// The app-wide speech rule: no screen may name a training action — an
/// exercise, a load, a rep or set count, a frequency, or a session — while
/// skill names, muscle words, modality words and world requirements stay
/// allowed. This is deliberately looser than `FightCopyPolicy` (the fight's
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
/// `row`, `raise` and `press` are ambiguous English (`row` a queue or a
/// pull, `raise` a wage or a lift, `press` a crowd, a button or a lift —
/// "Press End Turn" is ordinary interface English, not a training action):
/// only the specific compound exercise names below are banned, and the
/// bare words stay allowed. `DisplayCopyPolicyTests.phraseFormsOnly` names
/// the choice for all three.
public enum DisplayCopyPolicy {

    /// The four named, disjoint groups of banned training-action
    /// vocabulary. Multi-word entries (containing a space) are matched as
    /// phrases by `CopyTokeniser`; everything else matches as a whole
    /// token. No stemming: each entry matches only its exact spelling.
    public enum Banned {

        /// Exercise nouns and verbs: names of specific lifts, movements
        /// and cardio machines. Curated against the 451 built-in Hevy
        /// exercise templates in `qa/fixtures/exercise-templates.json`
        /// (`DisplayCopyPolicyTests.curatedListCoversTheFixture` checks
        /// this list against that fixture; production code never reads
        /// it). `row`, `raise` and `press` are handled as described in
        /// this file's top-level doc comment.
        public static let exercises: Set<String> = [
            // Core curated list from the decision record (verbatim).
            "squat", "squats", "bench", "deadlift", "deadlifts", "curl", "curls",
            "pullup", "chin up", "chin ups",
            "dip", "dips", "lunge", "lunges", "plank", "planks",
            "burpee", "burpees", "crunch", "crunches",
            "sit up", "sit ups", "pushup", "push up", "push ups",
            "shrug", "shrugs", "extension", "extensions",
            "fly", "flyes", "flys", "thruster", "thrusters", "thrust", "thrusts",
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
            // Cardio machines and equipment (equipment nouns, not the
            // broader run/walk/swim/cycle modalities, which stay allowed —
            // "Rowing Machine" is the case named in the task brief).
            "rowing machine", "elliptical trainer", "recumbent bike",
            "stair machine", "air bike", "landmine",
            // Pull/push family and compound machine movements.
            "pull", "push", "pulldown", "pulldowns",
            "pushdown", "pushdowns", "pressdown", "pressdowns",
            "pullover", "pullovers", "pullaparts", "pull up", "pull ups",
            "kickback", "kickbacks", "crossover", "crossovers",
            "abduction", "adduction", "traction", "hyperextension",
            "skullcrusher", "hold", "holds",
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
            "shoulder taps", "side bend", "slam", "slams", "spiderman",
            "superman", "suitcase carry", "toe touch", "toes to bar",
            "torso rotation", "cable twist", "v up", "wrist roller",
        ]

        /// Words that name a specific load: mass units and equipment for
        /// carrying it. Verbatim from the decision record.
        public static let loads: Set<String> = [
            "kg", "kgs", "kilogram", "kilograms", "lb", "lbs", "pound", "pounds",
            "plate", "plates", "bodyweight",
        ]

        /// Words that name a rep or set count. Verbatim from the decision
        /// record; the `\d+ ?x ?\d+` shorthand ("5x5") is matched
        /// separately by `DisplayCopyPolicy.violations(in:)` rather than as
        /// a word here, because the tokeniser drops digits as separators —
        /// a bare "x" token would be far too broad a ban on its own.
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
    }

    /// Every banned word across the four groups, used by `violations(in:)`.
    private static let allBannedWords: Set<String> =
        Banned.exercises
            .union(Banned.loads)
            .union(Banned.counts)
            .union(Banned.schedules)

    /// Matches shorthand rep-by-set notation ("5x5", "5 x 5") that the
    /// exact-token scan cannot see: tokenisation drops digits as
    /// separators, which would otherwise force a ban on the bare letter
    /// "x" — far too broad, since it would flag any text that happens to
    /// contain a lone "x".
    private static let repsBySetsPattern = try! NSRegularExpression(
        pattern: "\\d+\\s*x\\s*\\d+", options: [.caseInsensitive]
    )

    /// The banned words and phrases found in `text`, case-insensitively,
    /// in alphabetical order (the `\d+x\d+` shorthand match, if present, is
    /// appended after the word-list matches). Empty when `text` is clean.
    public static func violations(in text: String) -> [String] {
        var found = CopyTokeniser.violations(in: text, bannedWords: allBannedWords)
        let lowered = text.lowercased()
        let range = NSRange(lowered.startIndex..<lowered.endIndex, in: lowered)
        for match in repsBySetsPattern.matches(in: lowered, range: range) {
            if let matchRange = Range(match.range, in: lowered) {
                found.append(String(lowered[matchRange]))
            }
        }
        return found
    }
}
