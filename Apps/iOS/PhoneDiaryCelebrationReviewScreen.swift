import Combine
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
/// (a 3-task workout), `tier`, `elite`, `diary`, `catchUp` or `rank` (a task
/// that reaches a new rank: `next@1` in the steps turns to its page).
/// `IRONROAD_DIARY_CELEBRATION_REVIEW_MS` picks the frozen elapsed time
/// (defaults to a representative mid-fireworks instant per kind).
/// `IRONROAD_DIARY_CELEBRATION_REVIEW_TIER` (`easy`, `medium`, `hard` or
/// `elite`) picks which tier the `tier` kind finishes, and so which lamp.
/// `IRONROAD_DIARY_CELEBRATION_REVIEW_STEPS` changes the window under the page
/// and presses its buttons by the clock (`ReviewSteps`).
struct PhoneDiaryCelebrationReviewScreen: View {
    @StateObject private var diaries: PhoneDiaryStore
    @StateObject private var queue: PhoneDiaryCelebrationQueue
    @StateObject private var tally: ReviewTally

    private static var kind: String { ProcessInfo.processInfo.environment["IRONROAD_DIARY_CELEBRATION_REVIEW_KIND"] ?? "task" }
    /// `IRONROAD_DIARY_CELEBRATION_REVIEW_MS=live` plays the celebration in
    /// real time so it can be tapped through by hand in a simulator.
    private static var elapsedMS: Int? {
        let raw = ProcessInfo.processInfo.environment["IRONROAD_DIARY_CELEBRATION_REVIEW_MS"]
        if raw == "live" { return nil }
        if let raw, let value = Int(raw) { return value }
        switch kind {
        case "session": return 950
        case "tier": return 1_450
        case "elite", "diary": return 1_750
        case "catchUp": return 400
        default: return 740
        }
    }

    /// `IRONROAD_DIARY_CELEBRATION_REVIEW_CLAIM=succeed` (or `fail`) stands in
    /// for the diary claim, so the chest's full open (or its shake) can be
    /// seen without a server. Review mode only. `succeed:3` answers after three
    /// seconds, long enough to change the window while the claim is on its way.
    private static func claimOverride(_ tally: ReviewTally) -> ((DiaryID, DiaryTier) async -> PhoneDiaryStore.CelebrationClaimOutcome)? {
        let words = (ProcessInfo.processInfo.environment["IRONROAD_DIARY_CELEBRATION_REVIEW_CLAIM"] ?? "").split(separator: ":")
        guard let first = words.first, first == "succeed" || first == "fail" else { return nil }
        let seconds = words.dropFirst().first.flatMap { Double($0) } ?? 0.3
        return { _, _ in
            tally.claims += 1
            try? await Task.sleep(for: .seconds(seconds))
            return first == "succeed" ? .succeeded : .failed
        }
    }

    /// `IRONROAD_DIARY_CELEBRATION_REVIEW_CHEST=closed` starts on the reward
    /// chest screen, shut; `IRONROAD_DIARY_CELEBRATION_REVIEW_OPENED_MS` shows
    /// it opened this many milliseconds ago, for frozen screenshots of the
    /// rewards rising out.
    private static var chestOpenedAgoMS: Int? {
        ProcessInfo.processInfo.environment["IRONROAD_DIARY_CELEBRATION_REVIEW_OPENED_MS"].flatMap(Int.init)
    }
    private static var showsChest: Bool {
        chestOpenedAgoMS != nil || ProcessInfo.processInfo.environment["IRONROAD_DIARY_CELEBRATION_REVIEW_CHEST"] != nil
    }

    init() {
        let book = Self.book(for: Self.kind)
        let store = PhoneDiaryStore(settings: .preview(), initialBook: book)
        _diaries = StateObject(wrappedValue: store)
        let queue = PhoneDiaryCelebrationQueue(diaries: store)
        let tally = ReviewTally(queue)
        queue.claimOverride = Self.claimOverride(tally)
        _queue = StateObject(wrappedValue: queue)
        _tally = StateObject(wrappedValue: tally)
    }

