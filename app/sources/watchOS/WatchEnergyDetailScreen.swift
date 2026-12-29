import IronroadCore
import SwiftUI

struct WatchEnergyDetailScreen: View {
    @ObservedObject var settings: ConnectionSettings
    private var snapshot: RecoveryEnergyDeviceSnapshot { settings.recoveryEnergySnapshot }
    private var available: Bool { snapshot.storeInstanceID != "uninitialised" }
    var body: some View {
        WatchMasterScreen(title: "Energy") {
            VStack(spacing: 5) {
                ZStack {
                    Circle().stroke(WatchMasterStyle.raised, lineWidth: 5)
                    Circle().trim(from: 0, to: available ? RecoveryEnergyBalanceDisplay.ringFraction(snapshot.balance) : 0)
                        .stroke(WatchMasterStyle.gold, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    WatchMasterIcon(name: "RecoveryEnergyBoot", size: 44)
                }.frame(width: 79, height: 79)
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    Text(available ? RecoveryEnergyBalanceDisplay.text(snapshot.balance) : "—").font(IronroadStyle.gameFont(size: 34))
                    Text("/ 100").foregroundStyle(WatchMasterStyle.muted)
                }.foregroundStyle(RecoveryEnergyBalanceDisplay.colour(available ? snapshot.balance : 0,
                                                                      otherwise: WatchMasterStyle.gold))
                Text(available ? snapshot.band.displayName : "Awaiting iPhone sync")
                    .foregroundStyle(WatchMasterStyle.cream)
            }.frame(maxWidth: .infinity).padding(.bottom, 6)
            NavigationLink(value: WatchOutcomeDestination.recovery) {
                WatchMasterRow(icon: "RecoverySleepMoon", title: "Recovery", value: "")
            }.buttonStyle(.plain)
            if snapshot.entries.isEmpty {
                Text("Rest restores Energy. Workouts spend it.").foregroundStyle(WatchMasterStyle.muted)
                    .accessibilityIdentifier("watch.energy.history.empty")
            }
            ForEach(snapshot.entries.reversed()) { entry in
                WatchEnergyChangePanel(entry: entry).accessibilityIdentifier("watch.energy.history.\(entry.id)")
            }
            if available {
                Text("Latest \(snapshot.entries.count) changes · synced \(snapshot.refreshedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption2).foregroundStyle(WatchMasterStyle.muted)
            }
        }.accessibilityIdentifier("watch.energy.detail")
    }
}

/// One change to the Energy balance, a workout by the short title the iPhone uses.
struct WatchEnergyChangePanel: View {
    let entry: RecoveryEnergyLedgerEntry
    private var title: String { entry.kind == .workout ? WorkoutDisplayTitle.make(entry.title) : entry.title }

    var body: some View {
        WatchMasterPanel {
            HStack(spacing: 6) {
                RecoveryEnergySourceIcon(kind: entry.kind).frame(width: 24, height: 24)
                Text(title).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Text(entry.signedAppliedChange).foregroundStyle(WatchMasterStyle.gold)
            }
            Text("\(entry.balanceBefore) → \(entry.balanceAfter)").foregroundStyle(WatchMasterStyle.muted)
            Text(entry.effectiveAt.formatted(date: .abbreviated, time: .shortened)).font(.caption2)
                .foregroundStyle(WatchMasterStyle.muted)
        }
    }
}

struct WatchRecoveryScreen: View {
    @ObservedObject var settings: ConnectionSettings
    private var snapshot: RecoveryEnergyDeviceSnapshot { settings.recoveryEnergySnapshot }
    private var latest: RecoveryEnergyLedgerEntry? { snapshot.entries.last { $0.kind == .sleep } }
    var body: some View {
        WatchMasterScreen(title: "Recovery") {
            VStack(spacing: 7) {
                WatchMasterIcon(name: "RecoverySleepMoon", size: 40)
                    .background(Circle().fill(WatchMasterStyle.gold.opacity(0.1)).blur(radius: 8))
                Text(latest == nil ? "Rest & recover" : "Rest restored").font(IronroadStyle.gameFont(size: 23))
                    .foregroundStyle(WatchMasterStyle.gold)
                if let entry = latest {
                    IronroadStyle.numberText("\(entry.signedAppliedChange) Energy", size: 27)
                        .foregroundStyle(WatchMasterStyle.cream)
                }
            }.frame(maxWidth: .infinity).padding(.vertical, 5)
            WatchMasterPanel {
                Text(latest?.title ?? "Sleep recovery").foregroundStyle(WatchMasterStyle.gold)
                // A standard night is not Apple Health sleep, so that line would contradict it.
                if snapshot.sleepState != .active || latest?.isAssumedNight != true {
                    Text(snapshot.sleepIsInLatestReading ? "In your latest reading" : snapshot.sleepState.title)
                        .accessibilityIdentifier("watch.energy.sleep")
                }
                if let entry = latest {
                    Text("\(entry.balanceBefore) → \(entry.balanceAfter) Energy")
                    Text(entry.effectiveAt.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(WatchMasterStyle.muted)
                } else if !snapshot.sleepIsInLatestReading {
                    Text("No sleep restoration in the latest synced history.").foregroundStyle(WatchMasterStyle.muted)
                }
                if !snapshot.sleepIsInLatestReading {
                    Text("Manage sleep recovery on iPhone.").foregroundStyle(WatchMasterStyle.muted)
                }
            }
        }.accessibilityIdentifier("watch.recovery")
    }
}

#if DEBUG && canImport(PreviewsMacros)
    private struct WatchEnergyDetailPreview: View {
        @StateObject private var settings: ConnectionSettings

        init(snapshot: RecoveryEnergyDeviceSnapshot) {
            _settings = StateObject(
                wrappedValue: .preview(snapshot: snapshot)
            )
        }

        var body: some View {
            NavigationStack {
                WatchEnergyDetailScreen(settings: settings)
            }
        }
    }

    #Preview("Energy · Watch 40 mm · long title") {
        WatchEnergyDetailPreview(
            snapshot: RecoveryEnergyPreviewFixtures.longWorkoutTitle
        )
        .previewDevice(PreviewDevice(rawValue: "Apple Watch SE 3 (40mm)"))
    }

    #Preview("Energy · Watch 41 mm · moon 61 to 88") {
        WatchEnergyDetailPreview(
            snapshot: RecoveryEnergyPreviewFixtures.moonRestoration
        )
        .previewDevice(PreviewDevice(rawValue: "Apple Watch Series 9 (41mm)"))
    }

    #Preview("Energy · Watch 46 mm · no history") {
        WatchEnergyDetailPreview(
            snapshot: RecoveryEnergyPreviewFixtures.noHistory
        )
        .previewDevice(PreviewDevice(rawValue: "Apple Watch Series 11 (46mm)"))
    }

    #Preview("Energy · Reduce Motion") {
        WatchEnergyDetailPreview(
            snapshot: RecoveryEnergyPreviewFixtures.moonRestoration
        )
        .previewDevice(PreviewDevice(rawValue: "Apple Watch Series 11 (46mm)"))
    }
#endif
