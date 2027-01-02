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
    var testID: String {
        switch self {
        case .tab(let tab): "watch.navigation.\(tab.accessibilityIDComponent)"
        case .results: "watch.workouts.results"
        case .energy: "watch.energy.open-detail"
        }
    }
    /// With TRAIN there it has the centre, and HOME and EQUIPMENT each move down one.
    func position(withTrain: Bool) -> WatchLauncherGeometry.Position {
        guard withTrain else { return position }
        return switch self {
        case .tab(.train): .centre
        case .tab(.home): .bottomLeading
        case .tab(.wornEquipment): .secondaryBottomLeading
        default: position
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
        case .tab(.map), .tab(.bag), .tab(.friends), .tab(.train): .centre // excluded by shared Watch destination contract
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
    var showsTrain = false

    var body: some View {
        let geometry = WatchLauncherGeometry(size: size, includesSecondaryCells: true)
        WatchHoneycombCanvas(geometry: geometry, opensAtFoot: Self.opensAtFoot) {
            if showsTrain {
                train(geometry: geometry)
                    .position(geometry.point(for: .centre))
                link(.tab(.home), geometry: geometry)
                    .position(geometry.point(for: WatchWorkoutDashboardDestination.tab(.home).position(withTrain: true)))
            } else {
                home(geometry: geometry)
                    .position(geometry.point(for: .centre))
            }
            ForEach(WatchWorkoutDashboardDestination.allCases.filter { $0 != .tab(.home) }) { item in
                link(item, geometry: geometry)
                    // As the launcher opens only the foot of RESULTS would show, with its word beside the app's name. It comes with the turn.
                    .visualEffect { [isFirst = item == .results] cell, place in
                        cell.opacity(isFirst ? min(1, max(0, (place.frame(in: .scrollView).midY + 5) / 25)) : 1)
                    }
                    .position(geometry.point(for: item.position(withTrain: showsTrain)))
            }
            brand(geometry)
        }
        .frame(width: size.width, height: size.height)
    }

    /// It goes up with the cells, and stays where it is when they go down.
    private func brand(_ geometry: WatchLauncherGeometry) -> some View {
        let top = geometry.titleY
        return Text("IRONROAD").font(IronroadStyle.gameFont(size: geometry.titleSize)).foregroundStyle(WatchTrainColour.heading)
            .shadow(color: .black, radius: 2, y: 1)
            .fixedSize()
            .visualEffect { name, place in name.offset(y: min(0, top - place.frame(in: .scrollView).minY)) }
            .padding(.leading, geometry.titleX)
            .padding(.top, geometry.point(for: .centre).y - geometry.homeY + top)
            .frame(width: geometry.contentWidth, height: geometry.contentHeight, alignment: .topLeading)
            .allowsHitTesting(false)
    }

    private static var opensAtFoot: Bool {
        #if DEBUG
        WatchTrainProof.state == .homeDown
        #else
        false
        #endif
    }

    private func home(geometry: WatchLauncherGeometry) -> some View {
        NavigationLink(value: WatchOutcomeDestination.tab(.home)) {
            VStack(spacing: -1) {
                Image(ironroad: "NavHome").resizable().interpolation(.none).scaledToFit()
                    .frame(width: geometry.avatarWidth, height: geometry.avatarHeight)
                Text(HomeHeadline.primaryTitle.uppercased())
                    .font(IronroadStyle.gameFont(size: geometry.destinationLabelSize))
                    .foregroundStyle(WatchWorkoutStyle.cream)
                    .lineLimit(1)
                Text(headline?.primaryValue.description ?? "—")
                    .font(IronroadStyle.gameFont(size: geometry.levelSize))
                    .foregroundStyle(WatchWorkoutStyle.gold)
                    .lineLimit(1).minimumScaleFactor(0.65)
            }
            .modifier(WatchWorkoutLauncherCell(geometry: geometry, emphasized: true))
        }
        .buttonStyle(WatchLauncherButtonStyle(pressedScale: 0.95))
        .accessibilityIdentifier("watch.navigation.home")
    }

    private func train(geometry: WatchLauncherGeometry) -> some View {
        NavigationLink(value: WatchOutcomeDestination.tab(.train)) {
            VStack(spacing: 3) {
                Image(ironroad: ShellDestination.train.navigationAssetName).resizable().interpolation(.none).scaledToFit()
                    .frame(width: geometry.destinationIconSide * 1.2, height: geometry.destinationIconSide * 1.2)
                Text(ShellDestination.train.compactTitle)
                    .font(IronroadStyle.gameFont(size: geometry.destinationLabelSize * 1.3))
                    .foregroundStyle(WatchWorkoutStyle.gold)
            }
            .modifier(WatchWorkoutLauncherCell(geometry: geometry, emphasized: true, fill: Color(hex: 0x6B4A1C)))
        }
        .buttonStyle(WatchLauncherButtonStyle(pressedScale: 0.95))
        .accessibilityIdentifier("watch.navigation.train")
    }

    private func link(_ item: WatchWorkoutDashboardDestination,
                      geometry: WatchLauncherGeometry) -> some View {
        NavigationLink(value: item.route) {
            VStack(alignment: .center, spacing: 3) {
                Image(ironroad: item.assetName)
                    .resizable().renderingMode(.original)
                    .interpolation(.none).antialiased(false).scaledToFit()
                    .frame(width: geometry.destinationIconSide,
                           height: geometry.destinationIconSide)
                Text(item.compactTitle)
                    .font(IronroadStyle.gameFont(size: geometry.destinationLabelSize))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(alignment: .center)
            }
            .foregroundStyle(WatchWorkoutStyle.gold)
            .modifier(WatchWorkoutLauncherCell(geometry: geometry))
            .overlay(alignment: .topTrailing) {
                if item == .results, let unseenCount, unseenCount > 0 {
                    Text(unseenCount > 99 ? "99+" : String(unseenCount))
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(WatchWorkoutStyle.gold)
                        .padding(2)
                        .background(Capsule().fill(WatchWorkoutStyle.inset))
                        .overlay(Capsule().stroke(WatchWorkoutStyle.bronze, lineWidth: 0.6))
                        .padding(.top, geometry.destinationHeight * 0.22)
                        .padding(.trailing, geometry.destinationWidth * 0.17)
                }
            }
        }
        .buttonStyle(WatchLauncherButtonStyle())
        .accessibilityIdentifier(item.testID)
    }
}

private struct WatchWorkoutLauncherCell: ViewModifier {
    let geometry: WatchLauncherGeometry
    var emphasized = false
    var fill: Color?

    func body(content: Content) -> some View {
        content
            .frame(width: geometry.destinationWidth, height: geometry.destinationHeight)
            .background(WatchLauncherHexagon().fill(LinearGradient(
                colors: [fill ?? (emphasized ? WatchOSRSStyle.medallionHighlight : WatchWorkoutStyle.raised),
                         fill ?? WatchWorkoutStyle.panel], startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay {
                WatchLauncherHexagon().strokeBorder(WatchWorkoutStyle.bronze, lineWidth: 1)
                WatchLauncherHexagon(insetAmount: 2.5)
                    .strokeBorder(WatchWorkoutStyle.bronze.opacity(0.35), lineWidth: 0.5)
            }
            .contentShape(WatchLauncherHexagon())
    }
}
