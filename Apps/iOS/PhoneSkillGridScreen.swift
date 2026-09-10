import IronroadCore
import SwiftUI

struct PhoneSkillGridScreen: View {
    @ObservedObject var viewModel: SkillGridViewModel
    @ObservedObject var settings: ConnectionSettings
    var xpFinalizationRevision = 0
    var openWornEquipment: (() -> Void)? = nil
    var showsReadStatus = false
    var refreshAction: (@MainActor () async -> Void)? = nil
    @Environment(\.dynamicTypeSize) private var dynamicType

    var body: some View {
        GeometryReader { proxy in
            let columnCount = dynamicType.isAccessibilitySize ? 2 : 3
            let rowCount = max(1, (viewModel.snapshots.count + columnCount - 1) / columnCount)
            let rowHeight = max(dynamicType.isAccessibilitySize ? 116 : 84,
                (proxy.size.height - (showsReadStatus ? 132 : 52) - CGFloat(rowCount - 1) * 6) / CGFloat(rowCount))
            ScrollView {
                VStack(spacing: 8) {
                    if let wallet = viewModel.kinetics { KineticsWalletView(wallet: wallet) }
                    if showsReadStatus {
                        Text("TOTAL LEVEL \(viewModel.totalLevel)")
                            .font(IronroadStyle.gameFont(size: 24))
                            .foregroundStyle(IronroadStyle.figure)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        PhoneReadStatusView(lastSuccessfulUpdate: viewModel.lastSuccessfulUpdate,
                            isLoading: viewModel.isLoading, errorMessage: viewModel.errorMessage,
                            cacheErrorMessage: viewModel.cacheErrorMessage)
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columnCount), spacing: 6) {
                        ForEach(viewModel.snapshots) { snapshot in
                            NavigationLink {
                                PhoneSkillDetailScreen(
                                    snapshot: snapshot, skillGridViewModel: viewModel,
                                    settings: settings, xpFinalizationRevision: xpFinalizationRevision,
                                    refreshSkills: refreshAction
                                )
                                .phoneShellNavigationDepth(PhoneShellNavigationDepth.firstPush)
                            } label: {
                                PhoneSkillTile(snapshot: snapshot, height: rowHeight)
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Opens \(snapshot.skill.displayName) progress and XP ledger")
                            .accessibilityIdentifier("phone.skills.\(snapshot.skill.rawValue)")
                        }
                    }
                    .accessibilityIdentifier("phone.skills.grid")
                    if !showsReadStatus {
                      HStack {
                        Text("TOTAL LEVEL \(viewModel.totalLevel)")
                            .font(IronroadStyle.gameFont(size: 18))
                            .foregroundStyle(IronroadStyle.figure)
                        Spacer(minLength: 4)
                        if let openWornEquipment {
                            Button(action: openWornEquipment) {
                                Image("NavEquipment").resizable().scaledToFit().frame(width: 30, height: 30)
                                    .frame(width: 44, height: 44)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Open worn equipment")
                            .accessibilityIdentifier("phone.skills.open-worn-equipment")
                        }
                    }
                    .frame(height: 44)
                    .overlay(alignment: .top) { Rectangle().fill(IronroadStyle.muted.opacity(0.45)).frame(height: 1) }
                    }
                    if showsReadStatus {
                        Text("Hevy workouts update lifting skills. Endurance, Conditioning, Flexibility and Prayer tracking is coming later.")
                            .font(.system(size: 12))
                            .foregroundStyle(IronroadStyle.muted)
                            .accessibilityIdentifier("phone.workout.unconnected-sources")
                    } else if let message = viewModel.errorMessage {
                        Text(message).font(.system(size: 12)).foregroundStyle(IronroadStyle.cream)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .refreshable {
                if let refreshAction { await refreshAction() }
                else { await viewModel.refresh() }
            }
        }
        .background { PhoneDestinationBackground() }
        .containerBackground(.clear, for: .navigation)
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("phone.skills.screen")
    }
}

private struct PhoneSkillTile: View {
    let snapshot: SkillSnapshot
    let height: CGFloat
    @ScaledMetric(relativeTo: .caption) private var labelSize = 16.0

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(snapshot.skill.displayName)
                .font(IronroadStyle.gameFont(size: labelSize))
                .foregroundStyle(IronroadStyle.figure)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .trailing)
            HStack(alignment: .bottom, spacing: 0) {
                SkillIcon(skill: snapshot.skill)
                    .frame(width: 50, height: min(60, max(36, height - 34)))
                Spacer(minLength: 0)
                StackedLevel(current: snapshot.displayedCurrentLevel, base: snapshot.level, size: 20)
                    .frame(width: 40, height: 38)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 5)
        .padding(.top, 6)
        .padding(.bottom, 7)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .modifier(PhonePanelCell())
        .overlay(alignment: .bottom) {
            GeometryReader { proxy in
                Rectangle().fill(snapshot.isDecaying ? IronroadStyle.decay : IronroadStyle.phoneProgress)
                    .frame(width: proxy.size.width * snapshot.progress)
            }
            .frame(height: 2).padding(.horizontal, 5).padding(.bottom, 3)
        }
        .overlay(alignment: .bottomTrailing) {
            if snapshot.hasPet {
                PixelIcon(rows: InterfacePixelArt.pet).frame(width: 12, height: 12).padding(5)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(snapshot.displayedCurrentLevel == snapshot.level
            ? "\(snapshot.skill.displayName), level \(snapshot.level)"
            : "\(snapshot.skill.displayName), level \(snapshot.displayedCurrentLevel) of a base \(snapshot.level)")
        .accessibilityValue(accessibilityValue)
    }

    private var accessibilityValue: String {
        var parts = [snapshot.level >= LevelCurve.maximumLevel
            ? "maximum level" : "\(Int(snapshot.progress * 100)) per cent to next level"]
        if let days = snapshot.decayDaysRemaining { parts.append("decaying in \(days) days") }
        if snapshot.hasPet { parts.append("pet obtained") }
        return parts.joined(separator: ", ")
    }
}

#Preview("Skills") {
    PhoneSkillGridScreen(viewModel: .preview(), settings: .preview())
}
