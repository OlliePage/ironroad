import IronroadCore
import SwiftUI

struct PhoneRootScreen: View {
    @ObservedObject var viewModel: SkillGridViewModel
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var energyStore: RecoveryEnergyStore
    @ObservedObject var notifications: PhoneNotificationCoordinator
    @ObservedObject private var outcomeInbox: PhoneOutcomeInbox
    @StateObject private var equipmentModel: PhoneEquipmentViewModel
    private let runsLiveRefreshes: Bool
    @Environment(\.scenePhase) private var scenePhase

    @State private var destination: PhoneDestination
    @State private var isShowingSettings = false
    @State private var hasEvaluatedOutcomeLaunch = false

    init(
        viewModel: SkillGridViewModel,
        settings: ConnectionSettings,
        energyStore: RecoveryEnergyStore,
        notifications: PhoneNotificationCoordinator,
        runsLiveRefreshes: Bool = true
    ) {
        self.viewModel = viewModel
        self.settings = settings
        self.energyStore = energyStore
        self.notifications = notifications
        self.runsLiveRefreshes = runsLiveRefreshes
        _outcomeInbox = ObservedObject(wrappedValue: notifications.inbox)
        _equipmentModel = StateObject(
            wrappedValue: PhoneEquipmentViewModel(settings: settings)
        )

        #if DEBUG
            let initialDestination: PhoneDestination
            if ProcessInfo.processInfo.arguments.contains("--ironroad-demo-equipment") {
                initialDestination = .wornEquipment
            } else if ProcessInfo.processInfo.arguments.contains("--ironroad-demo-skills") {
                initialDestination = .skills
            } else if ProcessInfo.processInfo.arguments.contains("--ironroad-demo-log") {
                initialDestination = .adventureLog
            } else {
                initialDestination = .home
            }
        #else
            let initialDestination: PhoneDestination = .home
        #endif

        _destination = State(initialValue: initialDestination)
    }

