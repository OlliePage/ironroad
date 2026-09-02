import FitnessXPCore
import SwiftUI

struct WatchHomeScreen: View {
    @ObservedObject var viewModel: SkillGridViewModel
    @ObservedObject var settings: ConnectionSettings
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        GeometryReader { proxy in
            let geometry = WatchRingGeometry(size: proxy.size)

            ZStack {
                FitnessXPStyle.background.ignoresSafeArea()

                WatchRingBezel(diameter: geometry.ringDiameter)
                    .position(geometry.centre)

                centreMedallion
                    .frame(width: geometry.medallionSide, height: geometry.medallionSide)
                    .position(geometry.centre)

                destinationLink(.inventory)
                    .position(geometry.point(for: .top))
                destinationLink(.quests)
                    .position(geometry.point(for: .trailing))
                destinationLink(.skills)
                    .position(geometry.point(for: .bottom))
                destinationLink(.adventureLog)
                    .position(geometry.point(for: .leading))
            }
        }
        .containerBackground(FitnessXPStyle.background.gradient, for: .navigation)
        .toolbar(.hidden, for: .navigationBar)
        .task(id: settings.configurationVersion) { await viewModel.refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await viewModel.refresh() }
            }
        }
    }

    private var centreMedallion: some View {
        VStack(spacing: -2) {
            Text("TOTAL")
                .font(.system(size: 7, weight: .bold))
                .tracking(0.7)
                .foregroundStyle(FitnessXPStyle.header)

            Text(viewModel.totalLevel, format: .number.grouping(.never))
                .font(FitnessXPStyle.gameFont(size: 25))
                .foregroundStyle(FitnessXPStyle.cream)
                .minimumScaleFactor(0.7)

            HStack(spacing: 3) {
                Circle()
                    .fill(connectionColour)
                    .frame(width: 4, height: 4)
                Text(connectionLabel)
                    .font(.system(size: 6, weight: .bold))
                    .tracking(0.35)
                    .foregroundStyle(FitnessXPStyle.muted)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .stoneSurface(
            FitnessXPStyle.inset,
            border: FitnessXPStyle.edge,
            cornerRadius: 40,
            seed: 1_300,
            shadow: true
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Total level \(viewModel.totalLevel)")
        .accessibilityValue(connectionLabel.lowercased())
    }

    private var connectionLabel: String {
        if viewModel.isLoading && !viewModel.hasLoadedOnce { return "SYNC" }
        if viewModel.errorMessage != nil, viewModel.hasLoadedOnce { return "CACHED" }
        if viewModel.errorMessage != nil || !viewModel.hasLoadedOnce { return "OFFLINE" }
        return "LIVE"
    }

    private var connectionColour: Color {
        switch connectionLabel {
        case "LIVE": FitnessXPStyle.progress
        case "SYNC", "CACHED": FitnessXPStyle.levelUp
        default: FitnessXPStyle.decay
        }
    }

    @ViewBuilder
    private func destinationLink(_ destination: WatchDestination) -> some View {
        NavigationLink {
            switch destination {
            case .inventory:
                WatchInventoryScreen()
            case .quests:
                WatchQuestsScreen()
            case .skills:
                WatchSkillGridScreen(
                    viewModel: viewModel,
                    configurationVersion: settings.configurationVersion
                )
            case .adventureLog:
                WatchAdventureLogScreen(settings: settings)
            }
        } label: {
            VStack(spacing: 0) {
                PixelIcon(rows: destination.pixelRows)
                    .frame(width: 22, height: 22)

                Text(destination.compactLabel)
                    .font(FitnessXPStyle.gameFont(size: 8))
                    .tracking(0.05)
                    .foregroundStyle(FitnessXPStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                    .allowsTightening(true)
                    .frame(width: 42)
            }
            .frame(width: 48, height: 48)
            .stoneSurface(
                destination == .adventureLog
                    ? WatchOSRSStyle.selectedStone
                    : WatchOSRSStyle.warmStone,
                border: WatchOSRSStyle.darkBronze,
                cornerRadius: 24,
                seed: destination.seed
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(destination.title)
        .accessibilityHint("Opens \(destination.title)")
    }
}

private enum WatchDestination: CaseIterable, Equatable {
    case inventory
    case quests
    case skills
    case adventureLog

    var title: String {
        switch self {
        case .inventory: "Inventory"
        case .quests: "Quests"
        case .skills: "Skills"
        case .adventureLog: "Adventure Log"
        }
    }

    var compactLabel: String {
        switch self {
        case .adventureLog: "ADVENTURE\nLOG"
        default: title.uppercased()
        }
    }

    var seed: UInt64 {
        switch self {
        case .inventory: 1_310
        case .quests: 1_311
        case .skills: 1_312
        case .adventureLog: 1_313
        }
    }

    var pixelRows: [String] {
        switch self {
        case .inventory:
            InterfacePixelArt.pack
        case .quests:
            WatchPixelArt.scroll
        case .skills:
            InterfacePixelArt.fist
        case .adventureLog:
            WatchPixelArt.book
        }
    }
}

private struct WatchRingGeometry {
    enum Position {
        case top
        case trailing
        case bottom
        case leading
    }

    let centre: CGPoint
    let radius: CGFloat
    let ringDiameter: CGFloat
    let medallionSide: CGFloat

    init(size: CGSize) {
        let shortestSide = min(size.width, size.height)
        radius = min(68, max(50, shortestSide * 0.32))
        ringDiameter = radius * 2
        medallionSide = min(68, radius * 1.04)
        centre = CGPoint(x: size.width / 2, y: size.height / 2 + 5)
    }

    func point(for position: Position) -> CGPoint {
        switch position {
        case .top:
            CGPoint(x: centre.x, y: centre.y - radius)
        case .trailing:
            CGPoint(x: centre.x + radius, y: centre.y)
        case .bottom:
            CGPoint(x: centre.x, y: centre.y + radius)
        case .leading:
            CGPoint(x: centre.x - radius, y: centre.y)
        }
    }
}

private struct WatchRingBezel: View {
    let diameter: CGFloat

    var body: some View {
        ZStack {
            Color.clear
                .frame(width: diameter, height: diameter)
                .stoneSurface(
                    WatchOSRSStyle.panel,
                    border: WatchOSRSStyle.darkBronze,
                    cornerRadius: diameter / 2,
                    seed: 1_299,
                    shadow: true
                )

            Circle()
                .stroke(
                    LinearGradient(
                        colors: [
                            WatchOSRSStyle.bronzeHighlight,
                            WatchOSRSStyle.bronze,
                            WatchOSRSStyle.darkBronze
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 3
                )
                .padding(3)

            Circle()
                .fill(FitnessXPStyle.background)
                .overlay {
                    Circle().stroke(.black, lineWidth: 2)
                }
                .padding(12)

            ForEach(0..<4, id: \.self) { index in
                Rectangle()
                    .fill(WatchOSRSStyle.bronze)
                    .overlay { Rectangle().stroke(.black, lineWidth: 1) }
                    .frame(width: 6, height: 6)
                    .offset(y: -(diameter / 2 - 5))
                    .rotationEffect(.degrees(Double(index) * 90 + 45))
            }
        }
        .frame(width: diameter, height: diameter)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct WatchSkillGridScreen: View {
    @ObservedObject var viewModel: SkillGridViewModel
    let configurationVersion: Int
    @Environment(\.scenePhase) private var scenePhase

    private let columns = [
        GridItem(.flexible(), spacing: 5),
        GridItem(.flexible(), spacing: 5)
    ]

    var body: some View {
        ZStack {
            FitnessXPStyle.background.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 6) {
                    header

                    LazyVGrid(columns: columns, spacing: 5) {
                        ForEach(viewModel.snapshots) { snapshot in
                            NavigationLink {
                                WatchSkillDetailScreen(snapshot: snapshot)
                            } label: {
                                WatchSkillTile(snapshot: snapshot)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(4)
                    .background(FitnessXPStyle.skillCanvas)

                    statusLine
                }
                .padding(.horizontal, 2)
            }
            .scrollIndicators(.hidden)
            .refreshable { await viewModel.refresh() }
        }
        .preferredColorScheme(.dark)
        .navigationTitle("Skills")
        .containerBackground(FitnessXPStyle.background.gradient, for: .navigation)
        .task(id: configurationVersion) { await viewModel.refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await viewModel.refresh() }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 5) {
            VStack(alignment: .leading, spacing: -2) {
                Text("TOTAL LEVEL")
                    .font(.system(size: 7, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(FitnessXPStyle.header)
                Text(viewModel.totalLevel, format: .number.grouping(.never))
                    .font(FitnessXPStyle.gameFont(size: 28))
                    .foregroundStyle(FitnessXPStyle.cream)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
            }

            Spacer(minLength: 0)

            VStack(alignment: .trailing, spacing: -1) {
                Text("FITNESS")
                    .font(.system(size: 7, weight: .bold))
                    .tracking(0.5)
                    .foregroundStyle(FitnessXPStyle.header)
                Text(viewModel.fitnessLevel, format: .number)
                    .font(FitnessXPStyle.gameFont(size: 22))
                    .foregroundStyle(FitnessXPStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .stoneSurface(
            WatchOSRSStyle.panel,
            border: WatchOSRSStyle.darkBronze,
            cornerRadius: 6,
            seed: 1_400,
            shadow: true
        )
        .accessibilityElement(children: .combine)
    }

    private var statusLine: some View {
        Group {
            if let errorMessage = viewModel.errorMessage {
                Text(errorMessage.uppercased())
            } else if viewModel.isLoading && !viewModel.hasLoadedOnce {
                Text("LOADING...")
            } else if !viewModel.hasLoadedOnce {
                Text("NOT CONNECTED")
            }
        }
        .font(FitnessXPStyle.gameFont(size: 11))
        .foregroundStyle(FitnessXPStyle.subdued)
        .multilineTextAlignment(.center)
        .padding(.vertical, 3)
    }
}

private struct WatchSkillDetailScreen: View {
    let snapshot: SkillSnapshot

    var body: some View {
        ZStack {
            FitnessXPStyle.background.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 6) {
                    hero
                    progressPanel
                    ledgerPanel
                }
                .padding(.horizontal, 2)
                .padding(.bottom, 6)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle(snapshot.skill.displayName)
        .containerBackground(FitnessXPStyle.background.gradient, for: .navigation)
    }

    private var hero: some View {
        HStack(spacing: 6) {
            SkillIcon(skill: snapshot.skill)
                .frame(width: 70, height: 70)

            VStack(alignment: .leading, spacing: 0) {
                Text(snapshot.skill.displayName.uppercased())
                    .font(FitnessXPStyle.gameFont(size: 15))
                    .foregroundStyle(FitnessXPStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)

                Text(snapshot.isAtMaximumLevel ? "MASTERED" : "LEVEL")
                    .font(.system(size: 7, weight: .heavy))
                    .tracking(0.5)
                    .foregroundStyle(FitnessXPStyle.header)

                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(snapshot.level, format: .number.grouping(.never))
                    Text("/")
                        .foregroundStyle(FitnessXPStyle.muted)
                    Text(LevelCurve.maximumLevel, format: .number.grouping(.never))
                }
                .font(FitnessXPStyle.gameFont(size: 24))
                .foregroundStyle(FitnessXPStyle.figure)
                .shadow(color: .black, radius: 0, x: 1, y: 1)
            }

            Spacer(minLength: 0)
        }
        .padding(7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .skillTileSurface(
            colour: FitnessXPStyle.skillStone,
            seed: snapshot.skill.designSeed &+ 2_500,
            cornerCut: 6
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(snapshot.skill.displayName), level \(snapshot.level) of \(LevelCurve.maximumLevel)"
        )
    }

    private var progressPanel: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(snapshot.isAtMaximumLevel ? "MAX LEVEL" : "TO LEVEL \(snapshot.level + 1)")
                    .font(FitnessXPStyle.gameFont(size: 11))
                    .foregroundStyle(
                        snapshot.isAtMaximumLevel
                            ? FitnessXPStyle.levelUp
                            : FitnessXPStyle.cream
                    )

                Spacer(minLength: 3)

                Text(progressText)
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .foregroundStyle(FitnessXPStyle.muted)
            }

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Rectangle().fill(.black.opacity(0.55))
                    Rectangle()
                        .fill(
                            snapshot.isAtMaximumLevel
                                ? FitnessXPStyle.levelUp
                                : FitnessXPStyle.progress
                        )
                        .frame(width: proxy.size.width * clampedProgress)
                }
            }
            .frame(height: 5)

            WatchSkillValueRow(
                label: "TOTAL XP",
                value: WatchSkillXPFormat.text(snapshot.totalXP),
                colour: FitnessXPStyle.figure
            )

            if snapshot.isAtMaximumLevel {
                Text("XP STILL ACCUMULATES")
                    .font(.system(size: 7, weight: .heavy))
                    .tracking(0.35)
                    .foregroundStyle(FitnessXPStyle.muted)
            } else {
                WatchSkillValueRow(
                    label: "NEXT LEVEL",
                    value: WatchSkillXPFormat.text(nextLevelXP),
                    colour: FitnessXPStyle.cream
                )
                WatchSkillValueRow(
                    label: "REMAINING",
                    value: snapshot.xpToNextLevel.map {
                        WatchSkillXPFormat.text($0)
                    } ?? "—",
                    colour: FitnessXPStyle.progress
                )
            }
        }
        .padding(7)
        .stoneSurface(
            WatchOSRSStyle.darkWell,
            border: WatchOSRSStyle.darkBronze,
            cornerRadius: 3,
            seed: snapshot.skill.designSeed &+ 2_600
        )
    }

    private var ledgerPanel: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("XP LEDGER")
                .font(FitnessXPStyle.gameFont(size: 12))
                .foregroundStyle(FitnessXPStyle.cream)

            WatchSkillValueRow(
                label: "EARNED",
                value: WatchSkillXPFormat.text(snapshot.earnedXP),
                colour: FitnessXPStyle.progress
            )
            WatchSkillValueRow(
                label: "GRANTED",
                value: WatchSkillXPFormat.text(snapshot.grantedXP),
                colour: FitnessXPStyle.levelUp
            )
        }
        .padding(7)
        .stoneSurface(
            WatchOSRSStyle.warmStone,
            border: WatchOSRSStyle.darkBronze,
            cornerRadius: 3,
            seed: snapshot.skill.designSeed &+ 2_700
        )
    }

    private var clampedProgress: Double {
        snapshot.isAtMaximumLevel ? 1 : min(max(snapshot.progress, 0), 1)
    }

    private var progressText: String {
        snapshot.isAtMaximumLevel
            ? "COMPLETE"
            : clampedProgress.formatted(.percent.precision(.fractionLength(0)))
    }

    private var nextLevelXP: Int {
        LevelCurve.xp(
            forLevel: min(snapshot.level + 1, LevelCurve.maximumLevel)
        )
    }
}

private struct WatchSkillValueRow: View {
    let label: String
    let value: String
    let colour: Color

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(label)
                .font(.system(size: 7, weight: .heavy))
                .tracking(0.35)
                .foregroundStyle(FitnessXPStyle.header)

            Spacer(minLength: 3)

            Text(value)
                .font(FitnessXPStyle.gameFont(size: 12))
                .foregroundStyle(colour)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label), \(value) XP")
    }
}

private enum WatchSkillXPFormat {
    static func text(_ value: Double) -> String {
        guard value.isFinite else { return "—" }
        return max(0, value).formatted(
            .number
                .grouping(.automatic)
                .precision(.fractionLength(0...2))
        )
    }

    static func text(_ value: Int) -> String {
        max(0, value).formatted(.number.grouping(.automatic))
    }
}

private struct WatchSkillTile: View {
    let snapshot: SkillSnapshot

    private var tileColour: Color {
        return FitnessXPStyle.skillStone
    }

    private var progressColour: Color {
        if snapshot.isDecaying { return FitnessXPStyle.decay }
        return FitnessXPStyle.progress
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topTrailing) {
                SkillIcon(skill: snapshot.skill)
                    .frame(width: 56, height: 56)
                    .frame(maxWidth: .infinity, alignment: .leading)

                StackedLevel(level: snapshot.level, size: 17)
                    .frame(width: 34, height: 29)
            }
            .frame(height: 56)

            Spacer(minLength: 1)

            HStack(spacing: 2) {
                Text(snapshot.skill.displayName.uppercased())
                    .font(FitnessXPStyle.gameFont(size: 8))
                    .tracking(0.05)
                    .foregroundStyle(FitnessXPStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
                    .lineLimit(1)
                    .minimumScaleFactor(0.52)

                Spacer(minLength: 0)

                if let days = snapshot.decayDaysRemaining {
                    Text("v\(days)d")
                        .font(FitnessXPStyle.gameFont(size: 9))
                        .foregroundStyle(FitnessXPStyle.decayText)
                        .shadow(color: .black, radius: 0, x: 1, y: 1)
                }
            }
        }
        .padding(.top, 5)
        .padding(.horizontal, 5)
        .padding(.bottom, 5)
        .frame(maxWidth: .infinity, minHeight: 94, maxHeight: 94)
        .skillTileSurface(
            colour: tileColour,
            seed: snapshot.skill.designSeed &+ 1_500,
            cornerCut: 5
        )
        .overlay(alignment: .bottom) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Rectangle().fill(.black.opacity(0.45))
                    Rectangle()
                        .fill(progressColour)
                        .frame(width: proxy.size.width * snapshot.progress)
                }
            }
            .frame(height: 2)
            .padding(.horizontal, 3)
            .padding(.bottom, 3)
        }
        .overlay(alignment: .bottomTrailing) {
            if snapshot.hasPet {
                PixelIcon(rows: InterfacePixelArt.pet)
                    .frame(width: 9, height: 9)
                    .padding(.trailing, 3)
                    .padding(.bottom, 5)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(snapshot.skill.displayName), level \(snapshot.level) of 99")
        .accessibilityValue(accessibilityValue)
    }

    private var accessibilityValue: String {
        if snapshot.level >= LevelCurve.maximumLevel {
            return "maximum level"
        }
        return "\(Int(snapshot.progress * 100)) per cent to next level"
    }
}

private struct WatchInventoryScreen: View {
    private let columns = [
        GridItem(.flexible(), spacing: 4),
        GridItem(.flexible(), spacing: 4),
        GridItem(.flexible(), spacing: 4)
    ]

    var body: some View {
        WatchDestinationScaffold(
            title: "INVENTORY",
            subtitle: "YOUR REWARDS",
            iconRows: InterfacePixelArt.pack,
            seed: 1_600
        ) {
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(0..<6, id: \.self) { slot in
                    PixelIcon(rows: WatchPixelArt.emptySlot)
                        .frame(width: 22, height: 22)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .stoneSurface(
                            WatchOSRSStyle.darkWell,
                            border: WatchOSRSStyle.darkBronze,
                            cornerRadius: 3,
                            seed: UInt64(1_610 + slot)
                        )
                        .accessibilityLabel("Empty inventory slot")
                }
            }

            Text("NO REWARDS YET")
                .font(FitnessXPStyle.gameFont(size: 13))
                .foregroundStyle(FitnessXPStyle.subdued)
                .multilineTextAlignment(.center)
        }
        .navigationTitle("Inventory")
    }
}

private struct WatchQuestsScreen: View {
    var body: some View {
        WatchDestinationScaffold(
            title: "QUESTS",
            subtitle: "QUEST BOARD",
            iconRows: WatchPixelArt.scroll,
            seed: 1_700
        ) {
            WatchLockedCard(
                title: "DAILY QUESTS",
                message: "Awaiting a quest feed",
                seed: 1_710
            )
            WatchLockedCard(
                title: "WEEKLY QUESTS",
                message: "Awaiting a quest feed",
                seed: 1_711
            )
        }
        .navigationTitle("Quests")
    }
}

private struct WatchAdventureLogScreen: View {
    @ObservedObject var settings: ConnectionSettings
    @StateObject private var viewModel: WatchAdventureLogViewModel

    init(settings: ConnectionSettings) {
        self.settings = settings
        _viewModel = StateObject(
            wrappedValue: WatchAdventureLogViewModel(settings: settings)
        )
    }

    var body: some View {
        WatchDestinationScaffold(
            title: "ADVENTURE LOG",
            subtitle: "WORKOUT HISTORY",
            iconRows: WatchPixelArt.book,
            seed: 1_800
        ) {
            adventureLogContent
        }
        .navigationTitle("Adventure Log")
        .task(id: settings.configurationVersion) {
            await viewModel.refresh()
        }
        .refreshable { await viewModel.refresh() }
    }

    @ViewBuilder
    private var adventureLogContent: some View {
        if viewModel.isLoading && viewModel.workouts.isEmpty {
            WatchLoadingPanel(label: "READING THE LOG...")
        } else if let errorMessage = viewModel.errorMessage,
                  viewModel.workouts.isEmpty
        {
            WatchLogMessagePanel(
                title: "LOG UNAVAILABLE",
                message: errorMessage,
                iconRows: WatchPixelArt.lock,
                seed: 1_801
            )
        } else if viewModel.workouts.isEmpty {
            WatchLogMessagePanel(
                title: "NO ADVENTURES YET",
                message: "Finish a Hevy workout and its XP will appear here.",
                iconRows: WatchPixelArt.book,
                seed: 1_802
            )
        } else {
            ForEach(viewModel.workouts) { workout in
                NavigationLink {
                    WatchWorkoutDetailScreen(
                        summary: workout,
                        settings: settings
                    )
                } label: {
                    WatchWorkoutRow(workout: workout)
                }
                .buttonStyle(.plain)
            }

            if let errorMessage = viewModel.errorMessage {
                Text(errorMessage.uppercased())
                    .font(FitnessXPStyle.gameFont(size: 10))
                    .foregroundStyle(FitnessXPStyle.decayText)
                    .multilineTextAlignment(.center)
            }
        }
    }
}

@MainActor
private final class WatchAdventureLogViewModel: ObservableObject {
    @Published private(set) var workouts: [WorkoutSummaryPayload] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    private let settings: ConnectionSettings
    private var refreshGeneration = 0

    init(settings: ConnectionSettings) {
        self.settings = settings
    }

    func refresh() async {
        guard let configuration = settings.configuration else {
            errorMessage = SkillsAPIError.notConfigured.errorDescription
            isLoading = false
            return
        }

        refreshGeneration &+= 1
        let generation = refreshGeneration
        isLoading = true

        do {
            let payload = try await SkillsAPIClient(
                baseURL: configuration.url,
                readKey: configuration.key
            ).workouts()
            guard generation == refreshGeneration else { return }
            workouts = payload.workouts
            errorMessage = nil
        } catch {
            guard generation == refreshGeneration else { return }
            errorMessage = WatchAdventureLogError.message(for: error)
        }

        if generation == refreshGeneration {
            isLoading = false
        }
    }
}

private struct WatchWorkoutRow: View {
    let workout: WorkoutSummaryPayload

    var body: some View {
        HStack(spacing: 7) {
            PixelIcon(rows: WatchPixelArt.book)
                .frame(width: 27, height: 27)

            VStack(alignment: .leading, spacing: 1) {
                Text(workout.title.uppercased())
                    .font(FitnessXPStyle.gameFont(size: 13))
                    .fontWeight(.bold)
                    .foregroundStyle(FitnessXPStyle.figure)
                    .lineLimit(1)

                Text(metadata)
                    .font(.system(size: 7, weight: .bold))
                    .tracking(0.35)
                    .foregroundStyle(FitnessXPStyle.header)
                    .lineLimit(1)

                if !workout.detailsAvailable {
                    Text("SUMMARY ONLY")
                        .font(.system(size: 6, weight: .heavy))
                        .tracking(0.35)
                        .foregroundStyle(FitnessXPStyle.lagging)
                }
            }

            Spacer(minLength: 2)
            WatchXPBadge(xp: workout.totalXP)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(
            WatchOSRSStyle.warmStone,
            border: WatchOSRSStyle.darkBronze,
            cornerRadius: 2,
            seed: WatchStableSeed.value(for: workout.id, base: 1_820)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(workout.title), \(WatchXPFormat.text(workout.totalXP)) XP"
        )
    }

    private var metadata: String {
        let date = workout.endedAt.formatted(
            .dateTime.day().month(.abbreviated)
        ).uppercased()
        let noun = workout.exerciseCount == 1 ? "EXERCISE" : "EXERCISES"
        return "\(date) | \(workout.exerciseCount) \(noun)"
    }
}

private struct WatchWorkoutDetailScreen: View {
    let summary: WorkoutSummaryPayload
    @ObservedObject var settings: ConnectionSettings
    @StateObject private var viewModel: WatchWorkoutDetailViewModel

    init(summary: WorkoutSummaryPayload, settings: ConnectionSettings) {
        self.summary = summary
        self.settings = settings
        _viewModel = StateObject(
            wrappedValue: WatchWorkoutDetailViewModel(
                workoutID: summary.id,
                settings: settings
            )
        )
    }

    var body: some View {
        ZStack {
            FitnessXPStyle.background.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 6) {
                    WatchLogHero(
                        eyebrow: "WORKOUT",
                        title: viewModel.detail?.title ?? summary.title,
                        metadata: workoutMetadata,
                        xp: viewModel.detail?.totalXP ?? summary.totalXP,
                        iconRows: WatchPixelArt.book,
                        seed: 1_900
                    )

                    detailContent
                }
                .padding(.horizontal, 2)
                .padding(.bottom, 6)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle("Workout")
        .containerBackground(FitnessXPStyle.background.gradient, for: .navigation)
        .task(id: settings.configurationVersion) {
            await viewModel.refresh()
        }
        .refreshable { await viewModel.refresh() }
    }

    @ViewBuilder
    private var detailContent: some View {
        if let detail = viewModel.detail {
            WatchAttributionPanel(
                attributions: detail.attributions,
                seed: 1_901
            )

            if detail.detailsAvailable, !detail.exercises.isEmpty {
                ForEach(detail.exercises) { exercise in
                    NavigationLink {
                        WatchExerciseDetailScreen(exercise: exercise)
                    } label: {
                        WatchExerciseRow(exercise: exercise)
                    }
                    .buttonStyle(.plain)
                }
            } else {
                WatchLogMessagePanel(
                    title: "SUMMARY SAVED",
                    message: detail.detailMessage
                        ?? "This workout predates detailed set history. Its awarded XP is still included.",
                    iconRows: WatchPixelArt.scroll,
                    seed: 1_902
                )
            }
        } else if viewModel.isLoading {
            WatchLoadingPanel(label: "OPENING WORKOUT...")
        } else if let errorMessage = viewModel.errorMessage {
            WatchLogMessagePanel(
                title: "WORKOUT UNAVAILABLE",
                message: errorMessage,
                iconRows: WatchPixelArt.lock,
                seed: 1_903
            )
        }
    }

    private var workoutMetadata: String {
        let endedAt = viewModel.detail?.endedAt ?? summary.endedAt
        let startedAt = viewModel.detail?.startedAt ?? summary.startedAt
        let date = endedAt.formatted(
            .dateTime.day().month(.abbreviated).hour().minute()
        ).uppercased()
        guard let startedAt else { return date }
        let minutes = max(0, Int(endedAt.timeIntervalSince(startedAt) / 60))
        return "\(date) | \(minutes) MIN"
    }
}

@MainActor
private final class WatchWorkoutDetailViewModel: ObservableObject {
    @Published private(set) var detail: WorkoutDetailPayload?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    private let workoutID: String
    private let settings: ConnectionSettings
    private var refreshGeneration = 0

    init(workoutID: String, settings: ConnectionSettings) {
        self.workoutID = workoutID
        self.settings = settings
    }

    func refresh() async {
        guard let configuration = settings.configuration else {
            errorMessage = SkillsAPIError.notConfigured.errorDescription
            isLoading = false
            return
        }

        refreshGeneration &+= 1
        let generation = refreshGeneration
        isLoading = true

        do {
            let payload = try await SkillsAPIClient(
                baseURL: configuration.url,
                readKey: configuration.key
            ).workout(id: workoutID)
            guard generation == refreshGeneration else { return }
            detail = payload
            errorMessage = nil
        } catch {
            guard generation == refreshGeneration else { return }
            errorMessage = WatchAdventureLogError.message(for: error)
        }

        if generation == refreshGeneration {
            isLoading = false
        }
    }
}

private struct WatchExerciseRow: View {
    let exercise: WorkoutExercisePayload

    var body: some View {
        HStack(spacing: 7) {
            PixelIcon(rows: WatchPixelArt.weight)
                .frame(width: 26, height: 26)

            VStack(alignment: .leading, spacing: 1) {
                Text(exercise.title.uppercased())
                    .font(FitnessXPStyle.gameFont(size: 12))
                    .fontWeight(.bold)
                    .foregroundStyle(FitnessXPStyle.figure)
                    .lineLimit(2)

                Text("\(exercise.sets.count) \(exercise.sets.count == 1 ? "SET" : "SETS")")
                    .font(.system(size: 7, weight: .bold))
                    .tracking(0.4)
                    .foregroundStyle(FitnessXPStyle.header)
            }

            Spacer(minLength: 2)
            WatchXPBadge(xp: exercise.totalXP)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(
            WatchOSRSStyle.warmStone,
            border: WatchOSRSStyle.darkBronze,
            cornerRadius: 2,
            seed: UInt64(1_920 + max(0, exercise.index))
        )
        .accessibilityElement(children: .combine)
    }
}

private struct WatchExerciseDetailScreen: View {
    let exercise: WorkoutExercisePayload

    var body: some View {
        ZStack {
            FitnessXPStyle.background.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 6) {
                    WatchLogHero(
                        eyebrow: "EXERCISE",
                        title: exercise.title,
                        metadata: "\(exercise.sets.count) \(exercise.sets.count == 1 ? "SET" : "SETS")",
                        xp: exercise.totalXP,
                        iconRows: WatchPixelArt.weight,
                        seed: 2_000
                    )

                    WatchAttributionPanel(
                        attributions: exercise.attributions,
                        seed: 2_001
                    )

                    ForEach(exercise.sets) { set in
                        NavigationLink {
                            WatchSetDetailScreen(
                                set: set,
                                exerciseTitle: exercise.title
                            )
                        } label: {
                            WatchSetRow(set: set)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 2)
                .padding(.bottom, 6)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle("Exercise")
        .containerBackground(FitnessXPStyle.background.gradient, for: .navigation)
    }
}

private struct WatchSetRow: View {
    let set: WorkoutSetPayload

    var body: some View {
        HStack(spacing: 7) {
            Text(set.index + 1, format: .number)
                .font(FitnessXPStyle.gameFont(size: 22))
                .foregroundStyle(set.isScored ? FitnessXPStyle.figure : FitnessXPStyle.subdued)
                .frame(width: 25, height: 25)
                .background(FitnessXPStyle.inset)
                .overlay { Rectangle().stroke(.black, lineWidth: 1) }

            VStack(alignment: .leading, spacing: 1) {
                Text(WatchSetFormat.primaryMetric(set))
                    .font(FitnessXPStyle.gameFont(size: 12))
                    .fontWeight(.bold)
                    .foregroundStyle(FitnessXPStyle.cream)
                    .lineLimit(1)

                Text(set.type.uppercased())
                    .font(.system(size: 7, weight: .bold))
                    .tracking(0.35)
                    .foregroundStyle(FitnessXPStyle.header)
            }

            Spacer(minLength: 2)
            WatchXPBadge(xp: set.totalXP, isScored: set.isScored)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(
            set.isScored ? WatchOSRSStyle.warmStone : WatchOSRSStyle.darkWell,
            border: WatchOSRSStyle.darkBronze,
            cornerRadius: 2,
            seed: UInt64(2_020 + max(0, set.index))
        )
        .accessibilityElement(children: .combine)
    }
}

private struct WatchSetDetailScreen: View {
    let set: WorkoutSetPayload
    let exerciseTitle: String

    var body: some View {
        ZStack {
            FitnessXPStyle.background.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 6) {
                    WatchLogHero(
                        eyebrow: "SET \(set.index + 1)",
                        title: exerciseTitle,
                        metadata: WatchSetFormat.primaryMetric(set),
                        xp: set.totalXP,
                        iconRows: WatchPixelArt.weight,
                        seed: 2_100
                    )

                    WatchSetMetricPanel(set: set)

                    if set.isScored {
                        WatchAttributionPanel(
                            attributions: set.attributions,
                            seed: 2_101
                        )
                    } else {
                        WatchLogMessagePanel(
                            title: "NOT SCORED",
                            message: set.message
                                ?? "This set did not meet the scoring rules.",
                            iconRows: WatchPixelArt.lock,
                            seed: 2_102
                        )
                    }
                }
                .padding(.horizontal, 2)
                .padding(.bottom, 6)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle("Set \(set.index + 1)")
        .containerBackground(FitnessXPStyle.background.gradient, for: .navigation)
    }
}

private struct WatchSetMetricPanel: View {
    let set: WorkoutSetPayload

    var body: some View {
        VStack(spacing: 4) {
            WatchMetricRow(label: "TYPE", value: set.type.uppercased())

            if let weight = set.weightKilograms {
                WatchMetricRow(
                    label: "WEIGHT",
                    value: "\(WatchXPFormat.compactNumber(weight)) KG"
                )
            }
            if let repetitions = set.repetitions {
                WatchMetricRow(
                    label: "REPS",
                    value: WatchXPFormat.compactNumber(repetitions)
                )
            }
            if let distance = set.distanceMetres {
                WatchMetricRow(
                    label: "DISTANCE",
                    value: "\(WatchXPFormat.compactNumber(distance)) M"
                )
            }
            if let duration = set.durationSeconds {
                WatchMetricRow(
                    label: "DURATION",
                    value: WatchSetFormat.duration(duration)
                )
            }
            if let rpe = set.rpe {
                WatchMetricRow(
                    label: "RPE",
                    value: WatchXPFormat.compactNumber(rpe)
                )
            }
        }
        .padding(7)
        .stoneSurface(
            WatchOSRSStyle.darkWell,
            border: WatchOSRSStyle.darkBronze,
            cornerRadius: 2,
            seed: 2_103
        )
    }
}

private struct WatchMetricRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label)
                .font(.system(size: 7, weight: .bold))
                .tracking(0.45)
                .foregroundStyle(FitnessXPStyle.header)
            Spacer(minLength: 4)
            Text(value)
                .font(FitnessXPStyle.gameFont(size: 13))
                .foregroundStyle(FitnessXPStyle.cream)
        }
    }
}

private struct WatchLogHero: View {
    let eyebrow: String
    let title: String
    let metadata: String
    let xp: Double
    let iconRows: [String]
    let seed: UInt64

    var body: some View {
        HStack(spacing: 7) {
            PixelIcon(rows: iconRows)
                .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 0) {
                Text(eyebrow)
                    .font(.system(size: 7, weight: .heavy))
                    .tracking(0.55)
                    .foregroundStyle(FitnessXPStyle.header)
                Text(title.uppercased())
                    .font(FitnessXPStyle.gameFont(size: 14))
                    .fontWeight(.bold)
                    .foregroundStyle(FitnessXPStyle.figure)
                    .lineLimit(2)
                Text(metadata)
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(FitnessXPStyle.muted)
                    .lineLimit(1)
            }

            Spacer(minLength: 2)
            WatchXPBadge(xp: xp, prominent: true)
        }
        .padding(7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(
            WatchOSRSStyle.panel,
            border: WatchOSRSStyle.darkBronze,
            cornerRadius: 2,
            seed: seed,
            shadow: true
        )
        .accessibilityElement(children: .combine)
    }
}

private struct WatchXPBadge: View {
    let xp: Double
    var isScored = true
    var prominent = false

    var body: some View {
        VStack(alignment: .trailing, spacing: -2) {
            Text(isScored ? "+\(WatchXPFormat.text(xp))" : "-")
                .font(FitnessXPStyle.gameFont(size: prominent ? 19 : 15))
                .foregroundStyle(isScored ? FitnessXPStyle.figure : FitnessXPStyle.subdued)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            Text("XP")
                .font(.system(size: 6, weight: .heavy))
                .tracking(0.45)
                .foregroundStyle(FitnessXPStyle.header)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(isScored ? "\(WatchXPFormat.text(xp)) XP gained" : "Not scored")
    }
}

private struct WatchAttributionPanel: View {
    let attributions: [WorkoutXPAttributionPayload]
    let seed: UInt64

    var body: some View {
        VStack(spacing: 3) {
            HStack {
                Text("XP GAINED")
                    .font(.system(size: 7, weight: .heavy))
                    .tracking(0.55)
                    .foregroundStyle(FitnessXPStyle.header)
                Spacer()
            }

            if attributions.isEmpty {
                Text("NO SKILL XP")
                    .font(FitnessXPStyle.gameFont(size: 11))
                    .foregroundStyle(FitnessXPStyle.subdued)
                    .frame(maxWidth: .infinity)
            } else {
                ForEach(attributions) { attribution in
                    HStack(spacing: 5) {
                        if let skill = Skill(rawValue: attribution.skill) {
                            SkillIcon(skill: skill)
                                .frame(width: 20, height: 20)
                        } else {
                            PixelIcon(rows: WatchPixelArt.spark)
                                .frame(width: 18, height: 18)
                        }

                        Text(attribution.displayName.uppercased())
                            .font(.system(size: 7, weight: .bold))
                            .tracking(0.35)
                            .foregroundStyle(FitnessXPStyle.cream)
                            .lineLimit(1)

                        Spacer(minLength: 2)

                        Text("+\(WatchXPFormat.text(attribution.xp))")
                            .font(FitnessXPStyle.gameFont(size: 13))
                            .foregroundStyle(FitnessXPStyle.figure)
                    }
                }
            }
        }
        .padding(7)
        .stoneSurface(
            WatchOSRSStyle.darkWell,
            border: WatchOSRSStyle.darkBronze,
            cornerRadius: 2,
            seed: seed
        )
    }
}

private struct WatchLoadingPanel: View {
    let label: String

    var body: some View {
        VStack(spacing: 7) {
            ProgressView()
                .tint(FitnessXPStyle.figure)
            Text(label)
                .font(FitnessXPStyle.gameFont(size: 11))
                .foregroundStyle(FitnessXPStyle.subdued)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 15)
        .accessibilityElement(children: .combine)
    }
}

private struct WatchLogMessagePanel: View {
    let title: String
    let message: String
    let iconRows: [String]
    let seed: UInt64

    var body: some View {
        VStack(spacing: 5) {
            PixelIcon(rows: iconRows)
                .frame(width: 30, height: 30)
            Text(title)
                .font(FitnessXPStyle.gameFont(size: 13))
                .fontWeight(.bold)
                .foregroundStyle(FitnessXPStyle.figure)
            Text(message)
                .font(FitnessXPStyle.gameFont(size: 11))
                .foregroundStyle(FitnessXPStyle.muted)
                .multilineTextAlignment(.center)
        }
        .padding(8)
        .frame(maxWidth: .infinity)
        .stoneSurface(
            WatchOSRSStyle.darkWell,
            border: WatchOSRSStyle.darkBronze,
            cornerRadius: 2,
            seed: seed
        )
        .accessibilityElement(children: .combine)
    }
}

private enum WatchSetFormat {
    static func primaryMetric(_ set: WorkoutSetPayload) -> String {
        if let weight = set.weightKilograms, let repetitions = set.repetitions {
            return "\(WatchXPFormat.compactNumber(weight)) KG x \(WatchXPFormat.compactNumber(repetitions))"
        }
        if let repetitions = set.repetitions {
            return "\(WatchXPFormat.compactNumber(repetitions)) REPS"
        }
        if let distance = set.distanceMetres {
            return "\(WatchXPFormat.compactNumber(distance)) M"
        }
        if let seconds = set.durationSeconds {
            return duration(seconds)
        }
        return set.isScored ? "SCORED SET" : "UNSCORED SET"
    }

    static func duration(_ seconds: Double) -> String {
        let totalSeconds = max(0, Int(seconds.rounded()))
        let minutes = totalSeconds / 60
        let remainder = totalSeconds % 60
        if minutes == 0 { return "\(remainder) SEC" }
        return "\(minutes):\(String(format: "%02d", remainder))"
    }
}

private enum WatchXPFormat {
    static func text(_ value: Double) -> String {
        max(0, value).formatted(
            .number
                .grouping(.automatic)
                .precision(.fractionLength(0))
        )
    }

    static func compactNumber(_ value: Double) -> String {
        if value.rounded() == value {
            return value.formatted(.number.grouping(.never).precision(.fractionLength(0)))
        }
        return value.formatted(
            .number.grouping(.never).precision(.fractionLength(0...1))
        )
    }
}

private enum WatchStableSeed {
    static func value(for string: String, base: UInt64) -> UInt64 {
        var hash = base
        for byte in string.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return hash
    }
}

private enum WatchAdventureLogError {
    static func message(for error: Error) -> String {
        (error as? SkillsAPIError)?.errorDescription
            ?? error.localizedDescription
    }
}

private struct WatchDestinationScaffold<Content: View>: View {
    let title: String
    let subtitle: String
    let iconRows: [String]
    let seed: UInt64
    let content: Content

    init(
        title: String,
        subtitle: String,
        iconRows: [String],
        seed: UInt64,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.iconRows = iconRows
        self.seed = seed
        self.content = content()
    }

    var body: some View {
        ZStack {
            FitnessXPStyle.background.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 7) {
                    HStack(spacing: 7) {
                        PixelIcon(rows: iconRows)
                            .frame(width: 30, height: 30)

                        VStack(alignment: .leading, spacing: -1) {
                            Text(title)
                                .font(FitnessXPStyle.gameFont(size: 13))
                                .fontWeight(.bold)
                                .tracking(0.65)
                                .foregroundStyle(FitnessXPStyle.figure)
                            Text(subtitle)
                                .font(FitnessXPStyle.gameFont(size: 11))
                                .foregroundStyle(FitnessXPStyle.header)
                        }

                        Spacer(minLength: 0)
                    }
                    .padding(7)
                    .stoneSurface(
                        WatchOSRSStyle.panel,
                        border: WatchOSRSStyle.darkBronze,
                        cornerRadius: 2,
                        seed: seed,
                        shadow: true
                    )

                    content
                }
                .padding(.horizontal, 2)
                .padding(.bottom, 6)
            }
            .scrollIndicators(.hidden)
        }
        .containerBackground(FitnessXPStyle.background.gradient, for: .navigation)
    }
}

private struct WatchLockedCard: View {
    let title: String
    let message: String
    let seed: UInt64

    var body: some View {
        HStack(spacing: 7) {
            PixelIcon(rows: WatchPixelArt.lock)
                .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(FitnessXPStyle.gameFont(size: 12))
                    .fontWeight(.bold)
                    .tracking(0.45)
                    .foregroundStyle(FitnessXPStyle.figure)
                Text(message)
                    .font(FitnessXPStyle.gameFont(size: 11))
                    .foregroundStyle(FitnessXPStyle.subdued)
                    .lineLimit(2)
            }

            Spacer(minLength: 0)
        }
        .padding(7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(
            WatchOSRSStyle.warmStone,
            border: WatchOSRSStyle.darkBronze,
            cornerRadius: 2,
            seed: seed
        )
        .accessibilityElement(children: .combine)
    }
}

private enum WatchPixelArt {
    static let scroll = [
        "...kkkkkk...", "..kttttttk..", ".kttttttttk.", ".ktkkkkkttk.",
        ".kttttttttk.", ".ktkkkkkttk.", ".kttttttttk.", ".ktkkkkkttk.",
        ".kttttttttk.", "..kttttttk..", "...kkkkkk...", "............"
    ]

    static let book = [
        "............", ".kkkkkkkkkk.", "kbbbbktttttk", "kbbbbktttttk",
        "kbbbbktttttk", "kbbbbktttttk", "kbbbbktttttk", "kbbbbktttttk",
        "kbbbbktttttk", ".kkkkkkkkkk.", ".....kk.....", "............"
    ]

    static let lock = [
        "............", "....kkkk....", "...kttttk...", "..ktt..ttk..",
        "..kt....tk..", ".kkkkkkkkkk.", ".kbbbbbbbbk.", ".kbbbybbbk.",
        ".kbbbybbbk.", ".kbbbbbbbbk.", ".kkkkkkkkkk.", "............"
    ]

    static let emptySlot = [
        "............", "............", "...kkkkkk...", "..kBBBBBBk..",
        "..kB....Bk..", "..kB.kk.Bk..", "..kB.kk.Bk..", "..kB....Bk..",
        "..kBBBBBBk..", "...kkkkkk...", "............", "............"
    ]

    static let weight = [
        "............", "............", ".kk......kk.", "kkkk....kkkk",
        ".kkk....kkk.", "..kkkkkkkk..", "..kttttttk..", "..kkkkkkkk..",
        ".kkk....kkk.", "kkkk....kkkk", ".kk......kk.", "............"
    ]

    static let spark = [
        ".....yy.....", ".....yy.....", "....yyyy....", "..yyyyyyyy..",
        "...yyyyyy...", "yyyyyyyyyyyy", "yyyyyyyyyyyy", "...yyyyyy...",
        "..yyyyyyyy..", "....yyyy....", ".....yy.....", ".....yy....."
    ]
}

private enum WatchOSRSStyle {
    static let panel = Color(red: 0.32, green: 0.25, blue: 0.16)
    static let warmStone = Color(red: 0.38, green: 0.30, blue: 0.20)
    static let selectedStone = Color(red: 0.48, green: 0.32, blue: 0.16)
    static let darkWell = Color(red: 0.10, green: 0.075, blue: 0.045)
    static let bronze = Color(red: 0.60, green: 0.43, blue: 0.22)
    static let bronzeHighlight = Color(red: 0.76, green: 0.59, blue: 0.33)
    static let darkBronze = Color(red: 0.16, green: 0.105, blue: 0.055)
}

#if canImport(PreviewsMacros)
    private enum WatchAdventureLogPreviewData {
        static let workingSet = WorkoutSetPayload(
            index: 0,
            type: "normal",
            weightKilograms: 100,
            repetitions: 8,
            distanceMetres: nil,
            durationSeconds: nil,
            rpe: 8,
            attributions: [
                WorkoutXPAttributionPayload(skill: .chest, xp: 190),
                WorkoutXPAttributionPayload(skill: .triceps, xp: 63),
                WorkoutXPAttributionPayload(skill: .shoulders, xp: 63)
            ],
            isScored: true,
            message: nil
        )

        static let secondSet = WorkoutSetPayload(
            index: 1,
            type: "normal",
            weightKilograms: 100,
            repetitions: 7,
            distanceMetres: nil,
            durationSeconds: nil,
            rpe: 9,
            attributions: [
                WorkoutXPAttributionPayload(skill: .chest, xp: 174),
                WorkoutXPAttributionPayload(skill: .triceps, xp: 58),
                WorkoutXPAttributionPayload(skill: .shoulders, xp: 58)
            ],
            isScored: true,
            message: nil
        )

        static let warmupSet = WorkoutSetPayload(
            index: 2,
            type: "warmup",
            weightKilograms: 60,
            repetitions: 10,
            distanceMetres: nil,
            durationSeconds: nil,
            rpe: nil,
            attributions: [],
            isScored: false,
            message: "Warm-up sets do not award XP."
        )

        static let benchPress = WorkoutExercisePayload(
            index: 0,
            title: "Barbell Bench Press",
            templateID: "preview-bench",
            sets: [workingSet, secondSet, warmupSet]
        )

        static let summary = WorkoutSummaryPayload(
            id: "preview-upper-body",
            title: "Upper Body",
            startedAt: Date(timeIntervalSince1970: 1_788_276_600),
            endedAt: Date(timeIntervalSince1970: 1_788_279_300),
            exerciseCount: 1,
            attributions: benchPress.attributions,
            detailsAvailable: true
        )
    }

    #Preview("Watch home") {
        NavigationStack {
            WatchHomeScreen(
                viewModel: .preview(),
                settings: .preview()
            )
        }
        .previewDevice(PreviewDevice(rawValue: "Apple Watch Series 10 (46mm)"))
    }

    #Preview("Apple Watch 46 mm") {
        NavigationStack {
            WatchSkillGridScreen(viewModel: .preview(), configurationVersion: 0)
        }
            .previewDevice(PreviewDevice(rawValue: "Apple Watch Series 10 (46mm)"))
    }

    #Preview("Skill detail") {
        NavigationStack {
            WatchSkillDetailScreen(snapshot: PreviewSkillState.skills[0])
        }
        .previewDevice(PreviewDevice(rawValue: "Apple Watch Series 10 (46mm)"))
    }

    #Preview("Inventory") {
        NavigationStack {
            WatchInventoryScreen()
        }
        .previewDevice(PreviewDevice(rawValue: "Apple Watch Series 10 (46mm)"))
    }

    #Preview("Quests") {
        NavigationStack {
            WatchQuestsScreen()
        }
        .previewDevice(PreviewDevice(rawValue: "Apple Watch Series 10 (46mm)"))
    }

    #Preview("Adventure Log") {
        NavigationStack {
            WatchDestinationScaffold(
                title: "ADVENTURE LOG",
                subtitle: "WORKOUT HISTORY",
                iconRows: WatchPixelArt.book,
                seed: 1_800
            ) {
                WatchWorkoutRow(workout: WatchAdventureLogPreviewData.summary)
            }
        }
        .previewDevice(PreviewDevice(rawValue: "Apple Watch Series 10 (46mm)"))
    }

    #Preview("Exercise XP") {
        NavigationStack {
            WatchExerciseDetailScreen(
                exercise: WatchAdventureLogPreviewData.benchPress
            )
        }
        .previewDevice(PreviewDevice(rawValue: "Apple Watch Series 10 (46mm)"))
    }

    #Preview("Set XP") {
        NavigationStack {
            WatchSetDetailScreen(
                set: WatchAdventureLogPreviewData.workingSet,
                exerciseTitle: "Barbell Bench Press"
            )
        }
        .previewDevice(PreviewDevice(rawValue: "Apple Watch Series 10 (46mm)"))
    }
#endif
