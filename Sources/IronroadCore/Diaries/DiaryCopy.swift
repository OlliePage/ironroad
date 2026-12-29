import Foundation

/// Every diary string that is not a task: names, mottoes, the OSRS-worded
/// completion messages and the phone's chrome. Registered with
/// `DisplayCopyRegistry` under `diaryNotices` at the strict instruction tier,
/// because a notice may later travel as a push (`nt-diary-notices`).
public enum DiaryCopy {

    public static func title(_ definition: DiaryDefinition) -> String { "\(definition.name) Diary" }

    public static func tierName(_ tier: DiaryTier) -> String {
        switch tier {
        case .easy: "Easy"
        case .medium: "Medium"
        case .hard: "Hard"
        case .elite: "Elite"
        }
    }

    private static func withArticle(_ tier: DiaryTier) -> String {
        switch tier {
        case .easy: "an easy"
        case .medium: "a medium"
        case .hard: "a hard"
        case .elite: "an elite"
        }
    }

    /// "Well done! You have completed an easy task in the Road Diary."
    public static func taskNotice(_ definition: DiaryDefinition, _ tier: DiaryTier) -> String {
        "Well done! You have completed \(withArticle(tier)) task in the \(title(definition))."
    }

    /// "Congratulations! You have completed all of the easy tasks in the Road Diary."
    public static func tierNotice(_ definition: DiaryDefinition, _ tier: DiaryTier) -> String {
        "Congratulations! You have completed all of the \(tierName(tier).lowercased()) tasks in the \(title(definition))."
    }

    public static func collapsedNotice(count: Int) -> String {
        "You have completed \(count) diary tasks."
    }

    // MARK: - Diary celebration (nt-diary-celebration)

    /// "You have now completed the Hills Diary in full.": the whole-diary
    /// hero's second chat line, after its tier's own `tierNotice`.
    public static func diaryCompleteNotice(_ definition: DiaryDefinition) -> String {
        "You have now completed the \(definition.name) Diary in full."
    }

    public static func tierCompleteHeadline(_ tier: DiaryTier) -> String { "\(tierName(tier).uppercased()) COMPLETE" }
    public static let diaryCompleteHeadline = "DIARY COMPLETE"

    public static let claimNow = "Claim now"
    /// The hero's primary action since the reward became a chest (Ollie,
    /// 28 Sep 2026): opening it claims the tier's rewards.
    public static let openChest = "Open chest"
    public static let openingChest = "Opening…"
    /// The label over the shut reward chest.
    public static let rewardChestLabel = "Reward chest"

    /// The reward chest screen's heading: "Hills Diary rewards".
    public static func rewardChestTitle(diaryName: String) -> String { "\(diaryName) Diary rewards" }
    public static let claiming = "Claiming…"
    public static let claimedIntoInventory = "Added to your inventory."
    /// Under the shut reward chest, before it is opened.
    public static let rewardAwaits = "Your reward awaits."
    public static let inYourInventory = "In your inventory"
    public static let inventoryLabel = "INVENTORY"
    public static let claimOfflineMessage = "Couldn't reach the server. Your reward waits in the diary."
    public static let continueAction = "Continue"
    public static let seeDiary = "See diary"
    public static let nextAction = "Next"
    public static let skipAll = "Skip all"
    public static let claimAll = "Claim all"
    public static let celebrationSoundsSetting = "Sound"
    /// The Settings switch's own subtitle — previously typed directly into
    /// `SettingsScreen.swift`, outside `DisplayCopyPolicy`'s reach
    /// (coordinator review 28 Sep, should-fix 11).
    public static let celebrationSoundsSettingSubtitle = "App sounds, including celebrations"
    public static let taskCardHint = "Tap anywhere to continue"
    /// The catch-up page's headline for more than three tiers at once
    /// (DESIGN.md §2) — same reason as the setting subtitle above.
    public static let severalDiariesAdvanced = "SEVERAL DIARIES ADVANCED"

    /// The checklist card's header names the visit, never the banned word
    /// "workout" or "session" (`DisplayCopyPolicy.Schedules`): "THIS VISIT ·
    /// LOWER BODY A".
    public static func workoutHeader(_ workoutName: String) -> String { "THIS VISIT · \(workoutName.uppercased())" }

