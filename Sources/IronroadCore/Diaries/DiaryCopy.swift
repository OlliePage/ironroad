import Foundation

/// Every diary string that is not a task: names, mottoes, the OSRS-worded
/// completion messages and the phone's chrome. Registered with
/// `DisplayCopyRegistry` under `diaryNotices` at the strict instruction tier,
/// because a notice may later travel as a push (`nt-diary-notices`).
public enum DiaryCopy {

    /// A diary the content file adds later has no hand-written copy yet, so
    /// its raw id stands in until `pl-content-pipeline` supplies a name.
    public static func name(_ diary: DiaryID) -> String {
        switch diary {
        case .barbell: "Barbell"
        case .dumbbell: "Dumbbell"
        case .calisthenics: "Calisthenics"
        case .road: "Road"
        case .hills: "Hills"
        case .water: "Water"
        case .mobility: "Mobility"
        default: diary.rawValue.capitalized
        }
    }

    public static func title(_ diary: DiaryID) -> String { "\(name(diary)) Diary" }

    /// Placeholders that pass the vocabulary scan (product record, *Open for Ollie* 5).
    /// A diary outside the legacy seven has no motto yet, hence the empty default.
    public static func motto(_ diary: DiaryID) -> String {
        switch diary {
        case .barbell: "The big lifts on the bar."
        case .dumbbell: "Two bells, two sides."
        case .calisthenics: "Your own body is the weight."
        case .road: "Distance and pace on foot."
        case .hills: "What goes up."
        case .water: "Swim, row, paddle."
        case .mobility: "Supple joints, steady practice."
        default: ""
        }
    }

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
    public static func taskNotice(_ diary: DiaryID, _ tier: DiaryTier) -> String {
        "Well done! You have completed \(withArticle(tier)) task in the \(title(diary))."
    }

    /// "Congratulations! You have completed all of the easy tasks in the Road Diary."
    public static func tierNotice(_ diary: DiaryID, _ tier: DiaryTier) -> String {
        "Congratulations! You have completed all of the \(tierName(tier).lowercased()) tasks in the \(title(diary))."
    }

    public static func collapsedNotice(count: Int) -> String {
        "You have completed \(count) diary tasks."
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
    public static let boardTab = "Board"
    public static let achievementsTab = "Achievements"
    public static let claim = "Claim"
    public static let claimed = "Claimed"
    public static let rewardLabel = "Reward"
    public static let switchedOff = "The diaries are not switched on for this server yet."
    public static let notConnected = "Connect to your server in Settings to see your diaries."
    public static let refreshFailed = "The diaries couldn't refresh. Check the connection and try again."
    public static let healthLine = "Also ticks the Road, Hills, Water and Mobility diaries."
    public static let doneLabel = "Done"
    public static let notYetLabel = "Not yet"

    public static func taskCount(completed: Int, of total: Int) -> String { "\(completed) of \(total) tasks" }

    // MARK: - Registration

    /// Instruction-tier strings: names, mottoes, notices, rewards and chrome.
    static func noticeStrings() -> [String] {
        var strings: [String] = []
        for diary in DiaryID.legacyAll {
            strings += [name(diary), title(diary), motto(diary)]
            for tier in DiaryTier.allCases {
                strings += [taskNotice(diary, tier), tierNotice(diary, tier)]
                strings += DiaryRewards.items(diary: diary, tier: tier).compactMap { ItemCatalog.item($0)?.name }
            }
        }
        strings += DiaryTier.allCases.map(tierName)
        strings += [collapsedNotice(count: 12), screenTitle, boardTab, achievementsTab, claim, claimed,
                    rewardLabel, switchedOff, notConnected, refreshFailed, healthLine, doneLabel, notYetLabel,
                    taskCount(completed: 13, of: 21)]
        return strings
    }

    /// Record-tier strings: every task and detail, and samples of each
    /// evidence and progress shape the judge writes.
    static func recordStrings() -> [String] {
        var strings = LegacyDiaryCatalogue.tasks.flatMap { [$0.text] + ($0.detail.map { [$0] } ?? []) }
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
        strings += [
            DiaryJudge.summary(of: bench), DiaryJudge.summary(of: run), DiaryJudge.summary(of: yoga),
            "Pull Up, 12 repetitions", "Handstand Hold, 31 seconds", "10 different lifts",
            "5,250 kg in one sitting", "250,400 kg in all", "1,000 repetitions in all",
            "Squat 1.62 + bench press 1.21 + deadlift 2.2 = 5.03 × body mass",
            "Every kind logged, the last: Paddle 6 km in 1:02:00", "Hike with 1,352 m of ascent",
            "30 km in all", "10 hours in all", "1,345 m climbed in all", "3,100 m inside 24 hours",
            "12 weeks in a row",
            "7 of 10 lifts", "best 8 of 15 repetitions", "best 0.62 of 0.75 × body mass for 5",
            "best 0.2 of 0.25 × body mass added for 5", "best 1.01 of 1.25 × body mass",
            "Needs a recorded body mass", "4.4 of 5 × body mass", "best 22 of 30 seconds",
            "best 3,450 of 5,000 kg in one sitting", "12,340 of 250,000 kg", "620 of 1,000 repetitions",
            "2 of 3 logged", "best 4.94 km of 5 km", "best 25:30 of 25:00", "longest 3.2 km of 5 km",
            "best 45 of 60 minutes", "best 320 m of 1,345 m", "30 km of 100 km", "2.5 of 10 hours",
            "620 m of 978 m", "best 2,100 m of 3,064 m inside 24 hours", "best 2 of 3 weeks in a row"
        ]
        return strings
    }
}
