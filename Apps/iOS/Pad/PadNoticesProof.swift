#if DEBUG
import IronroadCore
import SwiftUI

/// The bell, each banner and toast, and each stage of a visit, opened by
/// `--ironroad-open=` for a picture. The shell, its inbox and the encounter are
/// the real ones; every answer comes from this file and nothing is stored.
///
/// `bell`, `bell/empty`, `bell/cleared`, `bell/long`
/// `banner/result`, `banner/levelup`, `banner/pet`, `banner/waiting`
/// `toast/xp`, `toast/item`
/// `visitor/<stage>`, then `quarryman` for one whose painting is still to come,
/// `open` for a challenge not yet met, or `leaving` for one that never was
///
/// A last word such as `1133x744` draws the whole of it in a window of that
/// size, and `turn` narrows the window past the iPhone's layout and back.
struct PadNoticesProof<Shell: View>: View {
    private let shell: (PhoneNotificationCoordinator, PhoneEquipmentViewModel) -> Shell
    private let words = PadNoticesSample.words
    @StateObject private var notifications: PhoneNotificationCoordinator
    @StateObject private var equipment: PhoneEquipmentViewModel
    @State private var window = PadNoticesSample.window
    @State private var celebrations = PadCelebrationCount()

    init(@ViewBuilder shell: @escaping (PhoneNotificationCoordinator, PhoneEquipmentViewModel) -> Shell) {
        self.shell = shell
        _notifications = StateObject(wrappedValue: PadNoticesSample.coordinator())
        _equipment = StateObject(wrappedValue: PadNoticesSample.equipment())
    }

    var body: some View {
        GeometryReader { proxy in
            if let window {
                content
                    .safeAreaPadding(.top, 24).safeAreaPadding(.bottom, 20)
                    .frame(width: window.width, height: window.height)
                    .clipped()
                    .scaleEffect(min(1, proxy.size.width / window.width, proxy.size.height / window.height))
                    .frame(width: proxy.size.width, height: proxy.size.height)
            } else {
                content
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if words.contains("turn") {
                Text("Celebrated \(celebrations.count)").font(IronroadStyle.gameFont(size: 16))
                    .foregroundStyle(IronroadStyle.figure).padding(8).background(IronroadStyle.inset)
            }
        }
        .background { if window != nil { Color(red: 0.2, green: 0.2, blue: 0.2).ignoresSafeArea() } }
        .environment(\.celebrationFeedback, celebrations)
        .environment(\.workoutMoment, TrainFixture.moment)
        .preferredColorScheme(.dark)
        .task { await act() }
        .task {
            guard words.contains("turn") else { return }
            let wide = window
            for size in [CGSize(width: 620, height: 900), wide] {
                try? await Task.sleep(for: .seconds(4))
                window = size
            }
        }
    }

    @ViewBuilder private var content: some View {
        if words.first == "visitor" {
            let sample = PadNoticesSample.visit(words)
            PhoneRandomEventEncounter(notice: sample.notice, stage: sample.stage,
                artwork: RandomEventArtwork(visitorID: sample.notice.visitorID),
                advance: {}, skip: {}, referenceDate: PadNoticesSample.now)
        } else {
            shell(notifications, equipment)
        }
    }

    private func act() async {
        let inbox = notifications.inbox
        switch (words.first, words.dropFirst().first) {
        case ("bell", let state):
            if state == "cleared" { inbox.clearNotifications() }
            // Changing page shuts the panel, so it waits for the first page to stand.
            try? await Task.sleep(for: .seconds(3))
            inbox.openInbox()
        case ("banner", "waiting"):
            await inbox.refresh(evaluateLaunchRule: true)
        case ("toast", "item"):
            // Worn again and again, because each notice is gone in two seconds.
            for _ in 0..<40 {
                await equipment.refresh()
                await equipment.equip(copyID: equipment.state.items.first?.copyID ?? "")
                try? await Task.sleep(for: .seconds(1.5))
            }
        case ("banner", _), ("toast", _):
            try? await Task.sleep(for: .seconds(2))
            await inbox.handle(userInfo: ["route": "workout_outcome", "schema_version": 1,
                                          "event_id": PadNoticesSample.outcomes[0].id], origin: .foreground)
        default: break
        }
    }
}

extension PadNoticesProof where Shell == EmptyView {
    static var isRequested: Bool {
        ["bell", "banner", "toast", "visitor"].contains(PadNoticesSample.words.first ?? "")
    }
}

/// How many times anything was felt, so a turn that plays one again is caught.
@MainActor @Observable
private final class PadCelebrationCount: CelebrationFeedbackPlaying {
    private(set) var count = 0
    func celebrate(_ size: CelebrationSize) { count += 1 }
}

@MainActor
private enum PadNoticesSample {
    nonisolated static let now = Date(timeIntervalSince1970: 1_791_313_500)

