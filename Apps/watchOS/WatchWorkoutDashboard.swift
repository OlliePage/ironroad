import SwiftUI

enum WatchWorkoutDashboardDestination: String, CaseIterable, Identifiable {
    case results, workouts, stats, journey, settings

    var id: Self { self }
    var title: String { rawValue.capitalized }
    var assetName: String {
        switch self {
        case .stats: "NavSkills"
        case .results: "NavQuests"
        case .workouts: "NavLog"
        case .journey: "NavHome"
        case .settings: "NavSettings"
        }
    }
    var route: WatchOutcomeDestination {
        switch self {
        case .stats: .skills
        case .results: .results
        case .workouts: .workouts
        case .journey: .journey
        case .settings: .settings
        }
    }
    var position: WatchLauncherGeometry.Position {
        switch self {
        case .results: .topLeading
        case .workouts: .topTrailing
        case .stats: .middleLeading
        case .journey: .middleTrailing
        case .settings: .bottomTrailing
        }
    }
}

/// Live workout state in the established seven-cell Watch launcher. Geometry,
/// shared seams, hit regions, panning and centring are shared with Journey.
/// Navigation leaves all reads and receipt ownership with the existing hub.
struct WatchWorkoutDashboard: View {
    let size: CGSize
    let totalLevel: Int?
    let unseenCount: Int?
    var isRefreshing = false
    var onRefresh: () -> Void = {}
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let geometry = WatchLauncherGeometry(size: size)
        if dynamicTypeSize > .large {
            VStack(spacing: 9) {
                home(geometry: geometry, compact: false)
                ForEach(WatchWorkoutDashboardDestination.allCases) { item in
                    link(item, geometry: geometry, compact: false)
                }
                refresh(geometry: geometry, compact: false)
            }
        } else {
            WatchHoneycombCanvas(geometry: geometry) {
                home(geometry: geometry, compact: true)
                    .position(geometry.point(for: .centre))
                ForEach(WatchWorkoutDashboardDestination.allCases) { item in
                    link(item, geometry: geometry, compact: true)
                        .position(geometry.point(for: item.position))
                }
                refresh(geometry: geometry, compact: true)
                    .position(geometry.point(for: .bottomLeading))
            }
            .frame(width: size.width, height: size.height)
        }
    }

    private func home(geometry: WatchLauncherGeometry, compact: Bool) -> some View {
        NavigationLink(value: WatchOutcomeDestination.home) {
            VStack(spacing: compact ? -1 : 4) {
                PixelIcon(rows: InterfacePixelArt.adventurer)
                    .frame(width: geometry.avatarWidth, height: geometry.avatarHeight)
                    .accessibilityHidden(true)
                Text(compact ? "TOTAL LEVEL" : "Total level")
                    .font(compact ? IronroadStyle.gameFont(size: geometry.destinationLabelSize) : .headline)
                    .foregroundStyle(WatchWorkoutStyle.cream)
                Text(totalLevel.map(String.init) ?? "—")
                    .font(IronroadStyle.gameFont(size: compact ? geometry.levelSize : 30))
                    .foregroundStyle(WatchWorkoutStyle.gold)
                    .lineLimit(1).minimumScaleFactor(0.65)
            }
            .modifier(WatchWorkoutLauncherCell(geometry: geometry, compact: compact, emphasized: true))
        }
        .buttonStyle(WatchLauncherButtonStyle(pressedScale: 0.95))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Home")
        .accessibilityValue(totalLevel.map { "Total level \($0)" } ?? "Levels not loaded")
        .accessibilityHint("Opens your progress and latest workout")
        .accessibilityIdentifier("watch.workouts.home")
    }

    private func refresh(geometry: WatchLauncherGeometry, compact: Bool) -> some View {
        Button(action: onRefresh) {
            VStack(spacing: compact ? 2 : 7) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: geometry.destinationIconSide * 0.7, weight: .medium))
                    .frame(width: geometry.destinationIconSide, height: geometry.destinationIconSide)
                    .accessibilityHidden(true)
                Text(isRefreshing ? "Updating…" : "Refresh")
                    .textCase(compact ? .uppercase : nil)
                    .font(compact ? IronroadStyle.gameFont(size: geometry.destinationLabelSize) : .headline)
            }
            .foregroundStyle(WatchWorkoutStyle.gold)
            .modifier(WatchWorkoutLauncherCell(geometry: geometry, compact: compact))
        }
        .buttonStyle(WatchLauncherButtonStyle())
        .disabled(isRefreshing)
        .accessibilityLabel(isRefreshing ? "Refreshing levels" : "Refresh levels")
        .accessibilityIdentifier("watch.workouts.refresh")
    }

    private func link(_ item: WatchWorkoutDashboardDestination,
                      geometry: WatchLauncherGeometry, compact: Bool) -> some View {
        NavigationLink(value: item.route) {
            VStack(alignment: compact ? .center : .leading, spacing: compact ? -1 : 7) {
                Image(item.assetName)
                    .resizable().renderingMode(.original)
                    .interpolation(.none).antialiased(false).scaledToFit()
                    .frame(width: compact ? geometry.destinationIconSide : 38,
                           height: compact ? geometry.destinationIconSide : 38)
                    .accessibilityHidden(true)
                Text(compact ? item.title.uppercased() : item.title)
                    .font(compact ? IronroadStyle.gameFont(size: geometry.destinationLabelSize) : .headline)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: compact ? nil : .infinity,
                           alignment: compact ? .center : .leading)
            }
            .foregroundStyle(WatchWorkoutStyle.gold)
            .modifier(WatchWorkoutLauncherCell(geometry: geometry, compact: compact))
            .overlay(alignment: .topTrailing) {
                if item == .results, let unseenCount, unseenCount > 0 {
                    Text(unseenCount > 99 ? "99+" : String(unseenCount))
                        .font(.system(size: compact ? 8 : 12, weight: .semibold))
                        .foregroundStyle(WatchWorkoutStyle.gold)
                        .padding(2)
                        .background(Capsule().fill(WatchWorkoutStyle.inset))
                        .overlay(Capsule().stroke(WatchWorkoutStyle.bronze, lineWidth: 0.6))
                        .padding(.top, compact ? geometry.destinationHeight * 0.22 : 4)
                        .padding(.trailing, compact ? geometry.destinationWidth * 0.17 : 4)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(WatchLauncherButtonStyle())
        .accessibilityLabel(item.title)
        .accessibilityValue(item == .results
            ? unseenCount.map { "\($0) unread at last check" } ?? "Unread count not loaded"
            : "")
        .accessibilityHint("Opens \(item.title)")
        .accessibilityIdentifier("watch.workouts.\(item.rawValue)")
    }
}

private struct WatchWorkoutLauncherCell: ViewModifier {
    let geometry: WatchLauncherGeometry
    let compact: Bool
    var emphasized = false

    func body(content: Content) -> some View {
        if compact {
            content
                .frame(width: geometry.destinationWidth, height: geometry.destinationHeight)
                .background(WatchLauncherHexagon().fill(LinearGradient(
                    colors: [emphasized ? WatchOSRSStyle.medallionHighlight : WatchWorkoutStyle.raised,
                             WatchWorkoutStyle.panel], startPoint: .topLeading, endPoint: .bottomTrailing)))
                .overlay {
                    WatchLauncherHexagon().strokeBorder(WatchWorkoutStyle.bronze, lineWidth: 1)
                    WatchLauncherHexagon(insetAmount: 2.5)
                        .strokeBorder(WatchWorkoutStyle.bronze.opacity(0.35), lineWidth: 0.5)
                }
                .contentShape(WatchLauncherHexagon())
        } else {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(9).frame(minHeight: 44)
                .background(RoundedRectangle(cornerRadius: 8).fill(WatchWorkoutStyle.panel))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(WatchWorkoutStyle.bronze, lineWidth: 0.8))
                .contentShape(RoundedRectangle(cornerRadius: 8))
        }
    }
}
