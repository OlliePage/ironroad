import IronroadCore
import SwiftUI

struct PhoneSkillGridScreen: View {
    @Environment(\.ownBody) private var traveller
    @ObservedObject var viewModel: SkillGridViewModel
    @ObservedObject var settings: ConnectionSettings
    var xpFinalizationRevision = 0
    var showFitnessGuide: () -> Void = {}
    /// Opens everybody's total levels, or nil where there are none to open.
    var showFriends: (() -> Void)? = nil
    var refreshAction: (@MainActor () async -> Void)? = nil

    var body: some View {
        GeometryReader { proxy in
            let columnCount = 3
            let rowCount = max(1, (viewModel.snapshots.count + columnCount - 1) / columnCount)
            // The total level is pressed, so it stands clear of the figures' bar.
            let clear = PhoneShellOverlayLayout.resourceOverlap + 6
            let rowHeight = max(64,
                (proxy.size.height - 72 - clear - CGFloat(rowCount - 1) * 6) / CGFloat(rowCount))
            ScrollView {
                VStack(spacing: 8) {
                    if SkillsAPIError.isNotConfiguredMessage(viewModel.errorMessage) {
                        PhoneConnectPrompt()
                    }
                    HStack(spacing: 6) {
                        if let pet = viewModel.activePet { PhoneActivePetBadge(skill: pet) }
                        Button(action: showFitnessGuide) {
                            HStack(spacing: 6) {
                                if let traveller { TravellerPortrait(traveller: traveller).frame(height: 32) }
                                FadingHeadline(now: "Power level \(viewModel.fitnessLevel)",
                                               lost: viewModel.bestFitnessLevel.map { "best \($0)" }, size: 22)
                            }
                            .frame(maxWidth: .infinity, minHeight: 32).contentShape(Rectangle())
                        }.buttonStyle(.plain).fitnessAnchor("skills")
                            .accessibilityIdentifier("phone.skills.fitness")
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

                    TotalLevelLine(grid: viewModel, size: 16, height: 24, open: showFriends)
                        .accessibilityIdentifier("phone.skills.total-level")
                }
                .padding(.bottom, clear)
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

/// The total under the fifteen skills, which opens everybody's.
struct TotalLevelLine: View {
    @ObservedObject var grid: SkillGridViewModel
    let size: CGFloat
    let height: CGFloat
    let open: (() -> Void)?

    var body: some View {
        Button { open?() } label: {
            HStack(spacing: 7) {
                FadingHeadline(now: FriendsCopy.totalLevel(grid.totalLevel),
                               lost: grid.levelsToWinBack > 0 ? "\(grid.levelsToWinBack) to win back" : nil, size: size)
                if open != nil { PhoneLinkChevron().foregroundStyle(IronroadStyle.muted) }
            }
            .frame(maxWidth: .infinity).frame(height: height)
            .background(Color.black.opacity(0.24))
            .overlay(alignment: .top) { Rectangle().fill(IronroadStyle.muted.opacity(0.45)).frame(height: 1) }
            // A finger's height, over the gaps above and below the words.
            .contentShape(Rectangle().inset(by: -10))
        }
        .buttonStyle(.plain)
        .allowsHitTesting(open != nil)
    }
}

/// A headline figure as it stands, with what has been lost from it beside it.
struct FadingHeadline: View {
    let now: String
    let lost: String?
    let size: CGFloat

    var body: some View {
        HStack(spacing: size * 0.5) {
            Text(now).foregroundStyle(IronroadStyle.figure)
            if let lost { Text(lost).foregroundStyle(IronroadStyle.fadedLevel) }
        }
        .font(IronroadStyle.gameFont(size: size))
        .lineLimit(1)
    }
}

#Preview("Skills") {
    PhoneSkillGridScreen(viewModel: .preview(), settings: .preview())
}
