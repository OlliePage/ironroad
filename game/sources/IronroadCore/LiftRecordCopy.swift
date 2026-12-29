import Foundation

/// Every player-facing string the lift records feature shows: a skill's
/// lifts list, one lift's record page, and the OSRS-style count line and
/// milestone banner after a workout. Registered under context
/// `skillRecords`, judged at `DisplayCopyPolicy.ContextTier.record` — see
/// that context's doc comment in `DisplayCopyPolicy.Contexts` for the
/// re-justification.
///
/// Decision D1 (plan 2026-09-27, settled by Ollie 27 Sep 2026): the record
/// tier still bans `DisplayCopyPolicy.Banned.schedules`, so nothing here may
/// print "session" or "workout" — the count line reads in the OSRS
/// kill-count style instead ("Your Bench Press count is: 512."), and the
/// unit on the lift page is **TIMES**, never "sessions".
public enum LiftRecordCopy {
    public static func countLine(name: String, count: Int) -> String {
        "Your \(name) count is: \(formatted(count))."
    }

    public static func milestoneLine(name: String, _ milestone: LiftMilestonePayload) -> String {
        switch milestone.unit {
        case .sessions:
            "Milestone: your \(ordinal(milestone.threshold)) \(name)!"
        case .repetitions:
            "Milestone: \(formatted(milestone.threshold)) \(name) reps!"
        }
    }

    public static func milestoneBannerTitle() -> String { "Milestone!" }

    public static func milestoneBannerBody(name: String, _ milestone: LiftMilestonePayload) -> String {
        switch milestone.unit {
        case .sessions:
            "Your \(ordinal(milestone.threshold)) \(name)."
        case .repetitions:
            "Your \(ordinal(milestone.threshold)) \(name) rep."
        }
    }

    public static func milestoneListLabel(name: String, _ milestone: LiftMilestonePayload) -> String {
        switch milestone.unit {
        case .sessions:
            "\(ordinal(milestone.threshold)) \(name)"
        case .repetitions:
            "\(ordinal(milestone.threshold)) rep"
        }
    }

    public static func nextMilestone(name: String, _ next: LiftNextMilestonePayload) -> String {
        switch next.unit {
        case .sessions:
            "Next: your \(ordinal(next.threshold)) \(name)"
        case .repetitions:
            "Next: your \(ordinal(next.threshold)) rep"
        }
    }

    public static func remaining(_ next: LiftNextMilestonePayload) -> String {
        "\(formatted(next.remaining)) to go"
    }

    public static let listHeading: @Sendable (String) -> String = { skillName in
        "YOUR \(skillName.uppercased()) LIFTS"
    }

    /// A skill's list shows only lifts already logged; Hevy is where you
    /// find new ones (sh-lift-history).
    public static func liftsSummary(_ count: Int) -> String {
        "\(formatted(count)) \(count == 1 ? "LIFT" : "LIFTS")"
    }

    public static let timesUnit = "times"
    public static let setsLabel = "SETS"
    public static let repsLabel = "REPS"
    public static let countHeading = "LIFETIME COUNT"
    public static let bestHeading = "BEST E1RM"
    public static let bestNote = "Estimated from working sets"
    public static let volumeHeading = "LIFETIME VOLUME"
    public static let volumeNote = "Weight × reps, every working set"
    public static let milestonesHeading = "MILESTONES"
    public static let countsHeading = "COUNTS"
    public static let bestBodyweight = "Best: bodyweight"

    /// `kilograms` is already formatted by the caller
    /// (`SkillLiftsPresentation.kilograms(_:)`), unit included.
    public static func best(kilograms: String) -> String {
        "best \(kilograms)"
    }

    /// `date` is already formatted by the caller (`SkillLiftsPresentation.date(_:)`).
    public static func since(date: String) -> String {
        "SINCE \(date.uppercased())"
    }

    public static let noneLogged = "Nothing logged here yet."
    public static let historyHeading = "HISTORY"
    public static let historyLoading = "Reading your history…"
    public static let historyUnavailable = "Your history couldn't be loaded. Try again shortly."

    /// One working set in a lift's history. `kilograms` and `reps` arrive
    /// already formatted ("12.5 kg", "10"); nil when the set logged none.
    /// Added weight on a bodyweight move reads "+10 kg", assistance "−20 kg",
    /// so neither passes for a load moved.
    public static func historySet(kilograms: String?, loadKind: LiftLoadKind, reps: String?) -> String {
        let load: String? = kilograms.map { value in
            switch loadKind {
            case .load: value
            case .added: "+\(value)"
            case .assisted: "\u{2212}\(value)"
            }
        }
        switch (load, reps) {
        case let (load?, reps?): return "\(load) × \(reps)"
        case let (load?, nil): return load
        case let (nil, reps?): return "\(reps) reps"
        case (nil, nil): return "1 set"
        }
    }

