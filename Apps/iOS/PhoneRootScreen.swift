import SwiftUI

struct PhoneRootScreen: View {
    @ObservedObject var viewModel: SkillGridViewModel
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var energyStore: RecoveryEnergyStore
    @StateObject private var equipmentModel: PhoneEquipmentViewModel
    private let runsLiveRefreshes: Bool
    @Environment(\.scenePhase) private var scenePhase

    @State private var destination: PhoneDestination
    @State private var isShowingSettings = false

    init(
        viewModel: SkillGridViewModel,
        settings: ConnectionSettings,
        energyStore: RecoveryEnergyStore,
        runsLiveRefreshes: Bool = true
    ) {
        self.viewModel = viewModel
        self.settings = settings
        self.energyStore = energyStore
        self.runsLiveRefreshes = runsLiveRefreshes
        _equipmentModel = StateObject(
            wrappedValue: PhoneEquipmentViewModel(settings: settings)
        )

        #if DEBUG
            let initialDestination: PhoneDestination
            if ProcessInfo.processInfo.arguments.contains("--fitnessxp-demo-equipment") {
                initialDestination = .wornEquipment
            } else if ProcessInfo.processInfo.arguments.contains("--fitnessxp-demo-skills") {
                initialDestination = .skills
            } else if ProcessInfo.processInfo.arguments.contains("--fitnessxp-demo-log") {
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
            FitnessXPStyle.background.ignoresSafeArea()

            GeometryReader { proxy in
                VStack(spacing: 0) {
                    PhoneFrameNavigationBar(
                        items: PhoneDestination.topRow,
                        destination: $destination,
                        edge: .top,
                        connectionState: nil,
                        openSettings: nil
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
                        openSettings: { isShowingSettings = true }
                    )
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                .padding(.horizontal, 7)
                .padding(.bottom, 3)
            }
        }
        .sheet(isPresented: $isShowingSettings, onDismiss: {
            guard runsLiveRefreshes else { return }
            Task { await viewModel.refresh() }
        }) {
            SettingsScreen(settings: settings, energyStore: energyStore)
        }
        .task(id: settings.configurationVersion) {
            guard runsLiveRefreshes else { return }
            async let skills: Void = viewModel.refresh()
            async let energy: Void = energyStore.start()
            async let equipment: Void = equipmentModel.refresh()
            _ = await (skills, energy, equipment)
        }
        .onChange(of: scenePhase) { _, phase in
            if runsLiveRefreshes, phase == .active {
                Task {
                    async let skills: Void = viewModel.refresh()
                    async let energy: Void = energyStore.refresh()
                    async let equipment: Void = equipmentModel.refresh()
                    _ = await (skills, energy, equipment)
                }
            }
        }
        .onChange(of: energyStore.xpFinalizationRevision) { _, _ in
            guard runsLiveRefreshes else { return }
            Task { await viewModel.refresh() }
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var destinationContent: some View {
        switch destination {
        case .home:
            NavigationStack {
                PhoneHomeScreen(
                    viewModel: viewModel,
                    settings: settings,
                    energyStore: energyStore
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
                xpFinalizationRevision: energyStore.xpFinalizationRevision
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
        case .live: FitnessXPStyle.progress
        case .syncing, .cached: FitnessXPStyle.levelUp
        case .offline: FitnessXPStyle.decay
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

                        Text(item.compactTitle)
                            .font(FitnessXPStyle.gameFont(size: edge == .top ? 12 : 13))
                            .tracking(0.15)
                            .lineLimit(1)
                            .minimumScaleFactor(0.70)
                    }
                    .foregroundStyle(
                        destination == item
                            ? FitnessXPStyle.figure
                            : FitnessXPStyle.muted
                    )
                    .frame(maxWidth: .infinity)
                    .frame(height: edge == .top ? 68 : 74)
                    .contentShape(Rectangle())
                    .skillTileSurface(
                        colour: destination == item
                            ? FitnessXPStyle.selectedTile
                            : FitnessXPStyle.frame,
                        seed: item.seed + (edge == .top ? 20 : 40),
                        cornerCut: 7
                    )
                    .overlay {
                        if destination == item {
                            SkillTileShape(cornerCut: 7)
                                .inset(by: 2.5)
                                .stroke(
                                    FitnessXPStyle.levelUp.opacity(0.62),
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
                            .font(FitnessXPStyle.gameFont(size: 13))
                            .tracking(0.15)
                            .lineLimit(1)
                            .foregroundStyle(FitnessXPStyle.muted)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 74)
                    .contentShape(Rectangle())
                    .skillTileSurface(
                        colour: FitnessXPStyle.frame,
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
        .background(FitnessXPStyle.phoneWell)
        .overlay(alignment: edge == .top ? .bottom : .top) {
            Rectangle()
                .fill(FitnessXPStyle.skillBevel.opacity(0.82))
                .frame(height: 2)
        }
        .overlay {
            Rectangle()
                .stroke(FitnessXPStyle.phoneBevelDark, lineWidth: 2)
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

private struct PhoneShellPillar: View {
    var isTrailing = false

    var body: some View {
        GeometryReader { proxy in
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: isTrailing
                            ? [
                                FitnessXPStyle.phoneBevelDark,
                                FitnessXPStyle.phoneFrame,
                                FitnessXPStyle.phoneBevelLight.opacity(0.72),
                                FitnessXPStyle.phoneBevelDark
                            ]
                            : [
                                FitnessXPStyle.phoneBevelDark,
                                FitnessXPStyle.phoneBevelLight.opacity(0.72),
                                FitnessXPStyle.phoneFrame,
                                FitnessXPStyle.phoneBevelDark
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
                            .fill(FitnessXPStyle.phoneBevelDark.opacity(0.92))
                            .frame(height: 1)
                            .position(x: proxy.size.width / 2, y: y)
                        Rectangle()
                            .fill(FitnessXPStyle.phoneBevelLight.opacity(0.28))
                            .frame(height: 1)
                            .position(x: proxy.size.width / 2, y: y + 1)
                    }
                }
                .overlay {
                    Rectangle()
                        .stroke(FitnessXPStyle.phoneBevelDark, lineWidth: 1.5)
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
            FitnessXPStyle.background.ignoresSafeArea()

            VStack(spacing: 14) {
                PhoneNavigationIcon(
                    assetName: destination.navigationAssetName,
                    size: 86
                )

                Text(destination.title.uppercased())
                    .font(FitnessXPStyle.gameFont(size: 27))
                    .foregroundStyle(FitnessXPStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)

                Text("LOCKED FOR NOW")
                    .font(.system(size: 10, weight: .heavy))
                    .tracking(1.2)
                    .foregroundStyle(FitnessXPStyle.header)

                Text(message)
                    .font(.system(size: 15))
                    .foregroundStyle(FitnessXPStyle.cream)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .frame(maxWidth: 290)
            }
            .padding(24)
            .stoneSurface(
                FitnessXPStyle.frame,
                border: FitnessXPStyle.skillBevel,
                cornerRadius: 7,
                seed: destination.seed + 100,
                shadow: true
            )
            .padding(24)
        }
        .accessibilityElement(children: .combine)
    }
}
