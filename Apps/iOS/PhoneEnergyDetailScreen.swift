import FitnessXPCore
import SwiftUI

struct PhoneEnergyDetailScreen: View {
    @ObservedObject var store: RecoveryEnergyStore

    var body: some View {
        ZStack {
            FitnessXPStyle.background.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    balancePanel
                    historyPanel
                    howItWorksPanel
                    sleepPanel

                    if let error = store.errorMessage {
                        Text(error)
                            .font(.system(size: 11))
                            .foregroundStyle(FitnessXPStyle.lagging)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .stoneSurface(
                                FitnessXPStyle.phoneRail,
                                border: FitnessXPStyle.lagging.opacity(0.45),
                                cornerRadius: 4,
                                seed: 4_590
                            )
                            .accessibilityLabel("Energy refresh error. \(error)")
                            .accessibilityIdentifier("phone.energy.error")
                    }
                }
                .frame(maxWidth: 520)
                .padding(14)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .refreshable { await store.refresh() }
        }
        .navigationTitle("Energy")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(FitnessXPStyle.phoneRail, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("phone.energy.detail")
    }

    private var balancePanel: some View {
        VStack(spacing: 9) {
            ZStack {
                Circle()
                    .stroke(FitnessXPStyle.inset, lineWidth: 9)
                Circle()
                    .trim(from: 0, to: Double(store.balance) / 100)
                    .stroke(
                        store.band.colour,
                        style: StrokeStyle(lineWidth: 9, lineCap: .square)
                    )
                    .rotationEffect(.degrees(-90))
                RecoveryEnergyBootIcon()
                    .frame(width: 72, height: 72)
            }
            .frame(width: 112, height: 112)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(store.balance, format: .number.grouping(.never))
                    .font(FitnessXPStyle.gameFont(size: 42))
                    .foregroundStyle(FitnessXPStyle.figure)
                Text("/100")
                    .font(FitnessXPStyle.gameFont(size: 17))
                    .foregroundStyle(FitnessXPStyle.muted)
            }
            Text(store.band.displayName.uppercased())
                .font(.system(size: 10, weight: .heavy))
                .tracking(1.1)
                .foregroundStyle(store.band.colour)
            Text(xpTier.nextWorkoutHeadline)
                .font(.system(size: 10, weight: .heavy))
                .tracking(0.65)
                .foregroundStyle(xpTier.colour)
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .stoneSurface(
            FitnessXPStyle.phoneRail,
            border: store.band.colour.opacity(0.48),
            cornerRadius: 5,
            seed: 4_500,
            shadow: true
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "Energy, \(store.balance) of 100, \(store.band.displayName), \(xpTier.nextWorkoutHeadline)"
        )
        .accessibilityIdentifier("phone.energy.balance")
    }

    @ViewBuilder
    private var historyPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("RECENT CHANGES")

            if store.recentEntries.isEmpty {
                Text("Workouts, elapsed rest and connected sleep will appear here.")
                    .font(.system(size: 12))
                    .foregroundStyle(FitnessXPStyle.muted)
                    .padding(13)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .stoneSurface(
                        FitnessXPStyle.well,
                        border: FitnessXPStyle.phoneBevelDark,
                        cornerRadius: 4,
                        seed: 4_510
                    )
                    .accessibilityLabel(
                        "No recent Energy changes. Workouts, elapsed rest and connected sleep will appear here."
                    )
                    .accessibilityIdentifier("phone.energy.history.empty")
            } else {
                VStack(spacing: 1) {
                    ForEach(store.recentEntries) { entry in
                        energyRow(entry)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 4))
            }
        }
    }

    private func energyRow(_ entry: RecoveryEnergyLedgerEntry) -> some View {
        HStack(spacing: 10) {
            RecoveryEnergySourceIcon(kind: entry.kind)
                .frame(width: 31, height: 31)

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title.uppercased())
                    .font(FitnessXPStyle.gameFont(size: 13))
                    .foregroundStyle(FitnessXPStyle.cream)
                    .lineLimit(1)
                Text(entry.detail ?? entry.effectiveAt.formatted(
                    .dateTime.weekday(.abbreviated).hour().minute()
                ))
                    .font(.system(size: 10))
                    .foregroundStyle(FitnessXPStyle.muted)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            VStack(alignment: .trailing, spacing: 2) {
                Text(entry.signedAppliedChange)
                    .font(FitnessXPStyle.gameFont(size: 17))
                    .foregroundStyle(entry.appliedDelta < 0
                        ? FitnessXPStyle.decayText
                        : FitnessXPStyle.progress)
                Text("\(entry.balanceBefore) → \(entry.balanceAfter)")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(FitnessXPStyle.subdued)
            }
        }
        .padding(11)
        .background(FitnessXPStyle.well)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(entry.sourceDescription), \(entry.title), change \(entry.signedAppliedChange), Energy \(entry.balanceBefore) to \(entry.balanceAfter)"
        )
        .accessibilityIdentifier("phone.energy.history.\(entry.id)")
    }

    private var howItWorksPanel: some View {
        VStack(alignment: .leading, spacing: 7) {
            heading("HOW ENERGY WORKS")
            Text(
                "Completed workouts spend Energy. Every three complete hours restores one point, and connected Apple Health sleep can restore more from duration and continuity. A canonical night with at least 1h 30m of automatic Deep sleep earns a separate top-up of about 10% of that night’s recovery (for example, +27 then +3). Start at 100 for 1.10× Fresh legs XP; 30–99 earns full XP; 10–29 earns 0.75×; and below 10 earns 0.25×. Energy never blocks a workout."
            )
            .font(.system(size: 12))
            .foregroundStyle(FitnessXPStyle.muted)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(13)
        .stoneSurface(
            FitnessXPStyle.phoneRail,
            border: FitnessXPStyle.phoneBevelDark,
            cornerRadius: 4,
            seed: 4_550
        )
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("phone.energy.explanation")
    }

    private var sleepPanel: some View {
        HStack(spacing: 11) {
            RecoverySleepMoonIcon()
                .frame(width: 38, height: 38)
            VStack(alignment: .leading, spacing: 3) {
                Text("SLEEP RECOVERY")
                    .font(FitnessXPStyle.gameFont(size: 14))
                    .foregroundStyle(FitnessXPStyle.cream)
                Text(store.sleepState.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(FitnessXPStyle.muted)
                Text("Manage this optional connection in Settings.")
                    .font(.system(size: 10))
                    .foregroundStyle(FitnessXPStyle.subdued)
            }
            Spacer(minLength: 0)
        }
        .padding(13)
        .stoneSurface(
            FitnessXPStyle.well,
            border: FitnessXPStyle.phoneBevelDark,
            cornerRadius: 4,
            seed: 4_570
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "Sleep recovery. \(store.sleepState.title). Manage this optional connection in Settings."
        )
        .accessibilityIdentifier("phone.energy.sleep")
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .bold))
            .tracking(1.1)
            .foregroundStyle(FitnessXPStyle.header)
    }

    private var xpTier: RecoveryEnergyXPTier {
        RecoveryEnergyXPCalculator.tier(for: store.balance)
    }
}