    /// Heads the lifts that set a new best on one Log entry's page.
    public static func newBestHeading(_ count: Int) -> String {
        count == 1 ? newBestMark : "\(count) NEW BESTS"
    }

    public static let newBestHint = "TAP A LIFT"
    /// Past three bests each lift shows only its gain, so the heading says what
    /// the kilograms measure.
    public static let newBestMeasure = "ESTIMATED ONE-REP MAX"
    public static let newBestMark = "NEW BEST"

    /// `kilograms` is already formatted by the caller, unit included.
    public static func newBestGain(kilograms: String) -> String { "+\(kilograms)" }

    /// Both figures are already formatted by the caller, unit included.
    public static func newBestEstimate(previous: String, new: String) -> String {
        "Estimated one-rep max \(previous) → \(new)"
    }

    /// The same fact in one line. Both figures are already formatted by the
    /// caller, without a unit.
    public static func newBestLine(previous: String, new: String) -> String {
        "New best · \(previous) → \(new) kg estimated 1RM"
    }

    // MARK: A lift's four records

    public static let recordsHeading = "RECORDS"
    public static let recordsEmpty = "Records start the second time you do this."

    /// `kilograms` is already formatted by the caller, unit included. Only the
    /// most repetitions need it: every weight has its own.
    public static func recordKind(_ kind: LiftRecordKind, kilograms: String, load: LiftLoadKind = .load) -> String {
        switch kind {
        case .oneRepMax: "Best one-rep max"
        case .heaviestWeight: heaviest(load)
        case .mostReps: "Most reps at \(kilograms)"
        case .biggestSet: "Biggest set"
        }
    }

    public static func heaviest(_ load: LiftLoadKind) -> String {
        switch load {
        case .load: "Best weight"
        case .added: "Most added"
        case .assisted: "Least help"
        }
    }

    /// The set a record came from, "80 kg × 9", as `historySet` writes it. A
    /// one-rep max was never lifted, so its line says so. The most repetitions
    /// have their set in their name and figure.
    public static func recordSource(_ kind: LiftRecordKind, set: String) -> String? {
        switch kind {
        case .oneRepMax: "An estimate, from \(set)"
        case .heaviestWeight, .biggestSet: set
        case .mostReps: nil
        }
    }

    /// `gain` ("2.7 kg", "1 rep") and `date` ("3 Dec") are already formatted by
    /// the caller. With no gain the record has stood since the first time.
    public static func recordReached(gain: String?, date: String) -> String {
        gain.map { "+\($0) on \(date)" } ?? "First set on \(date)"
    }

    public static func reps(_ count: String) -> String { count == "1" ? "1 rep" : "\(count) reps" }

    public static let xpHistoryRow = "XP HISTORY"
    public static let loading = "Reading your lifts…"
    public static let unavailableTitle = "LIFTS UNAVAILABLE"
    public static let unavailableMessage = "Your lifts couldn't be loaded. Try again shortly."

    /// The Log tab's merged Lifts view (plan sh-log-lifts): a heading over
    /// every lift the player has done across every lifting skill, its empty
    /// and search-no-match states, and the quiet line shown when one
    /// skill's lifts failed to load but the rest still did.
    public static func logLiftsHeading(_ count: Int) -> String {
        "\(formatted(count)) \(count == 1 ? "LIFT" : "LIFTS") DONE"
    }

    public static let logLiftsEmpty = "You haven't logged a lift yet."

    public static func logLiftsNoMatch(_ query: String) -> String {
        "No lifts match \u{201C}\(query)\u{201D}."
    }

    public static let partialLoadFailure = "Some lifts couldn't be loaded."

    /// Nil once the history importer is `.complete` or `.disabled`: only an
    /// incomplete or failed history changes what the numbers above mean.
    public static func historyStatus(_ status: LiftHistoryStatusPayload) -> String? {
        switch status.state {
        case .waiting, .counting:
            "Still counting your older Hevy history."
        case .failed:
            "Older Hevy history couldn't be read yet; counts may be low."
        case .complete, .disabled:
            nil
        }
    }