    var body: some View {
        ZStack {
            IronroadStyle.background.ignoresSafeArea()

            GeometryReader { proxy in
                VStack(spacing: 0) {
                    PhoneFrameNavigationBar(
                        items: PhoneDestination.topRow,
                        destination: $destination,
                        edge: .top,
                        connectionState: nil,
                        openSettings: nil,
                        unseenOutcomeCount: outcomeInbox.unseenCount
                    )

                    HStack(spacing: 0) {
                        PhoneShellPillar()
                            .frame(width: 14)

                        destinationContent
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .clipped()

                        PhoneShellPillar(isTrailing: true)
                            .frame(width: 14)
                    }
                    .frame(maxHeight: .infinity)

                    PhoneFrameNavigationBar(
                        items: PhoneDestination.bottomRow,
                        destination: $destination,
                        edge: .bottom,
                        connectionState: connectionState,
                        openSettings: { isShowingSettings = true },
                        unseenOutcomeCount: outcomeInbox.unseenCount
                    )
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                .padding(.horizontal, 7)
                .padding(.bottom, 3)
            }
        }
        .overlay(alignment: .top) {
            if let banner = outcomeInbox.banner {
                PhoneOutcomeBanner(
                    content: banner,
                    open: { outcomeInbox.selectBanner() },
                    dismiss: { outcomeInbox.dismissBanner(eventID: banner.id) },
                    didRenderCanonical: { outcome in
                        await outcomeInbox.didRenderCanonical(outcome)
                    }
                )
                .padding(.horizontal, 15)
                .padding(.top, 82)
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(5)
            } else if case .waiting(let count) = outcomeInbox.launchRule {
                PhoneOutcomeWaitingBanner(count: count) {
                    outcomeInbox.openOldest()
                } openInbox: {
                    outcomeInbox.openInbox()
                }
                .padding(.horizontal, 15)
                .padding(.top, 82)
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(5)
            }
        }
        .animation(.snappy(duration: 0.3), value: outcomeInbox.banner?.id)
        .sheet(isPresented: $isShowingSettings, onDismiss: {
            guard runsLiveRefreshes else { return }
            Task { await viewModel.refresh() }
        }) {
            SettingsScreen(
                settings: settings,
                energyStore: energyStore,
                notifications: notifications
            )
        }
        .sheet(isPresented: $outcomeInbox.isShowingInbox) {
            PhoneOutcomeInboxScreen(
                inbox: outcomeInbox,
                openAdventureLog: { destination = .adventureLog }
            )
        }
        .fullScreenCover(item: $outcomeInbox.presentedDetail) { detail in
            PhoneWorkoutOutcomeScreen(
                detail: detail,
                inbox: outcomeInbox,
                performStoredAction: routeStoredAction,
                openAdventureLog: { destination = .adventureLog }
            )
        }
        .task(id: settings.configurationVersion) {
            guard runsLiveRefreshes else { return }
            async let skills: Void = viewModel.refresh()
            async let energy: Void = energyStore.start()
            async let equipment: Void = equipmentModel.refresh()
            async let outcomes: Void = outcomeInbox.refresh(
                evaluateLaunchRule: !hasEvaluatedOutcomeLaunch
            )
            _ = await (skills, energy, equipment, outcomes)
            hasEvaluatedOutcomeLaunch = true
        }
        .onChange(of: scenePhase) { _, phase in
            if runsLiveRefreshes, phase == .active {
                Task {
                    async let skills: Void = viewModel.refresh()
                    async let energy: Void = energyStore.refresh()
                    async let equipment: Void = equipmentModel.refresh()
                    async let outcomes: Void = outcomeInbox.refresh()
                    async let notifications: Void = notifications
                        .refreshAuthorizationAndRegistration()
                    _ = await (
                        skills, energy, equipment, outcomes, notifications
                    )
                }
            }
        }
        .onChange(of: energyStore.xpFinalizationRevision) { _, _ in
            guard runsLiveRefreshes else { return }
            Task { await viewModel.refresh() }
        }
        .preferredColorScheme(.dark)
    }

    private func routeStoredAction(_ outcome: WorkoutOutcomePayload) {
        switch outcome.presentation.actionIdentifier {
        case .viewWorkout:
            destination = .adventureLog
        case .viewLevels, .viewSkill:
            destination = .skills
        case .openLoot:
            destination = .inventory
        }
    }

    @ViewBuilder
    private var destinationContent: some View {
        switch destination {
        case .home:
            NavigationStack {
                PhoneHomeScreen(
                    viewModel: viewModel,
                    settings: settings,
                    energyStore: energyStore,
                    unseenOutcomeCount: outcomeInbox.unseenCount,
                    openOutcomeInbox: { outcomeInbox.openInbox() }
                )
                    .toolbar(.hidden, for: .navigationBar)
            }
        case .skills:
            NavigationStack {
                PhoneSkillGridScreen(
                    viewModel: viewModel,
                    settings: settings,
                    equipmentModel: equipmentModel,
                    xpFinalizationRevision: energyStore.xpFinalizationRevision,
                    openWornEquipment: {
                        destination = .wornEquipment
                    }
                )
                    .toolbar(.hidden, for: .navigationBar)
            }
            // Ledger destinations contain immutable rows from one account.
            // Changing the server or read key must discard that navigation
            // stack rather than resolving an old workout ID in a new account.
            .id(settings.configurationVersion)
        case .adventureLog:
            PhoneAdventureLogScreen(
                settings: settings,
                xpFinalizationRevision: energyStore.xpFinalizationRevision,
                unseenOutcomeCount: outcomeInbox.unseenCount,
                openOutcomeInbox: { outcomeInbox.openInbox() }
            )
        case .quests:
            PhoneLockedDestinationScreen(destination: .quests)
        case .inventory:
            PhoneInventoryScreen(viewModel: equipmentModel)
        case .wornEquipment:
            PhoneEquipmentScreen(viewModel: equipmentModel)
        }
    }

    private var connectionState: PhoneConnectionState {
        if viewModel.isLoading && !viewModel.hasLoadedOnce { return .syncing }
        if viewModel.errorMessage != nil, viewModel.hasLoadedOnce { return .cached }
        if viewModel.errorMessage != nil || !viewModel.hasLoadedOnce { return .offline }
        return .live
    }
}

private enum PhoneDestination: String, CaseIterable, Identifiable {
    case home
    case skills
    case adventureLog
    case quests
    case inventory
    case wornEquipment

    var id: Self { self }

    var title: String {
        switch self {
        case .home: "Home"
        case .skills: "Skills"
        case .adventureLog: "Adventure Log"
        case .quests: "Quests"
        case .inventory: "Inventory"
        case .wornEquipment: "Worn Equipment"
        }
    }

    var compactTitle: String {
        switch self {
        case .adventureLog: "LOG"
        case .wornEquipment: "EQUIPMENT"
        default: title.uppercased()
        }
    }

    var navigationAssetName: String {
        switch self {
        case .home: "NavHome"
        case .skills: "NavSkills"
        case .adventureLog: "NavLog"
        case .quests: "NavQuests"
        case .inventory: "NavInventory"
        case .wornEquipment: "NavEquipment"
        }
    }

    var seed: UInt64 {
        UInt64(Self.allCases.firstIndex(of: self) ?? 0) + 2_000
    }

    static let topRow: [PhoneDestination] = [
        .skills, .quests, .inventory, .wornEquipment
    ]

