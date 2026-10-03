import IronroadCore
import Foundation
import SwiftUI

extension SleepRecoveryConnectionState {
    var title: String {
        switch self {
        case .notEnabled: "Not enabled"
        case .unavailable: "Unavailable"
        case .enabledNoData: "Enabled — no sleep data yet"
        case .active: "Using Apple Health sleep"
        case .needsAttention: "Needs attention"
        }
    }

    var detail: String {
        switch self {
        case .notEnabled:
            "Passive recovery still works. Apple Health sleep is optional."
        case .unavailable:
            "Apple Health is not available on this device. Passive recovery still works."
        case .enabledNoData:
            "No sleep contribution is available yet. This never reduces Energy or XP."
        case .active:
            "Sleep duration is reconciled on this iPhone and raw samples stay on-device."
        case .needsAttention:
            "Sleep could not be refreshed. Existing Energy and passive recovery are unchanged."
        }
    }
}

/// Shared, art-directed recovery marks extracted from the supplied concept
/// sheets. Keeping them in the asset catalogue makes every surface render the
/// same authored sprites instead of approximating them in code.
struct RecoveryEnergyBootIcon: View {
    var body: some View {
        Image("RecoveryEnergyBoot")
            .resizable()
            .renderingMode(.original)
            .interpolation(.none)
            .antialiased(false)
            .scaledToFit()
            .accessibilityHidden(true)
    }
}

struct RecoverySleepMoonIcon: View {
    var body: some View {
        Image("RecoverySleepMoon")
            .resizable()
            .renderingMode(.original)
            .interpolation(.none)
            .antialiased(false)
            .scaledToFit()
            .accessibilityHidden(true)
    }
}

struct RecoveryEnergySourceIcon: View {
    let kind: RecoveryEnergyEvent.Kind

    @ViewBuilder
    var body: some View {
        if kind == .sleep {
            RecoverySleepMoonIcon()
        } else {
            RecoveryEnergyBootIcon()
        }
    }
}

extension RecoveryEnergyBand {
    var colour: Color {
        switch self {
        case .energized: IronroadStyle.progress
        case .ready: IronroadStyle.levelUp
        case .recovering: IronroadStyle.lagging
        case .low: IronroadStyle.decay
        }
    }
}

extension RecoveryEnergyLedgerEntry {
    var signedAppliedChange: String {
        appliedDelta.formatted(.number.sign(strategy: .always()))
    }

    var sourceDescription: String {
        if isDeepSleepBonus { return "Deep sleep bonus" }
        return switch kind {
        case .workout: "Workout"
        case .sleep: "Sleep"
        case .passiveRest: "Rest"
        }
    }
}

/// Copy comes from `RecoveryEnergyXPOutcomePayload.copy(currentPolicy:)` in
/// IronroadCore, the one outcome-copy function every surface shares (audit
/// PC7); only the colour, which needs SwiftUI, lives here.
extension RecoveryEnergyXPOutcomePayload {
    var colour: Color {
        switch tier {
        case .freshLegs: IronroadStyle.progress
        case .normal: IronroadStyle.cream
        case .lowEnergy: IronroadStyle.lagging
        case .exhausted: IronroadStyle.decay
        case nil: IronroadStyle.muted
        }
    }
}

extension RecoveryEnergyXPTier {
    var colour: Color {
        switch self {
        case .freshLegs: IronroadStyle.progress
        case .normal: IronroadStyle.cream
        case .lowEnergy: IronroadStyle.lagging
        case .exhausted: IronroadStyle.decay
        }
    }
}

extension RecoveryEnergyForecast {
    /// An award at full XP reads as ordinary cream; only a tier that changes
    /// the award takes that tier's colour.
    var colour: Color { effectiveTier?.colour ?? IronroadStyle.cream }
}

#if DEBUG
    /// Deterministic, privacy-bounded snapshots shared by the iPhone and Watch
    /// preview matrices. Every fixture is built through the production ledger
    /// replay so boundary previews cannot silently pair a balance with the
    /// wrong band or an internally inconsistent history.
    enum RecoveryEnergyPreviewFixtures {
        static let now = Date(timeIntervalSince1970: 1_788_274_800)

        static let boundaryBalances = [0, 29, 30, 59, 60, 79, 80, 100]

        static let moonRestoration = snapshot(
            events: [
                event(
                    id: "preview:moon:workout",
                    kind: .workout,
                    offset: -10_800,
                    delta: -39,
                    title: "Upper Body"
                ),
                event(
                    id: "preview:moon:sleep",
                    kind: .sleep,
                    offset: -1_800,
                    delta: 27,
                    title: "Sleep recovery",
                    detail: "8h 04m asleep",
                    sleepDurationSeconds: 29_040
                )
            ],
            sleepState: .active
        )

        static let missingSleep = snapshot(
            balance: 59,
            sleepState: .enabledNoData
        )

        static let noHistory = snapshot(
            balance: 100,
            sleepState: .notEnabled
        )

        static let offlineSaved = snapshot(
            balance: 60,
            sleepState: .needsAttention,
            refreshedAt: now.addingTimeInterval(-21_600)
        )

        static let longWorkoutTitle = snapshot(
            events: [
                event(
                    id: "preview:long-title",
                    kind: .workout,
                    offset: -3_600,
                    delta: -21,
                    title: "Barbell Chest and Triceps Strength Session With Paused Repetitions"
                )
            ],
            sleepState: .active
        )

        static func boundary(_ balance: Int) -> RecoveryEnergyDeviceSnapshot {
            snapshot(balance: balance, sleepState: .active)
        }

        static func snapshot(
            balance: Int,
            sleepState: SleepRecoveryConnectionState,
            refreshedAt: Date = now
        ) -> RecoveryEnergyDeviceSnapshot {
            precondition((0...100).contains(balance))
            let events: [RecoveryEnergyEvent] = balance == 100 ? [] : [
                event(
                    id: "preview:boundary:\(balance)",
                    kind: .workout,
                    offset: -3_600,
                    delta: balance - 100,
                    title: "Boundary workout"
                )
            ]
            return snapshot(
                events: events,
                sleepState: sleepState,
                refreshedAt: refreshedAt
            )
        }

        private static func snapshot(
            events: [RecoveryEnergyEvent],
            sleepState: SleepRecoveryConnectionState,
            refreshedAt: Date = now
        ) -> RecoveryEnergyDeviceSnapshot {
            let projection: RecoveryEnergySnapshot
            do {
                projection = try RecoveryEnergyLedger.replay(events)
            } catch {
                preconditionFailure("Invalid Energy preview fixture: \(error)")
            }
            let replica = RecoveryEnergyDeviceSnapshot(
                storeInstanceID: "preview-energy",
                revision: Int64(1 + projection.entries.count),
                balance: projection.balance,
                band: projection.band,
                entries: projection.entries,
                sleepState: sleepState,
                refreshedAt: refreshedAt
            )
            do {
                return try replica.validated()
            } catch {
                preconditionFailure("Invalid Energy preview replica: \(error)")
            }
        }

        private static func event(
            id: String,
            kind: RecoveryEnergyEvent.Kind,
            offset: TimeInterval,
            delta: Int,
            title: String,
            detail: String? = nil,
            sleepDurationSeconds: Int? = nil
        ) -> RecoveryEnergyEvent {
            RecoveryEnergyEvent(
                id: id,
                kind: kind,
                effectiveAt: now.addingTimeInterval(offset),
                requestedDelta: delta,
                title: title,
                detail: detail,
                sleepDurationSeconds: sleepDurationSeconds
            )
        }
    }
#endif
