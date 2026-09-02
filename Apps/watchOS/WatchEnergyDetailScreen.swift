import FitnessXPCore
import SwiftUI

struct WatchEnergyDetailScreen: View {
    @ObservedObject var settings: ConnectionSettings

    private var snapshot: RecoveryEnergyDeviceSnapshot {
        settings.recoveryEnergySnapshot
    }

    var body: some View {
        ZStack {
            FitnessXPStyle.background.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 9) {
                    ZStack {
                        Circle()
                            .stroke(FitnessXPStyle.inset, lineWidth: 7)
                        Circle()
                            .trim(from: 0, to: Double(snapshot.balance) / 100)
                            .stroke(
                                snapshot.band.colour,
                                style: StrokeStyle(
                                    lineWidth: 7,
                                    lineCap: .square
                                )
                            )
                            .rotationEffect(.degrees(-90))
                        RecoveryEnergyBootIcon()
                            .frame(width: 49, height: 49)
                    }
                    .frame(width: 78, height: 78)

                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(snapshot.balance, format: .number.grouping(.never))
                            .font(FitnessXPStyle.gameFont(size: 29))
                            .foregroundStyle(FitnessXPStyle.figure)
                        Text("/100")
                            .font(FitnessXPStyle.gameFont(size: 12))
                            .foregroundStyle(FitnessXPStyle.muted)
                    }
                    Text(snapshot.band.displayName.uppercased())
                        .font(.system(size: 8, weight: .heavy))
                        .tracking(0.8)
                        .foregroundStyle(snapshot.band.colour)
                    Text(xpTier.nextWorkoutHeadline)
                        .font(.system(size: 8, weight: .heavy))
                        .foregroundStyle(xpTier.colour)
                        .multilineTextAlignment(.center)

                    Divider().overlay(FitnessXPStyle.subdued.opacity(0.45))

                    if snapshot.entries.isEmpty {
                        Text("Rest restores Energy. Workouts spend it.")
                            .font(.system(size: 11))
                            .foregroundStyle(FitnessXPStyle.muted)
                            .multilineTextAlignment(.center)
                            .accessibilityLabel(
                                "No recent Energy changes. Rest restores Energy. Workouts spend it."
                            )
                            .accessibilityIdentifier("watch.energy.history.empty")
                    } else {
                        ForEach(snapshot.entries.suffix(6).reversed()) { entry in
                            HStack(spacing: 7) {
                                RecoveryEnergySourceIcon(kind: entry.kind)
                                    .frame(width: 25, height: 25)

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(entry.title.uppercased())
                                        .font(FitnessXPStyle.gameFont(size: 11))
                                        .foregroundStyle(FitnessXPStyle.cream)
                                        .lineLimit(1)
                                    Text("\(entry.balanceBefore) → \(entry.balanceAfter)")
                                        .font(.system(size: 8, weight: .semibold))
                                        .foregroundStyle(FitnessXPStyle.subdued)
                                }

                                Spacer(minLength: 2)
                                Text(entry.signedAppliedChange)
                                    .font(FitnessXPStyle.gameFont(size: 13))
                                    .foregroundStyle(entry.appliedDelta < 0
                                        ? FitnessXPStyle.decayText
                                        : FitnessXPStyle.progress)
                            }
                            .padding(.vertical, 5)
                            .padding(.horizontal, 7)
                            .stoneSurface(
                                FitnessXPStyle.well,
                                border: FitnessXPStyle.skillEdge,
                                cornerRadius: 4,
                                seed: 5_400 &+ UInt64(entry.balanceAfter)
                            )
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(
                                "\(entry.sourceDescription), \(entry.title), change \(entry.signedAppliedChange), Energy \(entry.balanceBefore) to \(entry.balanceAfter)"
                            )
                            .accessibilityIdentifier(
                                "watch.energy.history.\(entry.id)"
                            )
                        }
                    }

                    HStack(spacing: 6) {
                        RecoverySleepMoonIcon()
                            .frame(width: 21, height: 21)
                        Text(snapshot.sleepState.title)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(FitnessXPStyle.muted)
                        Spacer(minLength: 0)
                    }
                    .padding(7)
                    .stoneSurface(
                        FitnessXPStyle.phoneRail,
                        border: FitnessXPStyle.skillEdge,
                        cornerRadius: 4,
                        seed: 5_490
                    )
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(
                        "Sleep recovery. \(snapshot.sleepState.title)"
                    )
                    .accessibilityIdentifier("watch.energy.sleep")
                }
                .padding(.horizontal, 7)
                .padding(.bottom, 10)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle("Energy")
        .containerBackground(FitnessXPStyle.background.gradient, for: .navigation)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(
            "Energy \(snapshot.balance), \(snapshot.band.displayName), \(xpTier.nextWorkoutHeadline)"
        )
        .accessibilityIdentifier("watch.energy.detail")
    }

    private var xpTier: RecoveryEnergyXPTier {
        RecoveryEnergyXPCalculator.tier(for: snapshot.balance)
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
        .environment(\.accessibilityReduceMotion, true)
        .previewDevice(PreviewDevice(rawValue: "Apple Watch Series 11 (46mm)"))
    }
#endif
