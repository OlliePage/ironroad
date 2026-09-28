import IronroadCore
import SwiftUI

/// Static, no-network review harness for the diary celebration and the
/// gold-light reward reveal (nt-diary-celebration): launched with
/// `--ironroad-diary-celebration-review`, it seeds a fixed book straight
/// into a `PhoneDiaryStore` and drives the real production
/// `PhoneDiaryCelebrationView` at a fixed elapsed time, so
/// `xcrun simctl io <udid> screenshot` alone captures each variant mid-fireworks
/// with no simulator interaction.
///
/// `IRONROAD_DIARY_CELEBRATION_REVIEW_KIND` picks `task` (default), `session`
/// (a 3-task workout), `tier`, `elite`, `diary` or `catchUp`.
/// `IRONROAD_DIARY_CELEBRATION_REVIEW_MS` picks the frozen elapsed time
/// (defaults to a representative mid-fireworks instant per kind).
/// `IRONROAD_DIARY_CELEBRATION_REVIEW_REDUCE_MOTION=1` forces the static
/// Reduce Motion variant instead.
struct PhoneDiaryCelebrationReviewScreen: View {
    @StateObject private var diaries: PhoneDiaryStore
    @StateObject private var queue: PhoneDiaryCelebrationQueue

    private static var kind: String { ProcessInfo.processInfo.environment["IRONROAD_DIARY_CELEBRATION_REVIEW_KIND"] ?? "task" }
    private static var reduceMotion: Bool { ProcessInfo.processInfo.environment["IRONROAD_DIARY_CELEBRATION_REVIEW_REDUCE_MOTION"] == "1" }
    private static var elapsedMS: Int {
        if let raw = ProcessInfo.processInfo.environment["IRONROAD_DIARY_CELEBRATION_REVIEW_MS"], let value = Int(raw) { return value }
        switch kind {
        case "session": return 950
        case "tier": return 1_450
        case "elite", "diary": return 1_750
        case "catchUp": return 400
        default: return 740
        }
    }

    init() {
        let book = Self.book(for: Self.kind)
        let store = PhoneDiaryStore(settings: .preview(), initialBook: book)
        _diaries = StateObject(wrappedValue: store)
        let queue = PhoneDiaryCelebrationQueue(diaries: store)
        _queue = StateObject(wrappedValue: queue)
    }

    var body: some View {
        Color.clear
            .task {
                queue.presentIfNeeded(workoutName: "Lower Body A")
            }
            .fullScreenCover(isPresented: .constant(true)) {
                PhoneDiaryCelebrationView(queue: queue, diaries: diaries,
                    reduceMotionOverride: Self.reduceMotion, previewElapsedMS: Self.elapsedMS)
            }
    }

    // MARK: - Fixtures

    private static func task(id: String, text: String, completedAt: Date? = Date()) -> DiaryTaskPayload {
        DiaryTaskPayload(id: id, text: text, detail: nil, completedAt: completedAt,
                         evidence: completedAt == nil ? nil : "done", progress: nil, strike: nil)
    }

    /// `lampName` picks the real inventory art too (`ItemArtworkAsset`,
    /// coordinator review 28 Sep point 3: "use the real lamp asset the
    /// inventory uses" — the review fixture previously sent a bare "lamp"
    /// itemID that matched nothing, so the reward slot fell back to the
    /// generic box glyph even though the production `rewardSlot` view was
    /// already correct).
    private static func tierPayload(_ tier: DiaryTier, tasks: [DiaryTaskPayload], lampName: String,
                                    claimedAt: Date? = nil) -> DiaryTierPayload {
        let completed = tasks.filter(\.isComplete).count
        let itemID: String
        switch lampName {
        case "Lesser Lamp": itemID = "lamp_lesser"
        case "Standard Lamp": itemID = "lamp_standard"
        case "Greater Lamp": itemID = "lamp_greater"
        case "Radiant Lamp": itemID = "lamp_radiant"
        default: itemID = "lamp_standard"
        }
        return DiaryTierPayload(tier: tier, name: DiaryCopy.tierName(tier), tasks: tasks, completedCount: completed,
                                taskCount: tasks.count, reward: DiaryRewardPayload(
                                    items: [DiaryRewardItemPayload(itemID: itemID, name: lampName, quantity: 1)],
                                    claimable: completed == tasks.count, claimedAt: claimedAt))
    }