    static let words: [String] = {
        if TrainFixture.board == .petBanner { return ["banner", "pet"] }
        let prefix = "--ironroad-open="
        return ProcessInfo.processInfo.arguments.first { $0.hasPrefix(prefix) }
            .map { $0.dropFirst(prefix.count).split(separator: "/").map(String.init) } ?? []
    }()

    static var window: CGSize? {
        words.lazy.compactMap { word -> CGSize? in
            let sides = word.split(separator: "x").compactMap { Double($0) }
            return sides.count == 2 ? CGSize(width: sides[0], height: sides[1]) : nil
        }.first
    }

    // MARK: Visits

    static func visit(_ words: [String]) -> (notice: RandomEventNotice, stage: RandomEventPresentationStage) {
        let stage = words.lazy.compactMap(RandomEventPresentationStage.init(rawValue:)).first ?? .arrival
        let isUnpainted = words.contains("quarryman")
        let isLeaving = words.contains("leaving")
        let isMet = !isLeaving && !words.contains("open")
            && [.stamp, .board, .casket, .opening, .lamp, .cosmetic, .farewell].contains(stage)
        let visitor = RandomEventVisitors.visitor(for: isUnpainted ? .quarryman : .roadwarden)
        let event = RandomEventPayload(id: 42, visitorID: visitor.id,
            templateID: isUnpainted ? .effortsOnSkill : .distanceOuting,
            params: .init(skill: isUnpainted ? .chest : .endurance, target: isUnpainted ? 5 : 8_000),
            conditionText: isUnpainted ? "Make five efforts in one sitting" : "Cover 8 km in one outing",
            pitch: .atLevel, targetLevel: 20, lampGrade: .greater, cosmeticAlreadyOwned: false,
            arrivedAt: now.addingTimeInterval(-3_600), departsAt: now.addingTimeInterval(14 * 86_400 - 3_600),
            completedAt: isMet ? now : nil,
            reward: isMet ? [.init(itemID: "lamp_greater", quantity: 1),
                             .init(itemID: visitor.cosmeticItemID.rawValue, quantity: 1)] : [],
            rewardWorkoutID: isMet ? "proof" : nil, progress: isUnpainted ? (isMet ? 5 : 3) : nil)
        return (RandomEventNotice(event: event, bestMetres: isUnpainted ? 0 : isMet ? 8_400 : 4_600,
                                  checking: false, isDeparture: isLeaving), stage)
    }

    // MARK: Results

    static func coordinator() -> PhoneNotificationCoordinator {
        let archive = PhoneNotificationArchive()
        if words.first == "bell", words.dropFirst().first != "empty" {
            var history = PhoneNotificationArchive.Document()
            history.entries = (words.contains("long") ? (0..<6).flatMap { round in results(round: round) } : results(round: 0))
                .map { .outcome($0) }
            history.readIDs = Set(history.entries.dropFirst(3).map(\.id))
            history.waitingForgeIDs = []
            history.unaskedIDs = []
            try? archive.save(history, scope: PhoneOutcomeConnectionIdentity.isolated.readScope)
        }
        let inbox = PhoneOutcomeInbox(clientProvider: { client }, notificationArchive: archive)
        return PhoneNotificationCoordinator(center: SilentCentre(), application: SilentApplication(),
            installation: NotificationInstallation(platform: .ios), environmentProvider: { nil },
            appVersion: "0", inbox: inbox)
    }

    /// What the asked-for banner or toast is about.
    static let outcomes: [WorkoutOutcomePayload] = {
        let all = results(round: 0)
        switch (words.first, words.dropFirst().first) {
        case ("banner", "waiting"): return [all[1], all[0]]
        case ("banner", "levelup"): return [result(9, "Pull A", at: 0, [.back: (61, 63)], power: nil)]
        case ("banner", "pet"): return [result(10, "Push A", at: 0, [:], power: nil, pets: [.chest])]
        case ("toast", _): return [all[3]]
        case ("banner", _): return [result(8, "Bench day", at: 0, [:], power: nil, reward: .sealed(dropID: "proof", clueCasket: false))]
        default: return []
        }
    }()

