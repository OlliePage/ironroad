import Foundation
import IronroadCore

/// Presentation only: these values never grant, consume or acknowledge a reward.
public struct SmallCelebrationNotice: Sendable, Equatable, Identifiable {
    public enum Icon: Sendable, Equatable {
        case skill(Skill)
        case asset(String)
    }

    public let id: String
    public let configurationVersion: Int
    public let text: String
    public let icon: Icon

    public static func equipped(item: EquipmentItemDefinition, configurationVersion: Int) -> Self {
        .init(id: UUID().uuidString, configurationVersion: configurationVersion,
              text: "Equipped: \(item.name)", icon: .asset(item.assetName))
    }

    public static func worn(itemID: ItemID, configurationVersion: Int) -> Self? {
        guard let item = ItemCatalog.item(itemID) else { return nil }
        return .init(id: UUID().uuidString, configurationVersion: configurationVersion,
                     text: "Equipped: \(item.name)", icon: .asset(item.assetName))
    }

    /// Reuses the accepted terminal summary; current Stats deltas never rewrite its copy.
    public static func workoutXP(outcome: WorkoutOutcomePayload, configurationVersion: Int) -> Self? {
        guard let outcome = try? outcome.validated(), outcome.seenAt == nil, outcome.earnedXP,
              outcome.presentation.category == .workoutSummary,
              outcome.presentation.iconToken == .adventureLog,
              outcome.reward == nil, outcome.petWins.isEmpty, outcome.brokenGear.isEmpty,
              outcome.skillAwards.allSatisfy({ $0.levelAfter <= $0.levelBefore }),
              outcome.progression?.levelIncreases.isEmpty ?? true,
              // This goes by itself in two seconds. A lost level stays until it is closed.
              outcome.progression?.levelFalls.isEmpty ?? true else { return nil }
        return .init(id: "workout-xp:\(outcome.id)", configurationVersion: configurationVersion,
                     text: outcome.presentation.body, icon: .asset("NavLog"))
    }

    public static func lamp(outcome: LampRitualOutcome, configurationVersion: Int) -> Self? {
        guard !outcome.requestID.isEmpty, !outcome.duplicate, outcome.xp > 0,
              let grade = outcome.grade, grade <= .standard else { return nil }
        let xp = outcome.xp.formatted(.number.locale(Locale(identifier: "en_GB")))
        return .init(id: "lamp:\(outcome.requestID)", configurationVersion: configurationVersion,
                     text: "\(outcome.skill.displayName) +\(xp) XP", icon: .skill(outcome.skill))
    }

    public static func commonDrop(reveal: SealedRewardReveal, configurationVersion: Int) -> Self? {
        guard OpenedDropCelebration.event(for: reveal)?.kind == .commonDrop,
              case .opened(let drop) = reveal.state else { return nil }
        if drop.items.count == 1, let stack = drop.items.first, stack.quantity == 1,
           let item = ItemCatalog.item(stack.itemID) {
            return .init(id: "common-drop:\(drop.workoutID)", configurationVersion: configurationVersion,
                         text: "Found: \(item.name)", icon: .asset(item.assetName))
        }
        return .init(id: "common-drop:\(drop.workoutID)", configurationVersion: configurationVersion,
                     text: SealedRewardRevealCopy.commonAdded, icon: .asset("NavLog"))
    }
}

/// Ephemeral per-screen state, never a durable reward or once-only receipt ledger.
public struct SmallCelebrationPresentation: Sendable {
    public private(set) var current: SmallCelebrationNotice?
    private var presented: Set<String> = []
    public init() {}

    @discardableResult
    public mutating func present(_ notice: SmallCelebrationNotice, configurationVersion: Int, isActive: Bool) -> Bool {
        guard isActive, notice.configurationVersion == configurationVersion,
              presented.insert(notice.id).inserted else { return false }
        current = notice
        return true
    }

    public mutating func dismiss(id: String) {
        guard current?.id == id else { return }
        current = nil
    }

    /// Backgrounding closes the view but must not make its consumed receipt new.
    public mutating func suspend() { current = nil }

    @discardableResult
    public mutating func presentLamp(phase: LampRitualPhase, confirmedOutcome: LampRitualOutcome?,
                                     configurationVersion: Int, isActive: Bool) -> Bool {
        guard case .result(let outcome) = phase, outcome == confirmedOutcome,
              let notice = SmallCelebrationNotice.lamp(outcome: outcome, configurationVersion: configurationVersion)
        else { return false }
        return present(notice, configurationVersion: configurationVersion, isActive: isActive)
    }

    public mutating func reset() {
        current = nil
        presented.removeAll()
    }
}
