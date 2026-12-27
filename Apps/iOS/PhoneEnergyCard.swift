import IronroadCore
import SwiftUI

struct PhoneEnergyCard: View {
    @ObservedObject var store: RecoveryEnergyStore
    let latestPolicy: WorkoutXPFinalizationPolicy?
    var canWrite: Bool = true
    var publishedPolicy: WorkoutXPPolicyPayload? = nil

    var body: some View {
        HomeLink(.energy) {
            PhoneEnergyDetailScreen(store: store, latestPolicy: latestPolicy, canWrite: canWrite, publishedPolicy: publishedPolicy)
                .phoneShellNavigationDepth(
                    PhoneShellNavigationDepth.firstPush
                )
        } label: {
            // On a 320-point phone the two columns of text need every point.
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .stroke(IronroadStyle.inset, lineWidth: 6)
                    Circle()
                        .trim(from: 0, to: store.isKnown ? RecoveryEnergyBalanceDisplay.ringFraction(store.balance) : 0)
                        .stroke(
                            store.band.colour,
                            style: StrokeStyle(lineWidth: 6, lineCap: .square)
                        )
                        .rotationEffect(.degrees(-90))
                    RecoveryEnergyBootIcon()
                        .frame(width: 43, height: 43)
                }
                .frame(width: 62, height: 62)
                .padding(.trailing, 5)

                VStack(alignment: .leading, spacing: 3) {
                    SectionLabel("Energy")

                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(verbatim: store.isKnown ? RecoveryEnergyBalanceDisplay.text(store.balance) : "—")
                            .font(IronroadStyle.gameFont(size: 31))
                            .foregroundStyle(RecoveryEnergyBalanceDisplay.colour(store.balance, otherwise: store.band.colour))
                            .contentTransition(.numericText())
                        Text("/100")
                            .font(IronroadStyle.gameFont(size: 14))
                            .foregroundStyle(IronroadStyle.muted)
                    }
                    // A zoomed display offers this column less than a full 100 takes.
                    .fixedSize()

                    if store.isKnown { SectionLabel(store.band.displayName, colour: store.band.colour) }

                    if store.followedNightIsMissing, let asOf = store.followedAsOf {
                        Text(EnergyFollowingCopy.asOf(asOf))
                            .ironroadText(.label, size: 11)
                            .foregroundStyle(IronroadStyle.muted)
                    }

                    if store.isKnown, let headline = EnergyExplainer.forecastHeadline(balance: store.balance, published: publishedPolicy,
                        fallback: latestPolicy, canWrite: canWrite) {
                        Text(headline)
                            .ironroadText(.label, size: 12)
                            .foregroundStyle(latestPolicy == .immediateNeutral || !canWrite ? IronroadStyle.cream : xpTier.colour)
                    }
                    if latestPolicy == .energyEvidence && !canWrite {
                        Text(EnergyExplainer.connectionRequired)
                            .ironroadText(.label, size: 11)
                            .foregroundStyle(IronroadStyle.muted)
                    }
                }

                Spacer(minLength: 0)

                VStack(alignment: .trailing, spacing: 5) {
                    if let latest = store.latestMaterialEntry {
                        RecoveryEnergySourceIcon(kind: latest.kind)
                            .frame(width: 25, height: 25)
                        IronroadStyle.numberText(latest.cardLine, size: 14)
                            .foregroundStyle(IronroadStyle.cream)
                            .multilineTextAlignment(.trailing)
                            .lineLimit(2)
                    } else {
                        Text(PhoneEnergyCopy.noChangeYet)
                            .ironroadText(.label, size: 12)
                            .foregroundStyle(IronroadStyle.muted)
                            .multilineTextAlignment(.trailing)
                    }

                    PhoneLinkChevron()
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
        .accessibilityIdentifier("phone.energy.card")
    }

    private var xpTier: RecoveryEnergyXPTier {
        RecoveryEnergyXPCalculator.tier(for: store.balance)
    }
}

/// The words the Energy card and page share between iPhone and iPad.
enum PhoneEnergyCopy {
    static let noChangeYet = "REST RESTORES\nWORKOUTS SPEND"
    static let emptyHistory = "Workouts, elapsed rest and connected sleep will appear here."
    static let recentChanges = "RECENT CHANGES"
    static let howItWorks = "HOW ENERGY WORKS"
    static let sleepRecovery = "SLEEP RECOVERY"
    static let sleepSettings = "Manage this optional connection in Settings."
}

extension RecoveryEnergyStore {
    /// The change the card shows: the last one that was not just time passing.
    var latestMaterialEntry: RecoveryEnergyLedgerEntry? {
        recentEntries.first(where: { $0.kind != .passiveRest }) ?? recentEntries.first
    }
}

extension RecoveryEnergyLedgerEntry {
    /// "+24 from sleep", "−30 after Push A".
    var cardLine: String {
        switch kind {
        case .sleep:
            isDeepSleepBonus
                ? "\(signedAppliedChange) Deep sleep bonus"
                : isAssumedNight
                ? "\(signedAppliedChange) from a standard night"
                : "\(signedAppliedChange) from sleep"
        case .workout:
            "\(signedAppliedChange) after \(WorkoutDisplayTitle.make(title))"
        case .passiveRest:
            "\(signedAppliedChange) from rest"
        }
    }

    /// The change's name in the list of them.
    var rowTitle: String { kind == .workout ? WorkoutDisplayTitle.make(title) : title }
    var rowDetail: String { detail ?? effectiveAt.formatted(.dateTime.weekday(.abbreviated).hour().minute()) }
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
