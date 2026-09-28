import IronroadCore
import SwiftUI

/// Static, no-network review harness for the diaries screens (spec §4):
/// launched with `--ironroad-diaries-review`, it shows a fixed
/// `DiarySamples.review` book through the real production views, seeded
/// straight into a `PhoneDiaryStore` (never a fetch), so
/// `xcrun simctl io <udid> screenshot` alone captures each state — no
/// simulator interaction needed.
///
/// `IRONROAD_DIARY_REVIEW_MODE` picks `list` (the Achievements screen,
/// default) or `page` (one diary's page, pushed directly). In `page` mode,
/// `IRONROAD_DIARY_REVIEW_FOCUS` picks `claimed` (default: the diary
/// holding the sample's claimed/claimable tiers) or `struck` (the diary
/// holding its struck task).
struct PhoneDiaryReviewScreen: View {
    @StateObject private var diaries: PhoneDiaryStore
    @StateObject private var strengthStandards = PhoneStrengthStandardsStore(settings: .preview())

    init() {
        _diaries = StateObject(wrappedValue: PhoneDiaryStore(
            settings: .preview(), initialBook: DiarySamples.review(now: Date())
        ))
    }

    private var mode: String {
        ProcessInfo.processInfo.environment["IRONROAD_DIARY_REVIEW_MODE"] ?? "list"
    }
    private var focus: String {
        ProcessInfo.processInfo.environment["IRONROAD_DIARY_REVIEW_FOCUS"] ?? "claimed"
    }

    private var focusedDiary: DiaryPayload? {
        guard let book = diaries.book else { return nil }
        switch focus {
        case "struck":
            return book.diaries.first { $0.tiers.contains { $0.tasks.contains { $0.strike != nil } } }
        case "claimable":
            return book.diaries.first { $0.tiers.contains { $0.reward.claimable } } ?? book.diaries.first
        default:
            return book.diaries.first { $0.tiers.contains { $0.reward.claimedAt != nil || $0.reward.claimable } }
                ?? book.diaries.first
        }
    }

    /// Scrolls a single static screenshot straight to the state the focus
    /// asks for, with no simulator interaction: the struck task, the
    /// claimable tier's reward row, or (by default) the first open task
    /// with progress, so a done task, an open one and a reward row all
    /// land in the same frame.
    private func scrollTarget(_ diary: DiaryPayload) -> String? {
        let page = DiariesPresentation.page(diary)
        switch focus {
        case "struck":
            return page.tiers.flatMap(\.tasks).first { $0.struckNote != nil }?.id
        case "claimable":
            return page.tiers.first { $0.reward.claimable }.map { "reward-\($0.id.rawValue)" }
        default:
            return page.tiers.flatMap(\.tasks).first { !$0.isDone && $0.progressText != nil }?.id
        }
    }

    var body: some View {
        Group {
            if mode == "page", let diary = focusedDiary {
                NavigationStack {
                    PhoneDiaryPageScreen(diary: diary, diaries: diaries, scrollToTaskID: scrollTarget(diary))
                }
            } else {
                PhoneAchievementsScreen(diaries: diaries, strengthStandards: strengthStandards, path: .constant([]))
            }
        }
        .preferredColorScheme(.dark)
    }
}