#if DEBUG && canImport(PreviewsMacros)
    private struct PhoneEnergyDetailPreview: View {
        @StateObject private var store: RecoveryEnergyStore

        init(
            snapshot: RecoveryEnergyDeviceSnapshot,
            errorMessage: String? = nil
        ) {
            _store = StateObject(
                wrappedValue: .preview(
                    snapshot: snapshot,
                    errorMessage: errorMessage
                )
            )
        }

        var body: some View {
            NavigationStack {
                PhoneEnergyDetailScreen(store: store)
            }
            .preferredColorScheme(.dark)
        }
    }

    #Preview("Energy detail · boundary 0") {
        PhoneEnergyDetailPreview(
            snapshot: RecoveryEnergyPreviewFixtures.boundary(0)
        )
        .previewDevice(PreviewDevice(rawValue: "iPhone 17 Pro"))
    }

    #Preview("Energy detail · boundary 29") {
        PhoneEnergyDetailPreview(
            snapshot: RecoveryEnergyPreviewFixtures.boundary(29)
        )
        .previewDevice(PreviewDevice(rawValue: "iPhone 17 Pro"))
    }

    #Preview("Energy detail · boundary 30") {
        PhoneEnergyDetailPreview(
            snapshot: RecoveryEnergyPreviewFixtures.boundary(30)
        )
        .previewDevice(PreviewDevice(rawValue: "iPhone 17 Pro"))
    }

    #Preview("Energy detail · boundary 59") {
        PhoneEnergyDetailPreview(
            snapshot: RecoveryEnergyPreviewFixtures.boundary(59)
        )
        .previewDevice(PreviewDevice(rawValue: "iPhone 17 Pro"))
    }

    #Preview("Energy detail · boundary 60") {
        PhoneEnergyDetailPreview(
            snapshot: RecoveryEnergyPreviewFixtures.boundary(60)
        )
        .previewDevice(PreviewDevice(rawValue: "iPhone 17 Pro"))
    }

    #Preview("Energy detail · boundary 79") {
        PhoneEnergyDetailPreview(
            snapshot: RecoveryEnergyPreviewFixtures.boundary(79)
        )
        .previewDevice(PreviewDevice(rawValue: "iPhone 17 Pro"))
    }

    #Preview("Energy detail · boundary 80") {
        PhoneEnergyDetailPreview(
            snapshot: RecoveryEnergyPreviewFixtures.boundary(80)
        )
        .previewDevice(PreviewDevice(rawValue: "iPhone 17 Pro"))
    }

    #Preview("Energy detail · boundary 100") {
        PhoneEnergyDetailPreview(
            snapshot: RecoveryEnergyPreviewFixtures.boundary(100)
        )
        .previewDevice(PreviewDevice(rawValue: "iPhone 17 Pro"))
    }

    #Preview("Energy detail · moon restores 61 to 88") {
        PhoneEnergyDetailPreview(
            snapshot: RecoveryEnergyPreviewFixtures.moonRestoration
        )
        .previewDevice(PreviewDevice(rawValue: "iPhone 17 Pro"))
    }

    #Preview("Energy detail · missing sleep") {
        PhoneEnergyDetailPreview(
            snapshot: RecoveryEnergyPreviewFixtures.missingSleep
        )
        .previewDevice(PreviewDevice(rawValue: "iPhone 17 Pro"))
    }

    #Preview("Energy detail · no history") {
        PhoneEnergyDetailPreview(
            snapshot: RecoveryEnergyPreviewFixtures.noHistory
        )
        .previewDevice(PreviewDevice(rawValue: "iPhone 17 Pro"))
    }

    #Preview("Energy detail · offline saved state") {
        PhoneEnergyDetailPreview(
            snapshot: RecoveryEnergyPreviewFixtures.offlineSaved,
            errorMessage: "Energy couldn't refresh while offline. Your saved balance is unchanged."
        )
        .previewDevice(PreviewDevice(rawValue: "iPhone 17 Pro"))
    }

    #Preview("Energy detail · long workout title") {
        PhoneEnergyDetailPreview(
            snapshot: RecoveryEnergyPreviewFixtures.longWorkoutTitle
        )
        .previewDevice(PreviewDevice(rawValue: "iPhone SE (3rd generation)"))
    }
#endif