    /// "Barbell · Medium · +10 points": a checklist row's diary/tier label,
    /// and what its tick is worth.
    public static func checklistRowLabel(diaryName: String, tier: DiaryTier, points: Int? = nil) -> String {
        "\(diaryName) · \(tierName(tier))" + (points.map { " · +\(score($0))" } ?? "")
    }

    /// "4 of 6 medium · 2 more for the Standard Lamp", or "Medium tier
    /// complete" once the tier has nothing left. `lampName` is the tier's
    /// first reward item; falls back to "reward" if the catalogue has none.
    public static func checklistRowProgress(tier: DiaryTierPayload, lampName: String) -> String {
        checklistRowProgress(tier: tier.tier, completed: tier.completedCount, total: tier.taskCount, lampName: lampName)
    }

    /// The same line for an explicit count, so a session's earlier rows can
    /// say how the tier stood at their own tick.
    public static func checklistRowProgress(tier: DiaryTier, completed: Int, total: Int, lampName: String) -> String {
        guard completed < total else { return "\(tierName(tier)) tier complete" }
        return "\(completed) of \(total) \(tierName(tier).lowercased()) · \(total - completed) more for the \(lampName)"
    }

    public static func sessionSummary(count: Int) -> String { "\(count) tasks ticked this visit" }

    public static func lastTaskLine(_ taskText: String) -> String { "Last task: \(taskText)" }

    /// The reward tray's label over more than one slot ("REWARDS" drawn in
    /// caps); a single slot uses `rewardLabel`.
    public static let rewardsLabel = "Rewards"

    /// A reward slot's sub-label: "Medium reward" for the tier's lamp,
    /// "Elite cosmetic" for the diary's Elite cosmetic.
    public static func rewardSubLabel(tier: DiaryTier, isCosmetic: Bool) -> String {
        "\(tierName(tier)) \(isCosmetic ? "cosmetic" : "reward")"
    }

    public static func closeCelebration(isSession: Bool) -> String {
        isSession ? "Close all celebrations" : "Close celebration"
    }

    // MARK: - Push notification copy (nt-diary-notices)

    /// "Barbell Diary: Medium complete" — the lock-screen title for a tier
    /// completion push.
    public static func pushTierTitle(_ definition: DiaryDefinition, _ tier: DiaryTier) -> String {
        "\(title(definition)): \(tierName(tier)) complete"
    }

    /// "Barbell Diary complete" — the lock-screen title for a whole-diary
    /// completion push.
    public static func pushDiaryCompleteTitle(_ definition: DiaryDefinition) -> String {
        "\(title(definition)) complete"
    }

    /// "Congratulations! You have completed all of the medium tasks in the
    /// Barbell Diary. Your Standard Lamp is ready to claim." Elite names
    /// both the lamp and the cosmetic: "Your Radiant Lamp and Barbell Cape
    /// are ready to claim."
    public static func pushTierBody(_ definition: DiaryDefinition, _ tier: DiaryTier, rewardNames: [String]) -> String {
        "\(tierNotice(definition, tier)) \(rewardClaimSentence(rewardNames))"
    }

    /// "You have completed every task in the Barbell Diary. Your rewards
    /// are ready to claim."
    public static func pushDiaryCompleteBody(_ definition: DiaryDefinition) -> String {
        "You have completed every task in the \(title(definition)). Your rewards are ready to claim."
    }

    private static func rewardClaimSentence(_ names: [String]) -> String {
        guard !names.isEmpty else { return "Your reward is ready to claim." }
        guard names.count > 1 else { return "Your \(names[0]) is ready to claim." }
        let joined = names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
        return "Your \(joined) are ready to claim."
    }

    /// Up to three task messages as they are; more collapse into one line.
    /// Tier messages always stay, since finishing a tier is the moment.
    public static func noticeLines(_ notices: [DiaryNoticePayload]) -> [String] {
        let tierLines = notices.compactMap(\.tierMessage)
        let taskLines = notices.count > 3 ? [collapsedNotice(count: notices.count)] : notices.map(\.message)
        return taskLines + tierLines
    }

    // MARK: - Phone chrome