    private static func book(for kind: String) -> DiariesPayload {
        switch kind {
        case "session": return sessionBook()
        case "tier": return tierBook()
        case "elite": return eliteBook()
        case "diary": return diaryCompleteBook()
        case "catchUp": return catchUpBook()
        default: return singleTaskBook()
        }
    }

    private static func singleTaskBook() -> DiariesPayload {
        let tasks = [task(id: "e1", text: "Run 5 km in one outing"), task(id: "e2", text: "Squat your body mass for 5", completedAt: nil)]
        let diary = DiaryPayload(id: "road", name: "Road", motto: "Every mile earned.", icon: "road",
                                 tiers: [tierPayload(.easy, tasks: tasks, lampName: "Lesser Lamp")])
        let notice = DiaryNoticePayload(taskID: "e1", diary: "road", tier: .easy, completedAt: Date(),
                                        message: DiaryCopy.taskNotice(DiaryCatalogue.builtIn.diaries.first { $0.id == "road" }!, .easy),
                                        tierMessage: nil)
        return DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: [diary], notices: [notice])
    }

    private static func sessionBook() -> DiariesPayload {
        let tasks = (1...3).map { task(id: "b\($0)", text: "Barbell task \($0) sample text for the review card") }
        let diary = DiaryPayload(id: "barbell", name: "Barbell", motto: "Iron sharpens iron.", icon: "barbell",
                                 tiers: [tierPayload(.medium, tasks: tasks + [task(id: "b4", text: "spare", completedAt: nil),
                                                                              task(id: "b5", text: "spare", completedAt: nil),
                                                                              task(id: "b6", text: "spare", completedAt: nil)],
                                                    lampName: "Standard Lamp")])
        let definition = DiaryCatalogue.builtIn.diaries.first { $0.id == "barbell" }!
        let notices = (1...3).map {
            DiaryNoticePayload(taskID: "b\($0)", diary: "barbell", tier: .medium, completedAt: Date(),
                              message: DiaryCopy.taskNotice(definition, .medium), tierMessage: nil)
        }
        return DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: [diary], notices: notices)
    }

    private static func tierBook() -> DiariesPayload {
        // Easy already done (the typical order a real player reaches
        // Medium in), Hard and Elite still to come: a lone tier in the
        // fixture would read as the whole diary finishing too
        // (isDiaryComplete is trivially true when it is the diary's only
        // defined tier), which is not this variant — and all four tiers
        // defined shows the real four-segment bar (coordinator review).
        let tasks = (1...5).map { task(id: "m\($0)", text: "Medium task \($0)") }
        let diary = DiaryPayload(id: "barbell", name: "Barbell", motto: "Iron sharpens iron.", icon: "barbell",
                                 tiers: [tierPayload(.easy, tasks: [task(id: "e1", text: "easy")], lampName: "Lesser Lamp"),
                                        tierPayload(.medium, tasks: tasks, lampName: "Standard Lamp"),
                                        tierPayload(.hard, tasks: [task(id: "h1", text: "hard", completedAt: nil)], lampName: "Greater Lamp"),
                                        tierPayload(.elite, tasks: [task(id: "x1", text: "elite", completedAt: nil)], lampName: "Radiant Lamp")])
        let definition = DiaryCatalogue.builtIn.diaries.first { $0.id == "barbell" }!
        let notice = DiaryNoticePayload(taskID: "m5", diary: "barbell", tier: .medium, completedAt: Date(),
                                        message: DiaryCopy.taskNotice(definition, .medium),
                                        tierMessage: DiaryCopy.tierNotice(definition, .medium))
        return DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: [diary], notices: [notice])
    }

    private static func eliteBook() -> DiariesPayload {
        let elite = tierPayload(.elite, tasks: [task(id: "x1", text: "Bench press three quarters of your body mass")],
                                lampName: "Radiant Lamp")
        let others = [tierPayload(.easy, tasks: [task(id: "e1", text: "easy")], lampName: "Lesser Lamp"),
                      tierPayload(.medium, tasks: [task(id: "m1", text: "medium")], lampName: "Standard Lamp"),
                      tierPayload(.hard, tasks: [task(id: "h1", text: "hard")], lampName: "Greater Lamp")]
        let diary = DiaryPayload(id: "barbell", name: "Barbell", motto: "Iron sharpens iron.", icon: "barbell",
                                 tiers: others + [elite])
        let definition = DiaryCatalogue.builtIn.diaries.first { $0.id == "barbell" }!
        let notice = DiaryNoticePayload(taskID: "x1", diary: "barbell", tier: .elite, completedAt: Date(),
                                        message: DiaryCopy.taskNotice(definition, .elite),
                                        tierMessage: DiaryCopy.tierNotice(definition, .elite))
        return DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: [diary], notices: [notice])
    }

    /// Elite finishes the diary — "usually Elite is last" (DESIGN.md §1) —
    /// rather than Hard, so the fixture's copy ("all of the elite tasks")
    /// and the diary-complete headline agree (coordinator review, 28 Sep).
    private static func diaryCompleteBook() -> DiariesPayload {
        let elite = tierPayload(.elite, tasks: [task(id: "x1", text: "Hike with 1,345 m of ascent in one outing")],
                                lampName: "Radiant Lamp")
        let others = [tierPayload(.easy, tasks: [task(id: "e1", text: "easy")], lampName: "Lesser Lamp"),
                      tierPayload(.medium, tasks: [task(id: "m1", text: "medium")], lampName: "Standard Lamp"),
                      tierPayload(.hard, tasks: [task(id: "h1", text: "hard")], lampName: "Greater Lamp")]
        let diary = DiaryPayload(id: "hills", name: "Hills", motto: "Up is the only way.", icon: "hills",
                                 tiers: others + [elite])
        let definition = DiaryCatalogue.builtIn.diaries.first { $0.id == "hills" }!
        let notice = DiaryNoticePayload(taskID: "x1", diary: "hills", tier: .elite, completedAt: Date(),
                                        message: DiaryCopy.taskNotice(definition, .elite),
                                        tierMessage: DiaryCopy.tierNotice(definition, .elite))
        return DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: [diary], notices: [notice])
    }

    private static func catchUpBook() -> DiariesPayload {
        let ids: [(DiaryID, String)] = [("barbell", "Barbell"), ("dumbbell", "Dumbbell"), ("road", "Road"), ("hills", "Hills")]
        var diaries: [DiaryPayload] = []
        var notices: [DiaryNoticePayload] = []
        for (id, name) in ids {
            let t = tierPayload(.easy, tasks: [task(id: "\(id.rawValue)-1", text: "\(name) easy task")], lampName: "Lesser Lamp")
            diaries.append(DiaryPayload(id: id, name: name, motto: "—", icon: id.rawValue, tiers: [t]))
            let definition = DiaryCatalogue.builtIn.diaries.first { $0.id == id }
            notices.append(DiaryNoticePayload(taskID: "\(id.rawValue)-1", diary: id, tier: .easy, completedAt: Date(),
                                              message: definition.map { DiaryCopy.taskNotice($0, .easy) } ?? "Well done!",
                                              tierMessage: definition.map { DiaryCopy.tierNotice($0, .easy) } ?? "Congratulations!"))
        }
        return DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: diaries, notices: notices)
    }
}
