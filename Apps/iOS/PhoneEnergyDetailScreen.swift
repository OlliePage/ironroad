import IronroadCore
import SwiftUI

struct PhoneEnergyDetailScreen: View {
    @ObservedObject var store: RecoveryEnergyStore
    let latestPolicy: WorkoutXPFinalizationPolicy?
    var canWrite: Bool = true
    var publishedPolicy: WorkoutXPPolicyPayload? = nil

    var body: some View {
        ZStack {
            IronroadStyle.background.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    balancePanel
                    historyPanel
                    howItWorksPanel
                    sleepPanel

                    if let error = store.errorMessage {
                        Text(error)
                            .font(.system(size: 11))
                            .foregroundStyle(IronroadStyle.lagging)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .stoneSurface(
                                IronroadStyle.phoneRail,
                                border: IronroadStyle.lagging.opacity(0.45),
                                cornerRadius: 4,
                                seed: 4_590
                            )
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
        .toolbarBackground(IronroadStyle.phoneRail, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("phone.energy.detail")
    }

    private var balancePanel: some View {
        VStack(spacing: 9) {
            ZStack {
                Circle()
                    .stroke(IronroadStyle.inset, lineWidth: 9)
                Circle()
                    .trim(from: 0, to: store.isKnown ? RecoveryEnergyBalanceDisplay.ringFraction(store.balance) : 0)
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
                Text(verbatim: store.isKnown ? RecoveryEnergyBalanceDisplay.text(store.balance) : "—")
                    .font(IronroadStyle.gameFont(size: 42))
                    .foregroundStyle(RecoveryEnergyBalanceDisplay.colour(store.balance, otherwise: IronroadStyle.figure))
                Text("/100")
                    .font(IronroadStyle.gameFont(size: 17))
                    .foregroundStyle(IronroadStyle.muted)
            }
            if store.isKnown {
                Text(store.band.displayName.uppercased())
                    .font(.system(size: 10, weight: .heavy))
                    .tracking(1.1)
                    .foregroundStyle(store.band.colour)
            }
            if store.followedNightIsMissing, let asOf = store.followedAsOf {
                Text(EnergyFollowingCopy.nightMissing(asOf: asOf))
                    .ironroadText(.label, size: 11)
                    .foregroundStyle(IronroadStyle.muted)
                    .accessibilityIdentifier("phone.energy.following")
            }
            if store.isKnown, let headline = EnergyExplainer.forecastHeadline(balance: store.balance, published: publishedPolicy,
                fallback: latestPolicy, canWrite: canWrite) {
                Text(headline)
                    .font(.system(size: 10, weight: .heavy))
                    .tracking(0.65)
                    .foregroundStyle(latestPolicy == .immediateNeutral || !canWrite ? IronroadStyle.cream : xpTier.colour)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .stoneSurface(
            IronroadStyle.phoneRail,
            border: store.band.colour.opacity(0.48),
            cornerRadius: 5,
            seed: 4_500,
            shadow: true
        )
        .accessibilityIdentifier("phone.energy.balance")
    }

    @ViewBuilder
    private var historyPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("RECENT CHANGES")

            if store.recentRows.isEmpty {
                Text("Workouts, elapsed rest and connected sleep will appear here.")
                    .font(.system(size: 12))
                    .foregroundStyle(IronroadStyle.muted)
                    .padding(13)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .stoneSurface(
                        IronroadStyle.well,
                        border: IronroadStyle.phoneBevelDark,
                        cornerRadius: 4,
                        seed: 4_510
                    )
                    .accessibilityIdentifier("phone.energy.history.empty")
            } else {
                VStack(spacing: 1) {
                    ForEach(store.recentRows) { row in
                        if let entry = row.entry { energyRow(entry) } else { PhoneEnergyCarriedRow(row: row) }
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
                Text(entry.kind == .workout ? WorkoutDisplayTitle.make(entry.title) : entry.title)
                    .font(IronroadStyle.gameFont(size: 13))
                    .foregroundStyle(IronroadStyle.cream)
                    .lineLimit(1)
                Text(entry.detail ?? entry.effectiveAt.formatted(
                    .dateTime.weekday(.abbreviated).hour().minute()
                ))
                    .font(.system(size: 10))
                    .foregroundStyle(IronroadStyle.muted)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            VStack(alignment: .trailing, spacing: 2) {
                IronroadStyle.numberText(entry.signedAppliedChange, size: 17)
                    .foregroundStyle(entry.appliedDelta < 0
                        ? IronroadStyle.decayText
                        : IronroadStyle.progress)
                Text("\(entry.balanceBefore) → \(entry.balanceAfter)")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(IronroadStyle.subdued)
            }
        }
        .padding(11)
        .background(IronroadStyle.well)
        .accessibilityIdentifier("phone.energy.history.\(entry.id)")
    }

    private var howItWorksPanel: some View {
        VStack(alignment: .leading, spacing: 7) {
            heading("HOW ENERGY WORKS")
            Text(EnergyExplainer.howItWorks(policy: latestPolicy, canWrite: canWrite, publishedPolicy: publishedPolicy))
                .font(.system(size: 12))
                .foregroundStyle(IronroadStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(13)
        .stoneSurface(
            IronroadStyle.phoneRail,
            border: IronroadStyle.phoneBevelDark,
            cornerRadius: 4,
            seed: 4_550
        )
        .accessibilityIdentifier("phone.energy.explanation")
    }

    private var sleepPanel: some View {
        HStack(spacing: 11) {
            RecoverySleepMoonIcon()
                .frame(width: 38, height: 38)
            VStack(alignment: .leading, spacing: 3) {
                Text("SLEEP RECOVERY")
                    .font(IronroadStyle.gameFont(size: 14))
                    .foregroundStyle(IronroadStyle.cream)
                Text(store.sleepState.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(IronroadStyle.muted)
                Text("Manage this optional connection in Settings.")
                    .font(.system(size: 10))
                    .foregroundStyle(IronroadStyle.subdued)
            }
            Spacer(minLength: 0)
        }
        .padding(13)
        .stoneSurface(
            IronroadStyle.well,
            border: IronroadStyle.phoneBevelDark,
            cornerRadius: 4,
            seed: 4_570
        )
        .accessibilityIdentifier("phone.energy.sleep")
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .bold))
            .tracking(1.1)
            .foregroundStyle(IronroadStyle.header)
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
                PhoneEnergyDetailScreen(store: store, latestPolicy: .energyEvidence)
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