    /// Every string above, rendered with fixed sample values, for
    /// `DisplayCopyRegistry.registerCoreTables()` to check against the
    /// policy and for `LiftRecordCopyTests` to check directly.
    public static func sampleStrings() -> [String] {
        let name = "Bench Press"
        let sessionMilestone = LiftMilestonePayload(
            unit: .sessions, threshold: 500, reachedAt: Date(timeIntervalSince1970: 0), workoutID: "sample"
        )
        let repMilestone = LiftMilestonePayload(
            unit: .repetitions, threshold: 20_000, reachedAt: Date(timeIntervalSince1970: 0), workoutID: "sample"
        )
        let nextSessions = LiftNextMilestonePayload(unit: .sessions, threshold: 1_000, remaining: 488, progress: 0.512)
        let nextReps = LiftNextMilestonePayload(unit: .repetitions, threshold: 30_000, remaining: 9_000, progress: 0.667)

        let strings: [String] = [
            countLine(name: name, count: 512),
            milestoneLine(name: name, sessionMilestone),
            milestoneLine(name: name, repMilestone),
            milestoneBannerTitle(),
            milestoneBannerBody(name: name, sessionMilestone),
            milestoneBannerBody(name: name, repMilestone),
            milestoneListLabel(name: name, sessionMilestone),
            milestoneListLabel(name: name, repMilestone),
            nextMilestone(name: name, nextSessions),
            nextMilestone(name: name, nextReps),
            remaining(nextSessions),
            remaining(nextReps),
            listHeading("Chest"),
            liftsSummary(6),
            liftsSummary(1),
            timesUnit,
            setsLabel,
            repsLabel,
            countHeading,
            bestHeading,
            bestNote,
            volumeHeading,
            volumeNote,
            milestonesHeading,
            countsHeading,
            bestBodyweight,
            best(kilograms: "112.5 kg"),
            since(date: "14 Jan 2021"),
            noneLogged,
            historyHeading,
            historyLoading,
            historyUnavailable,
            historySet(kilograms: "12.5 kg", loadKind: .load, reps: "10"),
            historySet(kilograms: "10 kg", loadKind: .added, reps: "8"),
            historySet(kilograms: "20 kg", loadKind: .assisted, reps: "6"),
            historySet(kilograms: nil, loadKind: .load, reps: "12"),
            historySet(kilograms: "24 kg", loadKind: .load, reps: nil),
            historySet(kilograms: nil, loadKind: .load, reps: nil),
            newBestHeading(1),
            newBestHeading(3),
            newBestHint,
            newBestMeasure,
            newBestMark,
            newBestGain(kilograms: "6.7 kg"),
            newBestEstimate(previous: "110 kg", new: "116.7 kg"),
            newBestLine(previous: "110", new: "116.7"),
            xpHistoryRow,
            loading,
            unavailableTitle,
            unavailableMessage,
            logLiftsHeading(12),
            logLiftsHeading(1),
            logLiftsEmpty,
            logLiftsNoMatch("bench"),
            partialLoadFailure,
            recordsHeading,
            recordsEmpty,
            recordReached(gain: "2.7 kg", date: "3 Dec"),
            recordReached(gain: reps("1"), date: "3 Dec 2025"),
            recordReached(gain: nil, date: "3 Dec"),
            reps("3"),
        ] + LiftRecordKind.allCases.flatMap { [recordKind($0, kilograms: "82.5 kg"), recordSource($0, set: "80 kg × 9")].compactMap { $0 } }
            + [heaviest(.added), heaviest(.assisted)]
        let historyStrings = [
            historyStatus(LiftHistoryStatusPayload(state: .counting, workoutsCounted: 40, countedFrom: nil)),
            historyStatus(LiftHistoryStatusPayload(state: .failed, workoutsCounted: 0, countedFrom: nil)),
        ].compactMap { $0 }
        return strings + historyStrings
    }

    /// A fixed `en_GB` grouping formatter, never the device locale, so
    /// registered samples are stable across builds.
    private static let numberFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        formatter.groupingSeparator = ","
        return formatter
    }()

    private static func formatted(_ value: Int) -> String {
        numberFormatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    /// 1st, 2nd, 3rd, 4th … 11th, 12th, 13th (never "11st"), 21st, 100th,
    /// 1,000th (grouped).
    public static func ordinal(_ n: Int) -> String {
        let mod100 = n % 100
        let suffix: String
        if (11...13).contains(mod100) {
            suffix = "th"
        } else {
            switch n % 10 {
            case 1: suffix = "st"
            case 2: suffix = "nd"
            case 3: suffix = "rd"
            default: suffix = "th"
            }
        }
        return "\(formatted(n))\(suffix)"
    }
}