    static let bottomRow: [PhoneDestination] = [
        .home, .adventureLog
    ]
}

private enum PhoneConnectionState {
    case live
    case syncing
    case cached
    case offline

    var label: String {
        switch self {
        case .live: "LIVE"
        case .syncing: "SYNC"
        case .cached: "CACHED"
        case .offline: "OFFLINE"
        }
    }

    var colour: Color {
        switch self {
        case .live: IronroadStyle.progress
        case .syncing, .cached: IronroadStyle.levelUp
        case .offline: IronroadStyle.decay
        }
    }
}

private struct PhoneFrameNavigationBar: View {
    enum Edge: Equatable {
        case top
        case bottom
    }

    let items: [PhoneDestination]
    @Binding var destination: PhoneDestination
    let edge: Edge
    let connectionState: PhoneConnectionState?
    let openSettings: (() -> Void)?
    let unseenOutcomeCount: Int

    var body: some View {
        HStack(spacing: 5) {
            ForEach(items) { item in
                Button {
                    destination = item
                } label: {
                    VStack(spacing: 0) {
                        PhoneNavigationIcon(
                            assetName: item.navigationAssetName,
                            size: edge == .top ? 46 : 50
                        )
                        .overlay(alignment: .topTrailing) {
                            if unseenOutcomeCount > 0,
                               item == .home || item == .adventureLog {
                                PhoneOutcomeCountBadge(count: unseenOutcomeCount)
                                    .offset(x: 7, y: -2)
                            }
                        }

                        Text(item.compactTitle)
                            .font(IronroadStyle.gameFont(size: edge == .top ? 12 : 13))
                            .tracking(0.15)
                            .lineLimit(1)
                            .minimumScaleFactor(0.70)
                    }
                    .foregroundStyle(
                        destination == item
                            ? IronroadStyle.figure
                            : IronroadStyle.muted
                    )
                    .frame(maxWidth: .infinity)
                    .frame(height: edge == .top ? 68 : 74)
                    .contentShape(Rectangle())
                    .skillTileSurface(
                        colour: destination == item
                            ? IronroadStyle.selectedTile
                            : IronroadStyle.frame,
                        seed: item.seed + (edge == .top ? 20 : 40),
                        cornerCut: 7
                    )
                    .overlay {
                        if destination == item {
                            SkillTileShape(cornerCut: 7)
                                .inset(by: 2.5)
                                .stroke(
                                    IronroadStyle.levelUp.opacity(0.62),
                                    lineWidth: 1.2
                                )
                        }
                    }
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .accessibilityLabel(item.title)
                .accessibilityValue(destination == item ? "Selected" : "")
                .accessibilityAddTraits(destination == item ? .isSelected : [])
                .accessibilityHint(
                    destination == item ? "Current section" : "Opens \(item.title)"
                )
                .accessibilityIdentifier("phone.navigation.\(item.accessibilityIDComponent)")
            }

            if let connectionState, let openSettings {
                Button(action: openSettings) {
                    VStack(spacing: 0) {
                        PhoneNavigationIcon(assetName: "NavSettings", size: 50)
                            .overlay(alignment: .topTrailing) {
                                Circle()
                                    .fill(connectionState.colour)
                                    .frame(width: 8, height: 8)
                                    .overlay {
                                        Circle().stroke(.black.opacity(0.85), lineWidth: 1)
                                    }
                                    .offset(x: 1, y: 3)
                            }

                        Text("SETTINGS")
                            .font(IronroadStyle.gameFont(size: 13))
                            .tracking(0.15)
                            .lineLimit(1)
                            .foregroundStyle(IronroadStyle.muted)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 74)
                    .contentShape(Rectangle())
                    .skillTileSurface(
                        colour: IronroadStyle.frame,
                        seed: 2_099,
                        cornerCut: 7
                    )
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .accessibilityLabel(
                    "Settings. Connection \(connectionState.label.lowercased())"
                )
                .accessibilityHint("Opens connection and recovery settings")
                .accessibilityIdentifier("phone.navigation.settings")
            }
        }
        .padding(.horizontal, 8)
        .padding(edge == .top ? .top : .bottom, 6)
        .padding(edge == .top ? .bottom : .top, 5)
        .background(IronroadStyle.phoneWell)
        .overlay(alignment: edge == .top ? .bottom : .top) {
            Rectangle()
                .fill(IronroadStyle.skillBevel.opacity(0.82))
                .frame(height: 2)
        }
        .overlay {
            Rectangle()
                .stroke(IronroadStyle.phoneBevelDark, lineWidth: 2)
        }
    }
}

private extension PhoneDestination {
    var accessibilityIDComponent: String {
        switch self {
        case .home: "home"
        case .skills: "skills"
        case .adventureLog: "adventure-log"
        case .quests: "quests"
        case .inventory: "inventory"
        case .wornEquipment: "worn-equipment"
        }
    }
}

struct PhoneOutcomeCountBadge: View {
    let count: Int

    var body: some View {
        Text(count > 99 ? "99+" : String(count))
            .font(.system(size: 9, weight: .black, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, count > 9 ? 5 : 4)
            .frame(minWidth: 17, minHeight: 17)
            .background(IronroadStyle.decay)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(.black.opacity(0.9), lineWidth: 1))
            .accessibilityLabel("\(count) unseen workout outcomes")
    }
}

private struct PhoneOutcomeWaitingBanner: View {
    let count: Int
    let openOldest: () -> Void
    let openInbox: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image("NavLog")
                .resizable()
                .interpolation(.none)
                .scaledToFit()
                .frame(width: 45, height: 45)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text("\(count) OUTCOMES WAITING")
                    .font(IronroadStyle.gameFont(size: 21))
                    .foregroundStyle(IronroadStyle.figure)
                Text("Review the oldest result or open the full inbox.")
                    .font(.system(size: 12))
                    .foregroundStyle(IronroadStyle.cream)
            }
            Spacer(minLength: 4)
            Button("Oldest", action: openOldest)
                .buttonStyle(.borderedProminent)
                .tint(IronroadStyle.phoneBronze)
            Button(action: openInbox) {
                Image(systemName: "tray.full")
            }
            .accessibilityLabel("Open outcome inbox")
        }
        .padding(12)
        .stoneSurface(
            IronroadStyle.phoneRail,
            border: IronroadStyle.phoneBronze,
            cornerRadius: 7,
            seed: 9_700,
            shadow: true
        )
        .accessibilityIdentifier("phone.outcome.waiting")
    }
}