    public static let screenTitle = "Achievement Diaries"
    public static let rewardWaitingTag = "Reward"
    public static let lastFinishedHeading = "Last finished"
    public static let boardTab = "Board"
    public static let achievementsTab = "Achievements"
    public static let claim = "Claim"
    public static let claimed = "Claimed"
    public static let rewardLabel = "Reward"
    public static let switchedOff = "The diaries are not switched on yet."
    public static let notConnected = "Connect Ironroad to see your diaries."
    public static let refreshFailed = "The diaries couldn't refresh. Check the connection and try again."
    public static let healthLine = "Also ticks the Road, Hills, Water and Mobility diaries."
    public static let doneLabel = "Done"
    public static let notYetLabel = "Not yet"

    // MARK: - Achievement points and ranks (it-achievements)

    /// "1,135 points".
    public static func score(_ points: Int) -> String { "\(DiaryFormat.count(Double(points))) points" }

    public static let noRank = "No rank yet"
    public static let highestRank = "The highest rank"
    public static let backToNoRank = "Back to no rank"
    /// Over a new rank on the celebration, in place of the diary's name.
    public static let newRank = "NEW RANK"

    /// The rank a fallen score still reaches: "Back to Dustfoot".
    public static func backTo(_ name: String) -> String { "Back to \(name)" }

    /// "65 to Hillbreaker".
    public static func toRank(_ name: String, points: Int) -> String { "\(DiaryFormat.count(Double(points))) to \(name)" }

    public static func rankNotice(_ name: String) -> String { "Congratulations! You have reached a new rank: \(name)." }

    // MARK: - Swipe to untick (spec §4)

    public static let untick = "Untick"
    public static let restore = "Restore"
    public static let struckHint = "Unticked · Swipe right to restore"
    public static let swipeOfflineMessage = "Couldn't reach the server. Try again when you're connected."
    /// Shown when a strike/restore is refused because the task's evidence
    /// has already moved on the server since the phone's last read (another
    /// device acted on it, or a claim changed its tier) — review finding 7:
    /// distinct from `swipeOfflineMessage`, since the server did answer, and
    /// followed by a refresh so the row shows the real state, not the guess.
    public static let taskChangedMessage = "This task has changed since your last refresh. Refreshing…"

    public static func taskCount(completed: Int, of total: Int) -> String { "\(completed) of \(total) tasks" }

    // MARK: - OSRS-style progress bars (it-diaries-polish)

    /// "Counted: Bench Press (Barbell), Deadlift (Barbell)": the distinct
    /// things a counting task already has, in record-tier words — the same
    /// wording `evidence` uses.
    public static func countedLine(_ names: [String]) -> String {
        "Counted: \(names.joined(separator: ", "))"
    }

    /// The overflow note `DiaryBook.cappedCounted` appends once a counted
    /// list passes its cap: "and 3 more".
    public static func andMoreNote(_ count: Int) -> String { "and \(count) more" }

    /// The heading above a lift's "Counts towards" list on its record page.
    public static let countsTowardsHeading = "Counts towards"

    // MARK: - A task's half-height sheet (tf-diary-task-examples)

    static let addBodyWeight = "Add your body weight in Settings to count this"
    static let anyWorkingSet = "Any working set counts. Warm-ups don't."
    static let noAddedWeight = "Sets with added weight don't count."
    static let anyMix = "Any mix of these adds up."
    static let anyDays = "The sets can be on different days."
    static let anyLength = "Any length counts."

    static func fromBodyWeight(_ kilograms: Double) -> String {
        "Worked out from your body weight, \(DiaryFormat.kilograms(kilograms))."
    }

    static func moreLifts(_ count: Int) -> String { "\(count) more to log. \(anyWorkingSet)" }

    /// "40,000 kg to go."
    static func toGo(_ amount: String) -> String { "\(amount) to go." }

    /// "Still to log: Pilates, Stretching."
    static func stillToLog(_ names: [String]) -> String { "Still to log: \(names.joined(separator: ", "))." }

    /// "Runs, walks and hikes all count."
    static func allCount(_ kinds: [DiaryOutingKind]) -> String {
        let words = kinds.map { kind in
            switch kind {
            case .running: "runs"
            case .walking: "walks"
            case .hiking: "hikes"
            case .swimming: "swims"
            case .rowing: "rows"
            case .paddling: "paddles"
            case .yoga: "yoga"
            case .pilates: "Pilates"
            case .stretching: "stretching"
            case .mindAndBody: "mind and body"
            case .cycling: "outdoor rides"
            case .indoorCycling: "indoor rides"
            case .mindful: "mindful sittings"
            }
        }
        return "\(sentenceCase(list(words))) all count."
    }