    private static var client: WorkoutOutcomeClient {
        let outcomes = outcomes
        return WorkoutOutcomeClient(baseURL: URL(string: "https://notices-proof.invalid")!, readKey: "proof-read",
            notificationWriteKey: "proof-receipt", transport: .init(send: { request in
                let path = request.url!.path
                let data: Data
                if path == "/outcomes" {
                    data = try APIJSONCoding.encode(Page(outcomes: outcomes, unseenCount: outcomes.count))
                } else if let outcome = outcomes.first(where: { path.contains($0.id) }) {
                    data = try APIJSONCoding.encode(outcome)
                } else { throw WorkoutOutcomeClientError.notFound }
                return (data, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }))
    }

    private struct Page: Encodable {
        let schemaVersion = 1
        let outcomes: [WorkoutOutcomePayload]
        let unseenCount: Int
        let hasMore = false
    }

    private static func results(round: Int) -> [WorkoutOutcomePayload] {
        let start = round * 4
        return [
            result(start + 1, "Pull A", at: start, [.back: (61, 63), .biceps: (55, 56), .forearms: (50, 51)], power: true),
            result(start + 2, "Push A", at: start + 1, [.chest: (53, 55), .shoulders: (59, 60), .triceps: (52, 54)], power: nil),
            result(start + 3, "Long row", at: start + 3, [.endurance: (47, 52), .conditioning: (33, 38)], power: nil),
            result(start + 4, "Walking", at: start + 4, [:], power: nil)
        ]
    }

    private static func result(_ number: Int, _ title: String, at daysAgo: Int, _ raised: [Skill: (Int, Int)],
                               power: Bool?, reward: WorkoutOutcomeReward? = nil, pets: [Skill] = []) -> WorkoutOutcomePayload {
        let date = now.addingTimeInterval(-86_400 * Double(daysAgo))
        let isQuiet = raised.isEmpty
        let rows = Skill.allCases.map { skill -> WorkoutOutcomeSkillProgression in
            // High enough that Power moves with the big lifts when it is asked to.
            let (before, after) = raised[skill] ?? (power == true ? (48, 48) : (30, 30))
            let start = Double(LevelCurve.xp(forLevel: before))
            let earned = isQuiet && skill == .endurance ? 1_036 : 0
            return .init(skill: skill, totalXPBefore: start,
                         totalXPAfter: raised[skill] == nil ? start + Double(earned) : Double(LevelCurve.xp(forLevel: after)),
                         levelBefore: before, levelAfter: after)
        }
        let awards = rows.filter { $0.totalXPAfter > $0.totalXPBefore }.map {
            WorkoutOutcomeSkillAward(skill: $0.skill, xpAwarded: $0.totalXPAfter - $0.totalXPBefore,
                totalXPBefore: $0.totalXPBefore, totalXPAfter: $0.totalXPAfter,
                levelBefore: $0.levelBefore, levelAfter: $0.levelAfter)
        }
        let progression = WorkoutOutcomeProgressionSnapshot(asOf: date, skills: rows)
        let total = awards.reduce(0) { $0 + $1.xpAwarded }
        let words = try! WorkoutOutcomePresenter.make(facts: .init(workoutTitle: title, totalXP: total,
            skillAwards: awards, reward: reward, progression: progression),
            preferences: .defaults, content: EnglishWorkoutOutcomeContentV1()).presentation
        return WorkoutOutcomePayload(schemaVersion: 2, id: "evt_" + String(format: "%032llx", Int64(number)),
            source: .hevy, sourceWorkoutID: "proof-\(number)", workoutID: "proof-\(number)", workoutTitle: title,
            occurredAt: date, finalizedAt: date,
            energyXP: .init(status: .neutralUnavailable, tier: nil, multiplierNumerator: 1, multiplierDenominator: 1),
            totalXP: total, totalLevelBefore: rows.reduce(0) { $0 + $1.levelBefore },
            totalLevelAfter: rows.reduce(0) { $0 + $1.levelAfter }, skillAwards: awards, reward: reward,
            presentation: words, seenAt: nil, progression: progression, petWins: pets)
    }

    // MARK: Equipment

    static func equipment() -> PhoneEquipmentViewModel {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://notices-proof.invalid"
        settings.readKey = "proof-read"
        settings.appWriteKey = "proof-write"
        return PhoneEquipmentViewModel(settings: settings, transport: { request in
            let item = OwnedEquipmentItemPayload(item: EquipmentCatalog.ironboundBarbell, sourceWorkoutID: "proof",
                acquiredAt: now, isEquipped: request.httpMethod == "PUT")
            return (try JSONEncoder().encode(EquipmentStatePayload(items: [item])),
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }, feedback: PadCelebrationCount())
    }
}

@MainActor
private final class SilentCentre: PhoneNotificationCenterClient {
    func registerPhaseOneCategories() {}
    func authorizationState() async -> PhoneNotificationAuthorizationState { .denied }
    func requestAuthorization() async throws -> Bool { false }
    func removeDelivered() {}
}

@MainActor
private final class SilentApplication: PhoneRemoteNotificationApplication {
    var isInBackground: Bool { false }
    func registerForRemoteNotifications() {}
    func unregisterForRemoteNotifications() {}
}
#endif
