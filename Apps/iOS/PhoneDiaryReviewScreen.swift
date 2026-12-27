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
    @State private var place = ChallengesPlace()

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
            return page.tiers.flatMap(\.tasks).first { !$0.isDone && $0.progressFraction != nil }?.id
        }
    }

    var body: some View {
        Group {
            if mode == "page", let diary = focusedDiary {
                NavigationStack {
                    PhoneDiaryPageScreen(diary: diary, diaries: diaries, openedTask: $place.task,
                                         example: $place.example, scrollToTaskID: scrollTarget(diary))
                }
            } else {
                PhoneAchievementsScreen(diaries: diaries, place: place)
            }
        }
        .preferredColorScheme(.dark)
    }
}


#if DEBUG
/// Native interaction qualification uses the production shell/store and a cached
/// server receipt, with the smoke launch's unconfigured, in-memory settings.
/// No new network endpoint, proof shortcut or reward-grant behavior is involved.
struct PhoneVisitorQualificationScreen<Content: View>: View {
    let settings: ConnectionSettings
    let cardio: CardioAwardStore
    @ViewBuilder var content: (PhoneRandomEventStore) -> Content
    @State private var events: PhoneRandomEventStore?
    @State private var failure: String?

    var body: some View {
        Group {
            if let events { content(events) }
            else if let failure { Text(failure) }
            else { ProgressView() }
        }
        .task {
            guard events == nil else { return }
            // This harness is only valid with the no-credentials smoke launch.
            guard settings.configuration == nil else { failure = "Use the UI smoke launch"; return }
            let instant = Date()
            let mode = ProcessInfo.processInfo.environment["IRONROAD_VISITOR_QUALIFICATION"] ?? "arrival"
            let completed = mode == "farewell" || mode == "stamp"
            let departed = mode == "departure"
            let lifting = mode == "quarryman"
            let expiry = instant.addingTimeInterval(completed || departed ? -120 : mode == "expiry" ? 15 : 259_200)
            let event = RandomEventPayload(id: 42, visitorID: lifting ? .quarryman : .roadwarden,
                templateID: lifting ? .effortsOnSkill : .distanceOuting,
                params: .init(skill: lifting ? .chest : .endurance, target: lifting ? 5 : 5_000),
                conditionText: lifting ? "Make five efforts in one sitting" : "Cover 5 km in one outing",
                pitch: .atLevel, targetLevel: 20, lampGrade: .lesser, cosmeticAlreadyOwned: false,
                arrivedAt: instant.addingTimeInterval(-3_600), departsAt: expiry,
                completedAt: completed ? expiry.addingTimeInterval(-60) : nil,
                reward: completed ? [.init(itemID: "lamp_lesser", quantity: 1)] : [],
                rewardWorkoutID: completed ? "qualification-proof" : nil, progress: lifting ? 3 : nil)
            var document = PhoneRandomEventDocument()
            document.cachedAt = instant
            document.cachedPayload = .init(enabled: !completed,
                active: completed || departed || mode == "bare" ? nil : event,
                completed: completed ? [event] : [], departed: departed ? [event] : [],
                serverNow: instant, liftingEnabled: lifting)
            document.presentations["42"] = .init(stage: mode == "stamp" ? "stamp" : completed ? "farewell" :
                ["expiry", "quarryman", "roadwarden-board"].contains(mode) ? "board" : "arrival")
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("visitor-qualification-\(UUID().uuidString)")
            let persistence = PhoneRandomEventPersistence(rootOverride: root)
            do {
                let scope = RecoveryEnergyScopeIdentity.make(baseURL: settings.cacheBaseURL, readKey: settings.readKey)
                try await persistence.save(document, scope: scope)
                let store = PhoneRandomEventStore(settings: settings, cardioAwards: cardio, persistence: persistence)
                await store.refresh()
                events = store
            } catch { failure = "Visitor fixture could not load: \(error)" }
        }
    }
}
#endif