    /// "Your best is Pull Up, 8 repetitions. It is 7 reps short."
    static func short(_ best: String, by amount: String) -> String { "Your best is \(best). It is \(amount) short." }
    static func short(_ set: DiarySetEvidence, by amount: String) -> String { short(DiaryJudge.summary(of: set), by: amount) }
    static func short(_ outing: DiaryOutingEvidence, by amount: String) -> String { short(DiaryJudge.summary(of: outing), by: amount) }

    static func estimateShort(_ set: DiarySetEvidence, by amount: String) -> String {
        "Your best is \(DiaryJudge.summary(of: set)). Its estimated max is \(amount) short."
    }

    static func totalShort(_ ratio: String) -> String { "Your best lifts together are \(ratio) × your body weight short." }

    /// "Your best is Run 5.02 km in 25:36. It is 0:30 too slow over 5 km."
    static func tooSlow(_ outing: DiaryOutingEvidence, by clock: String, over metres: Double) -> String {
        "Your best is \(DiaryJudge.summary(of: outing)). It is \(clock) too slow over \(DiaryFormat.distance(metres: metres))."
    }

    static func weeks(_ count: Int) -> String { counted(Double(count), "week") }
    static func weeksInARow(_ count: Int) -> String { "\(weeks(count)) in a row" }

    static func repetitions(_ value: Double) -> String { counted(value, "rep") }
    static func sets(_ value: Double) -> String { counted(value, "set") }
    static func outings(_ value: Double) -> String { counted(value, "outing") }
    static func sittings(_ value: Double) -> String { counted(value, "sitting") }

    private static func counted(_ value: Double, _ unit: String) -> String {
        let count = DiaryFormat.count(value)
        return count == "1" ? "1 \(unit)" : "\(count) \(unit)s"
    }

    /// Under a stepper's figure: what it counts.
    static func unitWord(_ unit: DiaryExample.Unit, one: Bool) -> String {
        switch unit {
        case .kilograms: "kg"
        case .addedKilograms: "kg added"
        case .repetitions: one ? "rep" : "reps"
        case .sets: one ? "set" : "sets"
        case .seconds: one ? "second" : "seconds"
        case .metres: "metres"
        case .kilometres: "km"
        case .metresClimbed: "metres climbed"
        case .minutes: one ? "minute" : "minutes"
        case .clock: "time"
        case .outings: one ? "outing" : "outings"
        case .sittings: one ? "sitting" : "sittings"
        case .weeks: "weeks in a row"
        }
    }

    /// On a stepper's buttons, after "−" or "+": how far one press goes.
    static func stepWord(_ unit: DiaryExample.Unit, _ step: Double) -> String {
        switch unit {
        case .kilograms, .addedKilograms: DiaryFormat.kilograms(step)
        case .repetitions: repetitions(step)
        case .sets: sets(step)
        case .seconds, .clock: "\(DiaryFormat.count(step)) sec"
        case .metres, .metresClimbed: DiaryFormat.metres(step)
        case .kilometres: "\(DiaryFormat.trimmed(step / 1_000, maximumDecimals: 2)) km"
        case .minutes: "\(DiaryFormat.count(step)) min"
        case .outings: outings(step)
        case .sittings: sittings(step)
        case .weeks: counted(step, "week")
        }
    }

    /// Over the example a task's sheet opens on.
    public static let exampleHeading = "What would earn it"
    /// Over the exercises that count, with none shown in the example.
    public static let exercisesHeading = "Exercises that count"
    /// Over the rest, once the example has named the first.
    public static let otherExercisesHeading = "Also counts"

    /// "a, b and c".
    static func list(_ items: [String], joining word: String = "and") -> String {
        guard items.count > 1, let last = items.last else { return items.first ?? "" }
        return "\(items.dropLast().joined(separator: ", ")) \(word) \(last)"
    }

    static func sentenceCase(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }

