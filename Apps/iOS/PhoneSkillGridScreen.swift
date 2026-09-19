import IronroadCore
import SwiftUI

struct PhoneSkillGridScreen: View {
    @ObservedObject var viewModel: SkillGridViewModel
    @ObservedObject var settings: ConnectionSettings
    var xpFinalizationRevision = 0
    var showFitnessGuide: () -> Void = {}
    var refreshAction: (@MainActor () async -> Void)? = nil
    @Environment(\.dynamicTypeSize) private var dynamicType

    var body: some View {
        GeometryReader { proxy in
            let columnCount = dynamicType.isAccessibilitySize ? 2 : 3
            let rowCount = Skill.PowerGroup.allCases.reduce(0) {
                $0 + ($1.skills.count + columnCount - 1) / columnCount
            }
            let rowHeight = max(dynamicType.isAccessibilitySize ? 116 : 88,
                (proxy.size.height - 134 - CGFloat(rowCount - 1) * 6) / CGFloat(rowCount))
            ScrollView {
                VStack(spacing: 8) {
                    Button(action: showFitnessGuide) {
                        Text("Power level \(viewModel.fitnessLevel)")
                            .font(IronroadStyle.gameFont(size: 22)).foregroundStyle(IronroadStyle.figure)
                            .frame(maxWidth: .infinity, minHeight: 32)
                    }.buttonStyle(.plain).fitnessAnchor("skills")
                        .accessibilityHint("Shows the levels needed for your next Power level")
                        .accessibilityIdentifier("phone.skills.fitness")
                    VStack(spacing: 14) {
                        ForEach(Skill.PowerGroup.allCases, id: \.self) { group in
                            VStack(spacing: 6) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(group.displayName.uppercased())
                                        .font(IronroadStyle.gameFont(size: 16))
                                    Spacer(minLength: 8)
                                    Text("\(group.sharePercent)% OF POWER")
                                        .font(IronroadStyle.gameFont(size: 12))
                                }
                                .foregroundStyle(IronroadStyle.header)
                                .accessibilityElement(children: .combine)
                                .accessibilityAddTraits(.isHeader)
                                .accessibilityIdentifier("phone.skills.group.\(group.rawValue)")
                                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columnCount), spacing: 6) {
                                    ForEach(viewModel.snapshots.filter { $0.skill.powerGroup == group }) { snapshot in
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
                                        .accessibilityHint("Opens \(snapshot.skill.displayName) training history")
                                        .accessibilityIdentifier("phone.skills.\(snapshot.skill.rawValue)")
                                    }
                                }
                            }
                        }
                    }
                    .accessibilityIdentifier("phone.skills.grid")

                    Text("Total level: \(viewModel.totalLevel)")
                        .font(IronroadStyle.gameFont(size: 16))
                        .foregroundStyle(IronroadStyle.figure)
                        .frame(maxWidth: .infinity, minHeight: 24)
                        .background(Color.black.opacity(0.24))
                        .overlay(alignment: .top) { Rectangle().fill(IronroadStyle.muted.opacity(0.45)).frame(height: 1) }
                        .accessibilityIdentifier("phone.skills.total-level")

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