    var body: some View {
        Color.clear
            .task {
                queue.presentIfNeeded(workoutName: Self.workoutName)
            }
            .fullScreenCover(isPresented: .constant(true)) {
                PhoneDiaryCelebrationView(queue: queue, diaries: diaries,
                    previewElapsedMS: Self.elapsedMS, previewShowsChest: Self.showsChest,
                    previewChestOpenedAgoMS: Self.chestOpenedAgoMS)
                    .modifier(ReviewSteps(queue: queue, tally: tally))
            }
    }

    // MARK: - Fixtures

    /// The prototype's own sample data (`prototype.html`, `VARIANTS` and
    /// `BASE`), so a review frame can sit beside the prototype's frame for
    /// the same variant with the same words and counts.
    private static var workoutName: String {
        switch kind {
        case "task": "Morning Run"
        case "session": "Lower Body A"
        case "tier", "elite": "Push Day A"
        case "diary": "Three Peaks: Ben Nevis"
        default: "Lower Body A"
        }
    }

    private static let lamps: [DiaryTier: (String, String)] = [
        .easy: ("lamp_lesser", "Lesser Lamp"), .medium: ("lamp_standard", "Standard Lamp"),
        .hard: ("lamp_greater", "Greater Lamp"), .elite: ("lamp_radiant", "Radiant Lamp")
    ]

    /// A tier of `total` tasks, the first `done` of them complete. `named`
    /// gives real wording (and ids) to the tier's first tasks.
    private static func tier(_ tier: DiaryTier, diary: String, done: Int, total: Int,
                             named: [(id: String, text: String)] = [], cosmetic: DiaryRewardItemPayload? = nil,
                             claimed: Bool = false) -> DiaryTierPayload {
        let tasks = (0..<total).map { index -> DiaryTaskPayload in
            let name = index < named.count ? named[index] : ("\(diary)-\(tier.rawValue)-\(index)", "Sample \(tier.rawValue) task \(index + 1)")
            let completedAt: Date? = index < done ? Date() : nil
            return DiaryTaskPayload(id: name.0, text: name.1, detail: nil, completedAt: completedAt,
                                    evidence: completedAt == nil ? nil : "done", progress: nil, strike: nil, points: 10)
        }
        let lamp = lamps[tier]!
        var items = [DiaryRewardItemPayload(itemID: lamp.0, name: lamp.1, quantity: 1)]
        if let cosmetic { items.append(cosmetic) }
        return DiaryTierPayload(tier: tier, name: DiaryCopy.tierName(tier), tasks: tasks, completedCount: done,
                                taskCount: total, reward: DiaryRewardPayload(items: items, claimable: done == total,
                                                                             claimedAt: claimed ? Date() : nil))
    }

    private static func diary(_ id: String, _ name: String, icon: String, done: [Int], totals: [Int],
                               named: [DiaryTier: [(id: String, text: String)]] = [:],
                               cosmetic: DiaryRewardItemPayload? = nil) -> DiaryPayload {
        let tiers = DiaryTier.allCases.enumerated().map { index, t in
            tier(t, diary: id, done: done[index], total: totals[index], named: named[t] ?? [],
                 cosmetic: t == .elite ? cosmetic : nil)
        }
        return DiaryPayload(id: DiaryID(rawValue: id)!, name: name, motto: "—", icon: icon, tiers: tiers)
    }

    private static func notice(_ taskID: String, diary: String, tier: DiaryTier, finishesTier: Bool) -> DiaryNoticePayload {
        let definition = DiaryCatalogue.builtIn.diaries.first { $0.id.rawValue == diary }!
        return DiaryNoticePayload(taskID: taskID, diary: DiaryID(rawValue: diary)!, tier: tier, completedAt: Date(),
                                  message: DiaryCopy.taskNotice(definition, tier),
                                  tierMessage: finishesTier ? DiaryCopy.tierNotice(definition, tier) : nil)
    }

    private static func book(for kind: String) -> DiariesPayload {
        switch kind {
        case "session": return sessionBook()
        case "collapsed": return collapsedBook()
        case "tier": return tierBook()
        case "elite": return eliteBook()
        case "diary": return diaryCompleteBook()
        case "catchUp": return catchUpBook()
        case "rank":
            return singleTaskBook().scoring(AchievementScore.payload(points: 610, reached: 3, isNew: true))
        default: return singleTaskBook()
        }
    }

