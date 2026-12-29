import Foundation
import IronroadCore
import Logging

/// What the server says about fading: beside a workout's result, and in the
/// notices, which are worded when they are sent and not when they are queued.
public struct FadingNotices: Sendable {
    let decay: any DecayDigestStore
    let holding: @Sendable (UserID) async throws -> [HoldingWorkout]
    let now: @Sendable () -> Date

    public init(decay: any DecayDigestStore, holding: @escaping @Sendable (UserID) async throws -> [HoldingWorkout],
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.decay = decay
        self.holding = holding
        self.now = now
    }

    public init(decay: any DecayDigestStore, forecasts: XPForecastService?, now: @escaping @Sendable () -> Date = { Date() }) {
        self.init(decay: decay, holding: { try await forecasts?.holdingWorkouts(for: $0) ?? [] }, now: now)
    }

    /// Nil when the event is not a workout's, or fading is not switched on.
    public func saved(eventID: String, for user: UserID) async throws -> (workoutTitle: String, payload: WorkoutSavedPayload)? {
        guard let found = try await decay.saved(eventID: eventID, for: user) else { return nil }
        guard !found.payload.stillFading.isEmpty, now().timeIntervalSince(found.endedAt) < 2 * 86_400 else {
            return (found.workoutTitle, found.payload)
        }
        // The suggestion is about today, so it reads today's standing.
        let fading = try await fading(for: user)
        let next = HoldingWorkout.ranked((try? await holding(user)) ?? [], fading: fading).first
        return (found.workoutTitle, found.payload.suggesting(next.map {
            HoldingWorkout(id: $0.id, title: $0.title, skills: $0.holds(fading), lastDoneAt: $0.lastDoneAt)
        }))
    }

    private func fading(for user: UserID) async throws -> [Skill: SkillFading] {
        let now = now()
        guard let snapshot = try await decay.skillsSnapshot(at: now, for: user) else { return [:] }
        return snapshot.totals.reduce(into: [:]) { found, held in
            let drops = snapshot.dropDates[held.skill] ?? []
            found[held.skill] = SkillFading(level: held.level, best: snapshot.bestsHeld?.level(of: held), decayStartsAt: snapshot.decayStartsAt?[held.skill],
                                            dropsAt: drops.first, laterDropsAt: Array(drops.dropFirst()), now: now)
        }
    }

    /// The delivery with words that say what is fading, or as it was queued
    /// when there is nothing to add.
    func worded(_ delivery: ClaimedPushDelivery) async throws -> ClaimedPushDelivery {
        guard let owner = delivery.owner, delivery.intent == .alert else { return delivery }
        let stored = FadingNoticeCopy.Words(title: delivery.presentation.title, body: delivery.presentation.body)
        switch delivery.presentation.category {
        case .decayWarning:
            let now = now()
            guard let snapshot = try await decay.skillsSnapshot(at: now, for: owner) else { return delivery }
            // A skill trained since the warning was queued is left out of it.
            let drops = snapshot.totals.compactMap { held in
                snapshot.dropDates[held.skill]?.first.flatMap { date in
                    date.timeIntervalSince(now) <= DecayDigestConstants.warningSeconds
                        ? FadingNoticeCopy.Drop(skill: held.skill, level: held.level - 1, date: date) : nil
                }
            }
            guard let first = drops.min(by: { $0.date < $1.date }),
                  let words = FadingNoticeCopy.warning(drops: drops, workouts: (try? await holding(owner)) ?? [], now: now) else { return delivery }
            return try delivery.saying(words, icon: .skill(first.skill))
        case .levelUp:
            // One notice for each skill: only the first tells of the saving.
            if let notice = delivery.levelUpNotification, let first = delivery.levelUpNotices.first, notice != first { return delivery }
            guard let found = try await decay.saved(eventID: delivery.eventID, for: owner) else { return delivery }
            let isRegained: Bool = if case .skill(let skill)? = delivery.levelUpNotification?.subject {
                found.payload.saved.contains { $0.skill == skill && $0.isBackToBest && $0.levelAfter == $0.bestLevel }
            } else { false }
            return try delivery.saying(FadingNoticeCopy.saved(found.payload, workoutTitle: found.workoutTitle, keeping: isRegained ? nil : stored))
        case .workoutSummary:
            guard let found = try await decay.saved(eventID: delivery.eventID, for: owner) else { return delivery }
            return try delivery.saying(FadingNoticeCopy.saved(found.payload, workoutTitle: found.workoutTitle))
        case .rewardReady:
            guard let found = try await decay.saved(eventID: delivery.eventID, for: owner) else { return delivery }
            return try delivery.saying(FadingNoticeCopy.saved(found.payload, workoutTitle: found.workoutTitle, keeping: stored))
        default:
            return delivery
        }
    }
}

/// Sends every delivery on, worded first. Words that cannot be worked out
/// never hold a notice back: it goes as it was queued.
public struct FadingNoticeProvider: PushProvider {
    private let base: any PushProvider
    private let notices: FadingNotices
    private let logger: Logger

    public init(sendingThrough base: any PushProvider, notices: FadingNotices, logger: Logger) {
        self.base = base
        self.notices = notices
        self.logger = logger
    }

    public func send(_ delivery: ClaimedPushDelivery) async -> PushDeliveryResult {
        do { return await base.send(try await notices.worded(delivery)) } catch {
            logger.error("Could not word a notice about fading", metadata: ["error": .string(String(describing: error))])
            return await base.send(delivery)
        }
    }
}

extension ClaimedPushDelivery {
    /// The same delivery in other words, on the notice's own copy as well.
    func saying(_ words: FadingNoticeCopy.Words?, icon: WorkoutOutcomeIconToken? = nil) throws -> Self {
        guard let words else { return self }
        let old = presentation
        let notice = levelUpNotification?.saying(title: words.title, body: words.body)
        return Self(deliveryID: deliveryID, eventID: eventID, installationID: installationID, platform: platform, environment: environment,
            topic: topic, token: token, registrationRevision: registrationRevision, apnsID: apnsID, collapseID: collapseID,
            presentation: try WorkoutOutcomePresentationPayload(contentVersion: old.contentVersion, category: old.category,
                categoryIdentifier: old.categoryIdentifier, title: words.title, body: words.body, iconToken: icon ?? old.iconToken,
                actionIdentifier: old.actionIdentifier, actionTitle: old.actionTitle, route: old.route).validated(),
            terminalAt: terminalAt, expiresAt: expiresAt, leaseID: leaseID, attempt: attempt, levelUpNotification: notice,
            levelUpNotices: levelUpNotices.map { $0 == levelUpNotification ? notice ?? $0 : $0 },
            diaryTierNotification: diaryTierNotification, planNudge: planNudge, intent: intent, owner: owner)
    }
}