    /// The barbell total's own three movement ids, exactly as the content
    /// file's `movement` table names them, worded for its summary and its
    /// sheet. Any other id reads as itself.
    static func totalLiftName(_ movementID: String) -> String {
        movementID == "bench" ? "bench press" : movementID
    }

    // MARK: - Registration

    /// Instruction-tier strings: names, mottoes, notices, rewards and chrome.
    static func noticeStrings() -> [String] {
        var strings: [String] = []
        for definition in DiaryCatalogue.builtIn.diaries {
            strings += [definition.name, title(definition), definition.motto, diaryCompleteNotice(definition)]
            for tier in DiaryTier.allCases {
                strings += [taskNotice(definition, tier), tierNotice(definition, tier),
                            checklistRowLabel(diaryName: definition.name, tier: tier)]
                let rewardNames = DiaryCatalogue.builtIn.rewards(diary: definition.id, tier: tier)
                    .compactMap { ItemCatalog.item($0.itemID)?.name }
                strings += rewardNames
                strings += [pushTierTitle(definition, tier), pushTierBody(definition, tier, rewardNames: rewardNames)]
            }
            strings += [pushDiaryCompleteTitle(definition), pushDiaryCompleteBody(definition)]
        }
        strings += DiaryTier.allCases.map(tierName)
        strings += DiaryTier.allCases.map(tierCompleteHeadline)
        strings += DiaryTier.allCases.flatMap { [rewardSubLabel(tier: $0, isCosmetic: false), rewardSubLabel(tier: $0, isCosmetic: true)] }
        strings += DiaryTier.allCases.flatMap { tier in
            [4, 6].map { checklistRowProgress(tier: tier, completed: $0, total: 6, lampName: "Standard Lamp") }
        }
        strings += AchievementScore.ranks.flatMap { [$0.name, backTo($0.name), toRank($0.name, points: 1_065), rankNotice($0.name)] }
        strings += [score(1_135), noRank, highestRank, backToNoRank, newRank,
                    checklistRowLabel(diaryName: "Barbell", tier: .medium, points: 10)]
        strings += [collapsedNotice(count: 12), severalDiariesAdvanced, screenTitle, rewardWaitingTag, lastFinishedHeading,
                    boardTab, achievementsTab, claim, claimed,
                    rewardLabel, switchedOff, notConnected, refreshFailed, healthLine, doneLabel, notYetLabel,
                    taskCount(completed: 13, of: 21), untick, restore, struckHint, swipeOfflineMessage,
                    taskChangedMessage, countsTowardsHeading,
                    diaryCompleteHeadline, claimNow, claiming, openChest, openingChest, rewardChestLabel, rewardChestTitle(diaryName: "Hills"), claimedIntoInventory, rewardAwaits, inYourInventory,
                    inventoryLabel, claimOfflineMessage, continueAction, seeDiary, nextAction, skipAll,
                    claimAll, celebrationSoundsSetting, celebrationSoundsSettingSubtitle, taskCardHint, workoutHeader("Lower Body A"),
                    sessionSummary(count: 3), lastTaskLine("sample task"), rewardsLabel,
                    closeCelebration(isSession: false), closeCelebration(isSession: true)]
        return strings
    }