    /// "Single task": Road, easy, 3 of 4 after the run.
    private static func singleTaskBook() -> DiariesPayload {
        let road = diary("road", "Road", icon: "road", done: [3, 0, 0, 0], totals: [4, 6, 5, 5],
                         named: [.easy: [("road-e1", "Run 1 km."), ("road-e2", "Run 3 km."), ("road-run5", "Run 5 km in one outing.")]])
        return DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: [road],
                              notices: [notice("road-run5", diary: "road", tier: .easy, finishesTier: false)])
    }

    /// "Three tasks, one workout": two Barbell medium tasks and a Core easy one.
    private static func sessionBook() -> DiariesPayload {
        let barbell = diary("barbell", "Barbell", icon: "barbell", done: [6, 5, 1, 0], totals: [6, 6, 7, 6],
                            named: [.medium: [("b-m1", "Medium one"), ("b-m2", "Medium two"), ("b-m3", "Medium three"),
                                              ("b1", "Squat your body weight for five reps in one set."),
                                              ("b2", "Deadlift 1.25 × your body weight for five reps in one set.")]])
        let core = diary("core", "Core", icon: "shield", done: [2, 0, 0, 0], totals: [4, 5, 5, 4],
                         named: [.easy: [("c-e1", "Easy one"), ("c1", "Hold a plank for 60 seconds.")]])
        return DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: [barbell, core], notices: [
            notice("b1", diary: "barbell", tier: .medium, finishesTier: false),
            notice("b2", diary: "barbell", tier: .medium, finishesTier: false),
            notice("c1", diary: "core", tier: .easy, finishesTier: false)
        ])
    }

    /// More than three tasks in one visit: one already-ticked card whose
    /// checklist scrolls.
    private static func collapsedBook() -> DiariesPayload {
        let names = [("b1", "Squat your body weight for five reps in one set."),
                     ("b2", "Deadlift 1.25 × your body weight for five reps in one set."),
                     ("b3", "Bench press three quarters of your body weight for five reps."),
                     ("b4", "Overhead press half your body weight for five reps."),
                     ("b5", "Row your body weight for five reps in one set.")]
        let barbell = diary("barbell", "Barbell", icon: "barbell", done: [6, 5, 0, 0], totals: [6, 6, 7, 6],
                            named: [.medium: names])
        return DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: [barbell],
                              notices: names.map { notice($0.0, diary: "barbell", tier: .medium, finishesTier: false) })
    }

    /// "Tier complete": Barbell medium by default, finished by the bench press.
    private static func tierBook() -> DiariesPayload {
        let tier = ProcessInfo.processInfo.environment["IRONROAD_DIARY_CELEBRATION_REVIEW_TIER"]
            .flatMap(DiaryTier.init(rawValue:)) ?? .medium
        let totals = [6, 6, 7, 6]
        let finished = DiaryTier.allCases.firstIndex(of: tier) ?? 1
        let done = totals.indices.map { $0 <= finished ? totals[$0] : ($0 == finished + 1 ? 1 : 0) }
        let names = (1..<totals[finished]).map { ("b-m\($0)", "Tier task \($0)") } +
            [("b-bench", "Bench press three quarters of your body weight for five reps in one set.")]
        let barbell = diary("barbell", "Barbell", icon: "barbell", done: done, totals: totals,
                            named: [tier: names])
        return DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: [barbell],
                              notices: [notice("b-bench", diary: "barbell", tier: tier, finishesTier: true)])
    }

    /// An Elite tier that does not finish the diary (Hard still open).
    private static func eliteBook() -> DiariesPayload {
        let names = (1...5).map { ("b-x\($0)", "Elite task \($0)") } +
            [("b-elite", "Bench press 1.5 × your body weight for five reps in one set.")]
        let barbell = diary("barbell", "Barbell", icon: "barbell", done: [6, 6, 4, 6], totals: [6, 6, 7, 6],
                            named: [.elite: names],
                            cosmetic: DiaryRewardItemPayload(itemID: "knurled_tabard", name: "Barbell Vest", quantity: 1))
        return DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: [barbell],
                              notices: [notice("b-elite", diary: "barbell", tier: .elite, finishesTier: true)])
    }

    /// "Elite, diary complete": Hills, finished by the Three Peaks climb.
    private static func diaryCompleteBook() -> DiariesPayload {
        let names = (1...3).map { ("h-x\($0)", "Elite task \($0)") } +
            [("h-peaks", "Climb 3,064 m inside 24 hours, the ascent of the National Three Peaks.")]
        let hills = diary("hills", "Hills", icon: "hills", done: [4, 5, 4, 4], totals: [4, 5, 4, 4],
                          named: [.elite: names],
                          cosmetic: DiaryRewardItemPayload(itemID: "summit_hood", name: "Mountain Hood", quantity: 1))
        return DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: [hills],
                              notices: [notice("h-peaks", diary: "hills", tier: .elite, finishesTier: true)])
    }

    private static func catchUpBook() -> DiariesPayload {
        let ids: [(String, String, String)] = [("barbell", "Barbell", "barbell"), ("dumbbell", "Dumbbell", "dumbbell"),
                                               ("road", "Road", "road"), ("hills", "Hills", "hills")]
        var diaries: [DiaryPayload] = []
        var notices: [DiaryNoticePayload] = []
        for (id, name, icon) in ids {
            diaries.append(diary(id, name, icon: icon, done: [1, 0, 0, 0], totals: [1, 4, 4, 4],
                                 named: [.easy: [("\(id)-1", "\(name) easy task")]]))
            notices.append(notice("\(id)-1", diary: id, tier: .easy, finishesTier: true))
        }
        return DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: diaries, notices: notices)
    }
}

