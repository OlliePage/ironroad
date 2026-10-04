import IronroadCore
import SwiftUI

struct PhoneEnergyCard: View {
    @ObservedObject var store: RecoveryEnergyStore
    let latestPolicy: WorkoutXPFinalizationPolicy?

    var body: some View {
        NavigationLink {
            PhoneEnergyDetailScreen(store: store, latestPolicy: latestPolicy)
                .phoneShellNavigationDepth(
                    PhoneShellNavigationDepth.firstPush
                )
        } label: {
            HStack(spacing: 13) {
                ZStack {
                    Circle()
                        .stroke(IronroadStyle.inset, lineWidth: 6)
                    Circle()
                        .trim(from: 0, to: Double(store.balance) / 100)
                        .stroke(
                            store.band.colour,
                            style: StrokeStyle(lineWidth: 6, lineCap: .square)
                        )
                        .rotationEffect(.degrees(-90))
                    RecoveryEnergyBootIcon()
                        .frame(width: 43, height: 43)
                }
                .frame(width: 62, height: 62)

                VStack(alignment: .leading, spacing: 3) {
                    Text("ENERGY")
                        .font(.system(size: 9, weight: .bold))
                        .tracking(1.2)
                        .foregroundStyle(IronroadStyle.header)

                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(store.balance, format: .number.grouping(.never))
                            .font(IronroadStyle.gameFont(size: 31))
                            .foregroundStyle(store.band.colour)
                            .contentTransition(.numericText())
                        Text("/100")
                            .font(IronroadStyle.gameFont(size: 14))
                            .foregroundStyle(IronroadStyle.muted)
                    }

                    Text(store.band.displayName.uppercased())
                        .font(.system(size: 9, weight: .heavy))
                        .tracking(0.8)
                        .foregroundStyle(store.band.colour)

                    if let headline = xpTier.nextWorkoutHeadline(policy: latestPolicy) {
                        Text(headline)
                            .font(.system(size: 8, weight: .heavy))
                            .tracking(0.35)
                            .foregroundStyle(xpTier.colour)
                    }
                }

                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 5) {
                    if let latest = latestMaterialEntry {
                        RecoveryEnergySourceIcon(kind: latest.kind)
                            .frame(width: 25, height: 25)
                        Text(changeText(latest))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(IronroadStyle.cream)
                            .multilineTextAlignment(.trailing)
                            .lineLimit(2)
                    } else {
                        Text("REST RESTORES\nWORKOUTS SPEND")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(IronroadStyle.muted)
                            .multilineTextAlignment(.trailing)
                    }

                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(IronroadStyle.subdued)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 92)
            .stoneSurface(
                IronroadStyle.phoneRail,
                border: store.band.colour.opacity(0.45),
                cornerRadius: 4,
                seed: 4_160,
                shadow: true
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityHint("Opens Energy history and explanation")
        .accessibilityIdentifier("phone.energy.card")
    }

    private var latestMaterialEntry: RecoveryEnergyLedgerEntry? {
        store.recentEntries.first(where: { $0.kind != .passiveRest })
            ?? store.recentEntries.first
    }

    private func changeText(_ entry: RecoveryEnergyLedgerEntry) -> String {
        switch entry.kind {
        case .sleep:
            entry.isDeepSleepBonus
                ? "\(entry.signedAppliedChange) Deep sleep bonus"
                : "\(entry.signedAppliedChange) from sleep"
        case .workout:
            "\(entry.signedAppliedChange) after \(entry.title)"
        case .passiveRest:
            "\(entry.signedAppliedChange) from rest"
        }
    }

    private var accessibilityText: String {
        var value = "Energy, \(store.balance) of 100, \(store.band.displayName)."
        if let headline = xpTier.nextWorkoutHeadline(policy: latestPolicy) {
            value += " \(headline)."
        }
        if let latest = latestMaterialEntry {
            let amount = abs(latest.appliedDelta)
            switch latest.kind {
            case .sleep:
                if latest.isDeepSleepBonus {
                    value += " \(amount) bonus Energy restored for Deep sleep."
                } else {
                    value += " \(amount) Energy restored from sleep."
                }
            case .workout:
                value += " \(amount) Energy spent by \(latest.title)."
            case .passiveRest:
                value += " \(amount) Energy restored by rest."
            }
        }
        return value
    }

    private var xpTier: RecoveryEnergyXPTier {
        RecoveryEnergyXPCalculator.tier(for: store.balance)
    }
}

#if DEBUG && canImport(PreviewsMacros)
    private struct PhoneEnergyBoundaryPreviewMatrix: View {
        var body: some View {
            NavigationStack {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(
                            RecoveryEnergyPreviewFixtures.boundaryBalances,
                            id: \.self
                        ) { balance in
                            PhoneEnergyCard(
                                store: .preview(
                                    snapshot: RecoveryEnergyPreviewFixtures
                                        .boundary(balance)
                                ),
                                latestPolicy: .energyEvidence
                            )
                        }
                    }
                    .padding(14)
                }
                .background(IronroadStyle.background)
                .navigationTitle("Energy boundaries")
            }
            .preferredColorScheme(.dark)
        }
    }

    #Preview("Energy cards · 0/29/30/59/60/79/80/100") {
        PhoneEnergyBoundaryPreviewMatrix()
            .previewDevice(PreviewDevice(rawValue: "iPhone 17 Pro"))
    }

    #Preview("Energy card · long workout title") {
        NavigationStack {
            PhoneEnergyCard(
                store: .preview(
                    snapshot: RecoveryEnergyPreviewFixtures.longWorkoutTitle
                ),
                latestPolicy: .energyEvidence
            )
            .padding(14)
            .background(IronroadStyle.background)
        }
        .preferredColorScheme(.dark)
        .previewDevice(PreviewDevice(rawValue: "iPhone 17 Pro"))
    }
#endif
