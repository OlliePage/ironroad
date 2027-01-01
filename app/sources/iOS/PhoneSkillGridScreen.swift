import IronroadCore
import SwiftUI

struct PhoneSkillGridScreen: View {
    @ObservedObject var viewModel: SkillGridViewModel
    @ObservedObject var settings: ConnectionSettings
    @Environment(\.shellLayout) private var shell
    var xpFinalizationRevision = 0
    var showFitnessGuide: () -> Void = {}
    var refreshAction: (@MainActor () async -> Void)? = nil

    var body: some View {
        GeometryReader { proxy in
            let columnCount = 3
            let rowCount = max(1, (viewModel.snapshots.count + columnCount - 1) / columnCount)
            // The headline, the two gaps and the total take 44 + 16 + 24 points.
            let overhang = max(0, (shell.liveBar?.height ?? 0) - ShellLayout.phoneLiveBarHeight)
            let clear = PhoneShellOverlayLayout.resourceOverlap + 22 + overhang
            let rowHeight = max(64,
                ((proxy.size.height - 84 - clear - CGFloat(rowCount - 1) * 6) / CGFloat(rowCount)).rounded(.down))
            ScrollView {
                VStack(spacing: 8) {
                    if SkillsAPIError.isNotConfiguredMessage(viewModel.errorMessage) {
                        PhoneConnectPrompt()
                    }
                    ZStack {
                        HStack {
                            Text("SKILLS").font(IronroadStyle.gameFont(size: 24))
                                .foregroundStyle(IronroadStyle.header)
                                .lineLimit(1).minimumScaleFactor(0.68).frame(maxWidth: 66, alignment: .leading)
                            Spacer()
                            if let pet = viewModel.activePet { PhoneActivePetBadge(skill: pet) }
                        }
                        Button(action: showFitnessGuide) {
                            CombatHeadline(level: viewModel.fitnessLevel)
                        }
                        .buttonStyle(.plain).fitnessAnchor("skills")
                        .accessibilityIdentifier("phone.skills.fitness")
                        .padding(.horizontal, 70)
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columnCount), spacing: 6) {
                        ForEach(viewModel.gridSnapshots()) { snapshot in
                            SkillsLink(route: .skill(snapshot.skill)) {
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
                            .accessibilityIdentifier("phone.skills.\(snapshot.skill.rawValue)")
                            .overlay(alignment: .topLeading) {
                                // Outside the link so it stays its own element for UI tests.
                                if snapshot.dropDay(at: Date()) != nil {
                                    Color.clear.frame(width: 1, height: 1).allowsHitTesting(false)
                                        .accessibilityIdentifier("phone.skills.\(snapshot.skill.rawValue).decay-marker")
                                }
                            }
                        }
                    }
                    .accessibilityIdentifier("phone.skills.grid")

                    TotalLevelLine(grid: viewModel, size: 19, height: 24)
                        .accessibilityIdentifier("phone.skills.total-level")
                }
                .padding(.bottom, clear)
            }
            .contentMargins(.bottom, 0, for: .scrollContent)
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

struct PhoneSkillTile: View {
    let snapshot: SkillSnapshot
    let height: CGFloat
    private let labelSize = 16.0

    /// The icon box was sized before the equal-area scales shrank most icons,
    /// which left them small in their tiles. Ollie chose 16% larger from
    /// renders (10 Oct 2026). The extra height comes out of the name spacing
    /// and the bottom padding, so the name and the tile do not move. Ollie
    /// then asked for every icon to sit clear of its progress bar, so the
    /// icon is drawn raised above the bar into the empty corner beside the
    /// right-aligned name, rather than shrunk. The row keeps an empty slot of
    /// the icon's size so the level numbers stay where they were.
    struct Layout {
        static let growth: CGFloat = 1.16
        static let barBottomInset: CGFloat = 3
        static let barHeight: CGFloat = 2
        static let iconGapAboveBar: CGFloat = 2
        let icon: CGSize
        let spacing: CGFloat
        let bottomPadding: CGFloat

        /// Distance from the tile's bottom edge to the bottom of the icon box.
        var iconBottomInset: CGFloat { Self.barBottomInset + Self.barHeight + Self.iconGapAboveBar }

        init(height: CGFloat) {
            let spacing: CGFloat = 2, bottomPadding: CGFloat = 7
            let base = min(60, max(36, height - 34))
            let extra = min(base * (Self.growth - 1), spacing + bottomPadding)
            icon = CGSize(width: 50 * Self.growth, height: base + extra)
            self.spacing = max(0, spacing - extra)
            self.bottomPadding = bottomPadding - max(0, extra - spacing)
        }
    }

    var body: some View {
        let day = snapshot.dropDay(at: Date())
        // The strip takes its height from the foot of the tile, and the rest is
        // laid out as a shorter tile above it.
        let strip: CGFloat = day == nil ? 0 : 16
        let layout = Layout(height: height - strip)
        VStack(alignment: .trailing, spacing: layout.spacing) {
            Text(snapshot.skill.displayName)
                .font(IronroadStyle.gameFont(size: labelSize))
                .foregroundStyle(IronroadStyle.figure)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .trailing)
            HStack(alignment: .bottom, spacing: 0) {
                Color.clear.frame(width: layout.icon.width, height: layout.icon.height)
                Spacer(minLength: 0)
                StackedLevel(current: snapshot.displayedCurrentLevel, base: snapshot.displayedBaseLevel, size: 20,
                             currentColourOverride: snapshot.fadedLevelColour)
                    .frame(width: 40, height: 38)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 5)
        .padding(.top, 6)
        .padding(.bottom, layout.bottomPadding + strip)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .skillGround(snapshot, resting: PhonePanelCell())
        .overlay(alignment: .bottomLeading) {
            // Measured from the tile's bottom edge, not the row, so the gap
            // above the bar holds whatever the name and row heights are.
            SkillIcon(skill: snapshot.skill)
                .frame(width: layout.icon.width, height: layout.icon.height)
                .padding(.leading, 5)
                .padding(.bottom, layout.iconBottomInset + strip)
        }
        .overlay(alignment: .bottom) {
            if let day {
                FadingDayStrip(day: day, size: 16).padding(1)
            } else {
                SkillProgressBar(progress: snapshot.progress, isDecaying: snapshot.isDecaying,
                                 height: Layout.barHeight + (snapshot.isDecaying ? 1 : 0), track: SkillProgressBar.tileTrack)
                    .padding(.horizontal, 5).padding(.bottom, Layout.barBottomInset)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if snapshot.hasPet {
                PixelIcon(rows: InterfacePixelArt.pet).frame(width: 12, height: 12).padding(5).padding(.bottom, strip)
            }
        }
    }
}

/// The sword and figure are twice the size of the ones in the resources bar.
struct CombatHeadline: View {
    let level: Int

    var body: some View {
        ViewThatFits(in: .horizontal) {
            label(scale: 1)
            label(scale: 0.82)
            label(scale: 0.68)
        }
        .frame(height: 44).contentShape(Rectangle())
        .foregroundStyle(IronroadStyle.figure)
    }

    private func label(scale: CGFloat) -> some View {
        HStack(spacing: 8 * scale) {
            Image("EquipmentWeapon").resizable().interpolation(.none).scaledToFit()
                .frame(width: 42 * scale, height: 42 * scale)
            Text("Combat").font(IronroadStyle.gameFont(size: 30 * scale))
            IronroadStyle.numberText("\(level)", size: 36 * scale)
        }
        .lineLimit(1)
    }
}

struct TotalLevelLine: View {
    @ObservedObject var grid: SkillGridViewModel
    let size: CGFloat
    let height: CGFloat

    var body: some View {
        IronroadStyle.numberText(FriendsCopy.totalLevel(grid.totalLevel), size: size)
            .foregroundStyle(IronroadStyle.figure)
            .frame(maxWidth: .infinity).frame(height: height)
    }
}

#Preview("Skills") {
    PhoneSkillGridScreen(viewModel: .preview(), settings: .preview())
}
