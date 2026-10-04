import IronroadCore
import SwiftUI

enum WatchWorkoutDashboardDestination: Hashable, CaseIterable, Identifiable {
    case tab(ShellDestination), results, energy

    static var allCases: [Self] {
        ShellDestination.watchDestinations.map(Self.tab) + [.results, .energy]
    }
    var id: String {
        switch self {
        case .tab(let tab): "tab.\(tab.rawValue)"
        case .results: "results"
        case .energy: "energy"
        }
    }
    var title: String {
        switch self {
        case .tab(let tab): tab.title
        case .results: "Results"
        case .energy: "Energy"
        }
    }
    var compactTitle: String {
        switch self {
        case .tab(let tab): tab.compactTitle
        case .results, .energy: title.uppercased()
        }
    }
    var assetName: String {
        switch self {
        case .tab(let tab): tab.navigationAssetName
        case .results: "NavQuests"
        case .energy: "RecoveryEnergyBoot"
        }
    }
    var route: WatchOutcomeDestination {
        switch self {
        case .tab(let tab): .tab(tab)
        case .results: .results
        case .energy: .energy
        }
    }
    var accessibilityID: String {
        switch self {
        case .tab(let tab): "watch.navigation.\(tab.accessibilityIDComponent)"
        case .results: "watch.workouts.results"
        case .energy: "watch.energy.open-detail"
        }
    }
    var position: WatchLauncherGeometry.Position {
        switch self {
        case .tab(.home): .centre
        case .tab(.inventory): .topLeading
        case .tab(.quests): .topTrailing
        case .tab(.skills): .middleLeading
        case .tab(.adventureLog): .middleTrailing
        case .tab(.wornEquipment): .bottomLeading
        case .tab(.settings): .bottomTrailing
        case .results: .secondaryTop
        case .energy: .secondaryBottom
        case .tab(.map), .tab(.bag), .tab(.wiki): .centre // excluded by shared Watch destination contract
        }
    }
}

/// The phone’s non-game tabs in the established slotted Watch launcher.
/// Secondary cells extend the grid without shrinking its shared hexagon mould.
/// Navigation leaves all reads and receipt ownership with the existing hub.
struct WatchWorkoutDashboard: View {
    let size: CGSize
    let headline: HomeHeadline?
    let unseenCount: Int?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let geometry = WatchLauncherGeometry(size: size, includesSecondaryCells: true)
        if dynamicTypeSize > .xLarge {
            VStack(spacing: 9) {
                home(geometry: geometry, compact: false)
                ForEach(WatchWorkoutDashboardDestination.allCases.filter { $0 != .tab(.home) }) { item in
                    link(item, geometry: geometry, compact: false)
                }
            }
        } else {
            WatchHoneycombCanvas(geometry: geometry, showsCentreControl: true) {
                home(geometry: geometry, compact: true)
                    .position(geometry.point(for: .centre))
                ForEach(WatchWorkoutDashboardDestination.allCases.filter { $0 != .tab(.home) }) { item in
                    link(item, geometry: geometry, compact: true)
                        .position(geometry.point(for: item.position))
                }
            }
            .frame(width: size.width, height: size.height)
        }
    }

    private func home(geometry: WatchLauncherGeometry, compact: Bool) -> some View {
        NavigationLink(value: WatchOutcomeDestination.tab(.home)) {
            VStack(spacing: compact ? -1 : 4) {
                Image("NavHome").resizable().interpolation(.none).scaledToFit()
                    .frame(width: geometry.avatarWidth, height: geometry.avatarHeight)
                    .accessibilityHidden(true)
                Text(compact ? HomeHeadline.primaryTitle.uppercased() : HomeHeadline.primaryTitle)
                    .font(compact ? IronroadStyle.gameFont(size: geometry.destinationLabelSize) : .headline)
                    .foregroundStyle(WatchWorkoutStyle.cream)
                    .lineLimit(1)
                Text(headline?.primaryValue.description ?? "—")
                    .font(IronroadStyle.gameFont(size: compact ? geometry.levelSize : 30))
                    .foregroundStyle(WatchWorkoutStyle.gold)
                    .lineLimit(1).minimumScaleFactor(0.65)
            }
            .modifier(WatchWorkoutLauncherCell(geometry: geometry, compact: compact, emphasized: true))
        }
        .buttonStyle(WatchLauncherButtonStyle(pressedScale: 0.95))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Home")
        .accessibilityValue(headline.map { "\(HomeHeadline.primaryTitle) \($0.primaryValue)" } ?? "Levels not loaded")
        .accessibilityHint("Opens your progress and latest workout")
        .accessibilityIdentifier("watch.navigation.home")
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
                Text(compact ? item.compactTitle : item.title)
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
        .accessibilityIdentifier(item.accessibilityID)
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