    /// Record-tier strings: every task and detail, and samples of each
    /// evidence and progress shape the judge writes.
    static func recordStrings() -> [String] {
        var strings = DiaryCatalogue.builtIn.tasks.flatMap { [$0.text] + ($0.detail.map { [$0] } ?? []) }
        let bench = DiarySetEvidence(
            workoutID: "sample", startedAt: nil, occurredAt: Date(timeIntervalSince1970: 0),
            exerciseIndex: 0, setIndex: 0, templateID: nil, title: "Bench Press (Barbell)",
            templateType: "weight_reps", primaryMuscleGroup: "chest", isCustom: false, setType: "normal",
            weightKilograms: 100, repetitions: 5, durationSeconds: nil, distanceMetres: nil)
        let run = DiaryOutingEvidence(
            id: "sample", source: .health, kind: .running, startedAt: Date(timeIntervalSince1970: 0),
            endedAt: Date(timeIntervalSince1970: 1_471), durationSeconds: 1_471, distanceMetres: 5_020, ascentMetres: 40)
        let yoga = DiaryOutingEvidence(
            id: "sample", source: .health, kind: .yoga, startedAt: Date(timeIntervalSince1970: 0),
            endedAt: Date(timeIntervalSince1970: 2_700), durationSeconds: 2_700, distanceMetres: nil, ascentMetres: nil)
        let hour = DateInterval(start: Date(timeIntervalSince1970: 0), duration: 3_600)
        let ridesAndSitting = [DiaryOutingKind.cycling, .indoorCycling, .mindful].map { kind in
            DiaryOutingEvidence(
                id: "sample", source: .health, kind: kind, startedAt: hour.start, endedAt: hour.end,
                durationSeconds: hour.duration, distanceMetres: kind == .mindful ? nil : 24_000, ascentMetres: nil)
        }
        strings += ridesAndSitting.map(DiaryJudge.summary(of:)) + ["Mindful time for under a minute"]
        strings += [
            DiaryJudge.summary(of: bench), DiaryJudge.summary(of: run), DiaryJudge.summary(of: yoga),
            "Pull Up, 12 repetitions", "Handstand Hold, 31 seconds", "10 different lifts",
            "5,250 kg in one sitting", "250,400 kg in all", "1,000 repetitions in all",
            "Squat 1.62 + bench press 1.21 + deadlift 2.2 = 5.03 × your body weight",
            "Every kind logged, the last: Paddle 6 km in 1:02:00", "Hike with 1,352 m of ascent",
            "30 km in all", "10 hours in all", "1,345 m climbed in all", "3,100 m inside 24 hours",
            "12 weeks in a row"
        ]
        strings += [
            "7 of 10 lifts", "best 8 of 15 repetitions", "Best so far: 0.62 × your body weight for 5 reps (goal 0.75 ×)",
            "Best so far: 0.2 × your body weight added for 5 reps (goal 0.25 ×)",
            "Best so far: 1.01 × your body weight (goal 1.25 ×)",
            addBodyWeight,
            "Combined so far: 4.4 × your body weight (goal 5 ×)", "best 22 of 30 seconds"
        ]
        strings += [
            "best 3,450 of 5,000 kg in one sitting", "12,340 of 250,000 kg", "620 of 1,000 repetitions",
            "2 of 3 logged", "best 4.94 km of 5 km", "best 25:30 of 25:00", "longest 3.2 km of 5 km",
            "best 45 of 60 minutes", "best 320 m of 1,345 m", "30 km of 100 km", "2.5 of 10 hours",
            "620 m of 978 m", "best 2,100 m of 3,064 m inside 24 hours", "best 2 of 3 weeks in a row"
        ]
        strings += [
            countedLine(["Bench Press", "Deadlift", "Bent Over Row"]),
            countedLine(["Swim", "Row"]),
            andMoreNote(3),
            short(bench, by: "17.5 kg"), short(run, by: "4.98 km"), short(weeksInARow(2), by: weeks(1)),
            estimateShort(bench, by: "23 kg"), totalShort("0.35"), tooSlow(run, by: "0:30", over: 5_000),
            anyWorkingSet, noAddedWeight, anyMix, anyDays, anyLength, fromBodyWeight(82.4), moreLifts(4),
            toGo("40,000 kg"), toGo("35 km"), toGo("20 minutes"), toGo(repetitions(900)),
            stillToLog(["Pilates", "Stretching"]),
            allCount(DiaryOutingKind.allCases), exampleHeading, exercisesHeading, otherExercisesHeading
        ]
        // Every shape of example a task's sheet can open on.
        let sample = DiaryEvidence(sets: [], bodyMass: { _ in
            BodyMassReading(kilograms: 82.4, measuredAt: nil, source: .configured)
        }, now: Date(timeIntervalSince1970: 0))
        let tasks = DiaryCatalogue.builtIn.tasks
        let guides = DiaryGuides.guides(tasks: tasks, standings: DiaryJudge.evaluate(sample, tasks: tasks),
                                        evidence: sample, library: [])
        strings += tasks.compactMap { guides[$0.id]?.example?.sentence }
        // The words under and on every stepper, for one and for many.
        for unit in DiaryExample.Unit.allCases {
            strings += [unitWord(unit, one: true), unitWord(unit, one: false), stepWord(unit, 1), stepWord(unit, 500)]
        }
        return strings
    }
}