private struct PhoneShellPillar: View {
    var isTrailing = false

    var body: some View {
        GeometryReader { proxy in
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: isTrailing
                            ? [
                                IronroadStyle.phoneBevelDark,
                                IronroadStyle.phoneFrame,
                                IronroadStyle.phoneBevelLight.opacity(0.72),
                                IronroadStyle.phoneBevelDark
                            ]
                            : [
                                IronroadStyle.phoneBevelDark,
                                IronroadStyle.phoneBevelLight.opacity(0.72),
                                IronroadStyle.phoneFrame,
                                IronroadStyle.phoneBevelDark
                            ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .overlay {
                    let grooveCount = max(1, Int(proxy.size.height / 48))
                    ForEach(0...grooveCount, id: \.self) { groove in
                        let y = min(CGFloat(groove) * 48, proxy.size.height - 1)
                        Rectangle()
                            .fill(IronroadStyle.phoneBevelDark.opacity(0.92))
                            .frame(height: 1)
                            .position(x: proxy.size.width / 2, y: y)
                        Rectangle()
                            .fill(IronroadStyle.phoneBevelLight.opacity(0.28))
                            .frame(height: 1)
                            .position(x: proxy.size.width / 2, y: y + 1)
                    }
                }
                .overlay {
                    Rectangle()
                        .stroke(IronroadStyle.phoneBevelDark, lineWidth: 1.5)
                }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct PhoneNavigationIcon: View {
    let assetName: String
    let size: CGFloat

    var body: some View {
        Image(assetName)
            .resizable()
            .renderingMode(.original)
            .interpolation(.none)
            .antialiased(false)
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

private struct PhoneLockedDestinationScreen: View {
    let destination: PhoneDestination

    private var message: String {
        switch destination {
        case .quests:
            "Quest mechanics are not live yet. When they arrive, progress will be calculated from stored workouts rather than invented activity."
        case .inventory:
            "Rewards are locked until server-backed drops and collections ship. Nothing is missing from your account."
        default:
            "This destination is not available yet."
        }
    }

    var body: some View {
        ZStack {
            IronroadStyle.background.ignoresSafeArea()

            VStack(spacing: 14) {
                PhoneNavigationIcon(
                    assetName: destination.navigationAssetName,
                    size: 86
                )

                Text(destination.title.uppercased())
                    .font(IronroadStyle.gameFont(size: 27))
                    .foregroundStyle(IronroadStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)

                Text("LOCKED FOR NOW")
                    .font(.system(size: 10, weight: .heavy))
                    .tracking(1.2)
                    .foregroundStyle(IronroadStyle.header)

                Text(message)
                    .font(.system(size: 15))
                    .foregroundStyle(IronroadStyle.cream)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .frame(maxWidth: 290)
            }
            .padding(24)
            .stoneSurface(
                IronroadStyle.frame,
                border: IronroadStyle.skillBevel,
                cornerRadius: 7,
                seed: destination.seed + 100,
                shadow: true
            )
            .padding(24)
        }
        .accessibilityElement(children: .combine)
    }
}