/// How often the page on show began and a claim was asked for.
@MainActor
private final class ReviewTally: ObservableObject {
    @Published var starts = 0
    @Published var claims = 0
    private var watch: AnyCancellable?

    init(_ queue: PhoneDiaryCelebrationQueue) {
        watch = queue.$show.map(\.start).removeDuplicates().sink { [unowned self] in if $0 != nil { starts += 1 } }
    }
}

/// Turns and narrows the window under a celebration that is playing, and presses
/// its buttons, by the clock: `1376x1032@0,834x1210@2,390x844@3,chest@9,open@10`
/// is a window of each size from that second on, then Continue, then Open chest.
/// The words at the foot count how often the page began and how often it claimed,
/// so a picture shows whether either happened twice.
private struct ReviewSteps: ViewModifier {
    let queue: PhoneDiaryCelebrationQueue
    @ObservedObject var tally: ReviewTally
    @State private var window: CGSize?

    private static let steps: [(what: String, at: Double)] =
        (ProcessInfo.processInfo.environment["IRONROAD_DIARY_CELEBRATION_REVIEW_STEPS"] ?? "")
            .split(separator: ",").compactMap { step in
                let parts = step.split(separator: "@")
                guard parts.count == 2, let at = Double(parts[1]) else { return nil }
                return (String(parts[0]), at)
            }

    func body(content: Content) -> some View {
        if Self.steps.isEmpty {
            content
        } else {
            GeometryReader { screen in
                let size = window ?? screen.size
                content
                    .safeAreaPadding(.top, 24)
                    .frame(width: size.width, height: size.height)
                    .clipped()
                    .scaleEffect(min(1, min(screen.size.width / size.width, screen.size.height / size.height)))
                    .position(x: screen.size.width / 2, y: screen.size.height / 2)
            }
            .background(Color.black)
            .overlay(alignment: .bottomLeading) {
                Text("begun \(tally.starts) · claimed \(tally.claims)")
                    .font(IronroadStyle.gameFont(size: 16)).foregroundStyle(.white)
                    .padding(4).background(Color.black)
            }
            .ignoresSafeArea()
            .task {
                var now = 0.0
                for step in Self.steps {
                    try? await Task.sleep(for: .seconds(max(0, step.at - now)))
                    now = step.at
                    press(step.what)
                }
            }
        }
    }

    private func press(_ what: String) {
        let sides = what.split(separator: "x").compactMap { Double($0) }
        if sides.count == 2 {
            withAnimation(.easeInOut(duration: 0.4)) { window = CGSize(width: sides[0], height: sides[1]) }
        } else if what == "chest" {
            queue.showChest()
        } else if what == "next" {
            queue.advance()
        } else if what == "close" {
            queue.closeAll()
        } else if what == "claim", case .catchUp(let page)? = queue.currentPage {
            queue.claimAll(page)
        } else if what == "open", case .tier(let page)? = queue.currentPage {
            queue.openChest(page)
        }
    }
}
