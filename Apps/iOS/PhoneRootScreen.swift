import SwiftUI

struct PhoneRootScreen: View {
    @ObservedObject var viewModel: SkillGridViewModel
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var energyStore: RecoveryEnergyStore
    @StateObject private var equipmentModel: PhoneEquipmentViewModel
    private let runsLiveRefreshes: Bool
    @Environment(\.scenePhase) private var scenePhase

    @State private var shell: ShellOverlayPresentation
    @State private var avatarLegIndex: Int = {
        #if DEBUG
            if let raw = ProcessInfo.processInfo.environment["IRONROAD_DEMO_LEG"],
               let parsed = Int(raw) {
                return max(
                    0,
                    min(WorldMapRegion.lowlands.legCount - 1, parsed)
                )
            }
        #endif
        return 0
    }()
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
            var initialShell = ShellOverlayPresentation()
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("--ironroad-demo-equipment") {
                initialShell.select(.wornEquipment)
            } else if arguments.contains("--ironroad-demo-skills") {
                initialShell.select(.skills)
            } else if arguments.contains("--ironroad-demo-log") {
                initialShell.select(.adventureLog)
            }
            _shell = State(initialValue: initialShell)
        #else
            _shell = State(initialValue: ShellOverlayPresentation())
        #endif
    }

    var body: some View {
        ZStack {
            IronroadStyle.background.ignoresSafeArea()

            GeometryReader { proxy in
                VStack(spacing: 0) {
                    PhoneFrameNavigationBar(
                        items: ShellDestination.topRow,
                        selected: shell.selectedButton,
                        select: { shell.select($0) },
                        edge: .top,
                        connectionState: nil,
                        openSettings: nil
                    )

                    HStack(spacing: 0) {
                        PhoneShellPillar()
                            .frame(width: 14)

                        GeometryReader { wellProxy in
                            ZStack {
                                WorldMapView(
                                    region: .lowlands,
                                    avatarLegIndex: avatarLegIndex,
                                    obscuredBottomFraction: obscuredBottomFraction(
                                        viewportHeight: wellProxy.size.height
                                    )
                                )
                                .accessibilityHidden(!shell.mapIsVisible)

                                PhoneShellOverlay(
                                    coverage: shell.coverage,
                                    isPresented: !shell.isShowingMap,
                                    onDismiss: { shell.dismiss() }
                                ) {
                                    ZStack {
                                        // Opacity changes visibility without
                                        // releasing navigation or scroll state.
                                        ForEach(
                                            shell.retainedDestinations
                                        ) { destination in
                                            retainedOverlayContent(for: destination)
                                        }
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .clipped()

                        PhoneShellPillar(isTrailing: true)
                            .frame(width: 14)
                    }
                    .frame(maxHeight: .infinity)

                    PhoneFrameNavigationBar(
                        items: ShellDestination.bottomRow,
                        selected: shell.selectedButton,
                        select: { shell.select($0) },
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
    private func retainedOverlayContent(
        for destination: ShellDestination
    ) -> some View {
        overlayContent(for: destination)
            .onPreferenceChange(
                PhoneShellNavigationDepthPreferenceKey.self
            ) { depth in
                guard shell.depth(for: destination) != depth else { return }
                shell.setDepth(depth, for: destination)
            }
            .opacity(
                shell.openDestination == destination
                    ? PhoneShellOverlayLayout.presentedOpacity
                    : PhoneShellOverlayLayout.hiddenOpacity
            )
            .allowsHitTesting(shell.openDestination == destination)
            .accessibilityHidden(shell.openDestination != destination)
            .zIndex(
                shell.openDestination == destination
                    ? PhoneShellRetainedDestinationLayout.activeZIndex
                    : PhoneShellRetainedDestinationLayout.inactiveZIndex
            )
    }

    @ViewBuilder
    private func overlayContent(
        for destination: ShellDestination
    ) -> some View {
        switch destination {
        case .map:
            // The map is the persistent base layer and is never an overlay.
            EmptyView()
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
                        shell.select(.wornEquipment)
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

    private func obscuredBottomFraction(
        viewportHeight: CGFloat
    ) -> Double {
        guard !shell.isShowingMap else {
            return PhoneShellOverlayLayout.unobscuredBottomFraction
        }
        return PhoneShellOverlayLayout.obscuredBottomFraction(
            for: shell.coverage,
            viewportHeight: viewportHeight
        )
    }

    private var connectionState: PhoneConnectionState {
        if viewModel.isLoading && !viewModel.hasLoadedOnce { return .syncing }
        if viewModel.errorMessage != nil, viewModel.hasLoadedOnce { return .cached }
        if viewModel.errorMessage != nil || !viewModel.hasLoadedOnce { return .offline }
        return .live
    }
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

    let items: [ShellDestination]
    let selected: ShellDestination
    let select: (ShellDestination) -> Void
    let edge: Edge
    let connectionState: PhoneConnectionState?
    let openSettings: (() -> Void)?

    var body: some View {
        HStack(spacing: 5) {
            ForEach(items) { item in
                Button {
                    select(item)
                } label: {
                    VStack(spacing: 0) {
                        PhoneNavigationIcon(
                            assetName: item.navigationAssetName,
                            size: edge == .top ? 46 : 50
                        )

                        Text(item.compactTitle)
                            .font(IronroadStyle.gameFont(size: edge == .top ? 12 : 13))
                            .tracking(0.15)
                            .lineLimit(1)
                            .minimumScaleFactor(0.70)
                    }
                    .foregroundStyle(
                        selected == item
                            ? IronroadStyle.figure
                            : IronroadStyle.muted
                    )
                    .frame(maxWidth: .infinity)
                    .frame(height: edge == .top ? 68 : 74)
                    .contentShape(Rectangle())
                    .skillTileSurface(
                        colour: selected == item
                            ? IronroadStyle.selectedTile
                            : IronroadStyle.frame,
                        seed: item.seed + (edge == .top ? 20 : 40),
                        cornerCut: 7
                    )
                    .overlay {
                        if selected == item {
                            SkillTileShape(cornerCut: 7)
                                .inset(by: 2.5)
                                .stroke(
                                    IronroadStyle.levelUp.opacity(0.62),
                                    lineWidth: 1.2
                                )
                                .allowsHitTesting(false)
                        }
                    }
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .accessibilityLabel(item.title)
                .accessibilityValue(selected == item ? "Selected" : "")
                .accessibilityAddTraits(selected == item ? .isSelected : [])
                .accessibilityHint(accessibilityHint(for: item))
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

    private func accessibilityHint(for item: ShellDestination) -> String {
        if item == .map || selected == item {
            return "Returns to the map"
        }
        return "Opens \(item.title) over the map"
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
    let destination: ShellDestination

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
        .accessibilityIdentifier(
            "phone.\(destination.accessibilityIDComponent).screen"
        )
    }
}
