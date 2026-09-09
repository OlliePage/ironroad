import IronroadCore
import SwiftUI

private enum WatchConnectionStatus {
    case syncing
    case live
    case stale
    case partial
    case offline

    static func resolve(
        skillHasLoaded: Bool,
        skillIsLoading: Bool,
        skillHasError: Bool,
        workoutHasLoaded: Bool,
        workoutIsLoading: Bool,
        workoutHasError: Bool
    ) -> WatchConnectionStatus {
        let skillIsPending = !skillHasLoaded && !skillHasError
        let workoutIsPending = !workoutHasLoaded && !workoutHasError

        if (skillIsPending && (skillIsLoading || !workoutHasError))
            || (workoutIsPending && (workoutIsLoading || !skillHasError))
        {
            return .syncing
        }
        if skillHasLoaded && workoutHasLoaded {
            return skillHasError || workoutHasError ? .stale : .live
        }
        if skillHasLoaded || workoutHasLoaded {
            return .partial
        }
        return .offline
    }

    var label: String {
        switch self {
        case .syncing: "SYNC"
        case .live: "LIVE"
        case .stale: "STALE"
        case .partial: "PARTIAL"
        case .offline: "OFFLINE"
        }
    }

    var colour: Color {
        switch self {
        case .live: IronroadStyle.progress
        case .syncing, .stale: IronroadStyle.levelUp
        case .partial: IronroadStyle.lagging
        case .offline: IronroadStyle.decay
        }
    }
}

struct WatchProgressHomeScreen: View {
    @ObservedObject var viewModel: SkillGridViewModel
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var workoutStore: WatchWorkoutListViewModel
    var refreshOverride: (() async -> Void)? = nil

    var body: some View {
        ZStack {
            IronroadStyle.background.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 7) {
                    progressContent

                    WatchHomeSectionHeading(
                        title: "LATEST WORKOUT",
                        detail: "LOG"
                    )

                    latestWorkoutContent

                    Button("Refresh") { Task { await refresh() } }
                        .buttonStyle(WatchWorkoutButtonStyle())
                        .accessibilityIdentifier("watch.home.refresh")
                }
                .padding(.horizontal, 2)
                .padding(.bottom, 7)
            }
            .scrollIndicators(.hidden)
            .refreshable { await refresh() }
        }
        .navigationTitle("Home")
        .toolbar(.visible, for: .navigationBar)
        .containerBackground(IronroadStyle.background.gradient, for: .navigation)
    }

    @ViewBuilder
    private var progressContent: some View {
        if viewModel.hasLoadedOnce {
            WatchHomeHeadlinePanel(
                totalLevel: viewModel.totalLevel,
                fitnessLevel: viewModel.fitnessLevel,
                connectionLabel: connectionStatus.label,
                connectionColour: connectionStatus.colour
            )

            WatchHomeSectionHeading(
                title: hasRecentSkillProgress
                    ? "RECENT PROGRESS" : "STRONGEST SKILLS",
                detail: "CURRENT"
            )

            ForEach(highlightedSkills) { item in
                WatchHomeSkillProgressRow(item: item)
            }

            if let errorMessage = viewModel.errorMessage {
                WatchHomeErrorNotice(
                    source: "SKILLS",
                    message: errorMessage
                )
            }
        } else if viewModel.isLoading || viewModel.errorMessage == nil {
            WatchLoadingPanel(label: "CHECKING YOUR SKILLS...")
        } else {
            WatchLogMessagePanel(
                title: settings.configuration == nil
                    ? "CONNECT IRONROAD" : "SKILLS UNAVAILABLE",
                message: viewModel.errorMessage ?? "Skill data is unavailable.",
                iconRows: WatchPixelArt.lock,
                seed: 1_364
            )
        }
    }

    @ViewBuilder
    private var latestWorkoutContent: some View {
        if let latestWorkout {
            NavigationLink(value: WatchOutcomeDestination.workout(latestWorkout.id)) {
                WatchWorkoutRow(workout: latestWorkout)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("watch.home.latest-workout")

            if !visibleAttributions.isEmpty {
                WatchAttributionPanel(
                    attributions: visibleAttributions,
                    seed: WatchStableSeed.value(
                        for: latestWorkout.id,
                        base: 1_365
                    )
                )
            }

            if remainingAttributionCount > 0 {
                Text(
                    "+ \(remainingAttributionCount) MORE "
                        + "SKILL\(remainingAttributionCount == 1 ? "" : "S")"
                )
                .font(.system(size: 7, weight: .heavy))
                .tracking(0.45)
                .foregroundStyle(IronroadStyle.subdued)
            }

            if let errorMessage = workoutStore.errorMessage {
                WatchHomeErrorNotice(
                    source: "ADVENTURE LOG",
                    message: errorMessage
                )
            }
        } else if let errorMessage = workoutStore.errorMessage {
            WatchLogMessagePanel(
                title: settings.configuration == nil
                    ? "CONNECT IRONROAD" : "LOG UNAVAILABLE",
                message: errorMessage,
                iconRows: WatchPixelArt.lock,
                seed: 1_366
            )
        } else if workoutStore.isLoading || !workoutStore.hasLoadedOnce {
            WatchLoadingPanel(label: "CHECKING THE LOG...")
        } else {
            WatchLogMessagePanel(
                title: "NO ADVENTURES YET",
                message: "Finish a Hevy workout and its XP will appear here.",
                iconRows: WatchPixelArt.book,
                seed: 1_367
            )
        }
    }

    private var latestWorkout: WorkoutSummaryPayload? {
        workoutStore.workouts.max {
            if $0.endedAt != $1.endedAt { return $0.endedAt < $1.endedAt }
            return $0.id < $1.id
        }
    }

    private var visibleAttributions: [WorkoutXPAttributionPayload] {
        guard let latestWorkout else { return [] }
        return latestWorkout.attributions
            .filter { $0.xp > 0 }
            .sorted {
                if $0.xp != $1.xp { return $0.xp > $1.xp }
                return $0.displayName < $1.displayName
            }
            .prefix(3)
            .map { $0 }
    }

    private var remainingAttributionCount: Int {
        guard let latestWorkout else { return 0 }
        return max(
            0,
            latestWorkout.attributions.filter { $0.xp > 0 }.count
                - visibleAttributions.count
        )
    }

    private var hasRecentSkillProgress: Bool {
        latestWorkout?.attributions.contains {
            $0.xp > 0 && Skill(rawValue: $0.skill) != nil
        } ?? false
    }

    private var highlightedSkills: [WatchHomeSkillHighlight] {
        let snapshotsBySkill = Dictionary(
            uniqueKeysWithValues: viewModel.snapshots.map { ($0.skill, $0) }
        )
        let recentXP = (latestWorkout?.attributions ?? []).reduce(
            into: [Skill: Double]()
        ) { totals, attribution in
            guard attribution.xp > 0,
                  let skill = Skill(rawValue: attribution.skill)
            else { return }
            totals[skill, default: 0] += attribution.xp
        }

        var orderedSkills = recentXP.keys.sorted {
            if recentXP[$0, default: 0] != recentXP[$1, default: 0] {
                return recentXP[$0, default: 0] > recentXP[$1, default: 0]
            }
            return $0.displayName < $1.displayName
        }

        let strongest = viewModel.snapshots.sorted {
            if $0.level != $1.level { return $0.level > $1.level }
            if $0.progress != $1.progress { return $0.progress > $1.progress }
            return $0.skill.displayName < $1.skill.displayName
        }
        for snapshot in strongest where !orderedSkills.contains(snapshot.skill) {
            orderedSkills.append(snapshot.skill)
        }

        return orderedSkills.prefix(3).compactMap { skill in
            snapshotsBySkill[skill].map {
                WatchHomeSkillHighlight(
                    snapshot: $0,
                    recentXP: recentXP[skill]
                )
            }
        }
    }

    private var connectionStatus: WatchConnectionStatus {
        .resolve(
            skillHasLoaded: viewModel.hasLoadedOnce,
            skillIsLoading: viewModel.isLoading,
            skillHasError: viewModel.errorMessage != nil,
            workoutHasLoaded: workoutStore.hasLoadedOnce,
            workoutIsLoading: workoutStore.isLoading,
            workoutHasError: workoutStore.errorMessage != nil
        )
    }

    private func refresh() async {
        if let refreshOverride { await refreshOverride(); return }
        async let skills: Void = viewModel.refresh()
        async let workouts: Void = workoutStore.refresh()
        _ = await (skills, workouts)
    }
}

private struct WatchHomeSkillHighlight: Identifiable {
    let snapshot: SkillSnapshot
    let recentXP: Double?

    var id: Skill { snapshot.skill }
}

private struct WatchHomeHeadlinePanel: View {
    let totalLevel: Int
    let fitnessLevel: Int
    let connectionLabel: String
    let connectionColour: Color

    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 5) {
                Text("YOUR PROGRESS")
                    .font(.system(size: 7, weight: .heavy))
                    .tracking(0.8)
                    .foregroundStyle(IronroadStyle.header)

                Spacer(minLength: 2)

                HStack(spacing: 3) {
                    Circle()
                        .fill(connectionColour)
                        .frame(width: 6, height: 6)
                    Text(connectionLabel)
                        .font(.system(size: 7, weight: .heavy, design: .monospaced))
                        .foregroundStyle(IronroadStyle.cream)
                }
            }

            HStack(spacing: 0) {
                WatchHomeHeadlineValue(label: "TOTAL LEVEL", value: totalLevel)

                Rectangle()
                    .fill(WatchOSRSStyle.darkBronze)
                    .frame(width: 1, height: 34)

                WatchHomeHeadlineValue(label: "FITNESS", value: fitnessLevel)
            }
        }
        .padding(7)
        .stoneSurface(
            WatchOSRSStyle.panel,
            border: WatchOSRSStyle.darkBronze,
            cornerRadius: 3,
            seed: 1_350,
            shadow: true
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "Total level \(totalLevel), fitness level \(fitnessLevel), "
                + "connection \(connectionLabel.lowercased())"
        )
    }
}

private struct WatchHomeHeadlineValue: View {
    let label: String
    let value: Int

    var body: some View {
        VStack(spacing: 0) {
            Text(label)
                .font(.system(size: 6, weight: .heavy))
                .tracking(0.45)
                .foregroundStyle(IronroadStyle.header)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            Text(value, format: .number.grouping(.never))
                .font(IronroadStyle.gameFont(size: 25))
                .foregroundStyle(IronroadStyle.figure)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText())
                .shadow(color: .black, radius: 0, x: 1, y: 1)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct WatchHomeSectionHeading: View {
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(title)
                .font(IronroadStyle.gameFont(size: 12))
                .foregroundStyle(IronroadStyle.cream)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Spacer(minLength: 2)
            Text(detail)
                .font(.system(size: 6, weight: .heavy))
                .tracking(0.45)
                .foregroundStyle(IronroadStyle.subdued)
        }
        .padding(.horizontal, 2)
    }
}

private struct WatchHomeErrorNotice: View {
    let source: String
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(source) NOT CURRENT")
                .font(.system(size: 7, weight: .heavy))
                .tracking(0.45)
                .foregroundStyle(IronroadStyle.lagging)
            Text(message)
                .font(.system(size: 8, weight: .medium))
                .foregroundStyle(IronroadStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(
            WatchOSRSStyle.darkWell,
            border: WatchOSRSStyle.darkBronze,
            cornerRadius: 3,
            seed: WatchStableSeed.value(for: source, base: 1_368)
        )
        .accessibilityElement(children: .combine)
    }
}

private struct WatchHomeSkillProgressRow: View {
    let item: WatchHomeSkillHighlight

    var body: some View {
        HStack(spacing: 6) {
            SkillIcon(skill: item.snapshot.skill)
                .frame(width: 37, height: 37)

            VStack(alignment: .leading, spacing: 1) {
                Text(item.snapshot.skill.displayName.uppercased())
                    .font(IronroadStyle.gameFont(size: 12))
                    .foregroundStyle(IronroadStyle.figure)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                Text(progressDetail)
                    .font(.system(size: 7, weight: .heavy))
                    .foregroundStyle(
                        item.recentXP == nil
                            ? IronroadStyle.muted : IronroadStyle.progress
                    )
                    .lineLimit(1)

                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(.black.opacity(0.48))
                        Rectangle()
                            .fill(IronroadStyle.progress)
                            .frame(width: proxy.size.width * item.snapshot.progress)
                    }
                }
                .frame(height: 3)
            }

            Spacer(minLength: 2)

            VStack(spacing: -2) {
                Text("LVL")
                    .font(.system(size: 6, weight: .heavy))
                    .tracking(0.35)
                    .foregroundStyle(IronroadStyle.header)
                Text(item.snapshot.level, format: .number.grouping(.never))
                    .font(IronroadStyle.gameFont(size: 21))
                    .foregroundStyle(IronroadStyle.cream)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, minHeight: 49, alignment: .leading)
        .skillTileSurface(
            colour: IronroadStyle.skillStone,
            seed: item.snapshot.skill.designSeed &+ 1_350,
            cornerCut: 5
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var progressDetail: String {
        if let recentXP = item.recentXP {
            return "+\(WatchXPFormat.text(recentXP)) XP LATEST"
        }
        return "\(Int(item.snapshot.progress * 100))% TO NEXT"
    }

    private var accessibilityText: String {
        var text = "\(item.snapshot.skill.displayName), level \(item.snapshot.level)"
        if let recentXP = item.recentXP {
            text += ", gained \(WatchXPFormat.text(recentXP)) XP in the latest workout"
        }
        return text
    }
}

struct WatchSkillGridScreen: View {
    @ObservedObject var viewModel: SkillGridViewModel
    let configurationVersion: Int
    var refresh: (() async -> Void)? = nil
    @Environment(\.scenePhase) private var scenePhase

    private let columns = [
        GridItem(.flexible(), spacing: 5),
        GridItem(.flexible(), spacing: 5)
    ]

    var body: some View {
        ZStack {
            IronroadStyle.background.ignoresSafeArea()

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
                            .accessibilityHint(
                                "Opens \(snapshot.skill.displayName) progress and XP ledger"
                            )
                            .accessibilityIdentifier(
                                "watch.skills.\(snapshot.skill.rawValue)"
                            )
                        }
                    }
                    .padding(4)
                    .background(IronroadStyle.skillCanvas)

                    statusLine
                }
                .padding(.horizontal, 2)
            }
            .scrollIndicators(.hidden)
            .refreshable { if let refresh { await refresh() } else { await viewModel.refresh() } }
        }
        .preferredColorScheme(.dark)
        .navigationTitle("Skills")
        .containerBackground(IronroadStyle.background.gradient, for: .navigation)
        .task(id: configurationVersion) { if refresh == nil { await viewModel.refresh() } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, refresh == nil {
                Task { await viewModel.refresh() }
            }
        }
        .accessibilityIdentifier("watch.skills.screen")
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 5) {
            VStack(alignment: .leading, spacing: -2) {
                Text("TOTAL LEVEL")
                    .font(.system(size: 7, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(IronroadStyle.header)
                Text(viewModel.totalLevel, format: .number.grouping(.never))
                    .font(IronroadStyle.gameFont(size: 28))
                    .foregroundStyle(IronroadStyle.cream)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
            }

            Spacer(minLength: 0)

            VStack(alignment: .trailing, spacing: -1) {
                Text("FITNESS")
                    .font(.system(size: 7, weight: .bold))
                    .tracking(0.5)
                    .foregroundStyle(IronroadStyle.header)
                Text(viewModel.fitnessLevel, format: .number)
                    .font(IronroadStyle.gameFont(size: 22))
                    .foregroundStyle(IronroadStyle.figure)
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
        .accessibilityLabel(
            "Total level \(viewModel.totalLevel), fitness level \(viewModel.fitnessLevel)"
        )
        .accessibilityIdentifier("watch.skills.summary")
    }

    private var statusLine: some View {
        Group {
            if let errorMessage = viewModel.errorMessage {
                Text((errorMessage == SkillsAPIError.notConfigured.errorDescription
                    ? "Connect this Watch in Connection settings." : errorMessage).uppercased())
            } else if viewModel.isLoading && !viewModel.hasLoadedOnce {
                Text("LOADING...")
            } else if !viewModel.hasLoadedOnce {
                Text("NOT CONNECTED")
            }
            if let date = viewModel.lastSuccessfulUpdate {
                Text("Saved \(date.formatted(date: .abbreviated, time: .shortened))")
            }
        }
        .font(IronroadStyle.gameFont(size: 11))
        .foregroundStyle(IronroadStyle.subdued)
        .multilineTextAlignment(.center)
        .padding(.vertical, 3)
    }
}

private struct WatchSkillDetailScreen: View {
    let snapshot: SkillSnapshot

    var body: some View {
        ZStack {
            IronroadStyle.background.ignoresSafeArea()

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
        .containerBackground(IronroadStyle.background.gradient, for: .navigation)
        .accessibilityIdentifier(
            "watch.skill.\(snapshot.skill.rawValue).detail"
        )
    }

    private var hero: some View {
        HStack(spacing: 6) {
            SkillIcon(skill: snapshot.skill)
                .frame(width: 70, height: 70)

            VStack(alignment: .leading, spacing: 0) {
                Text(snapshot.skill.displayName.uppercased())
                    .font(IronroadStyle.gameFont(size: 15))
                    .foregroundStyle(IronroadStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)

                Text(snapshot.isAtMaximumLevel ? "MASTERED" : "LEVEL")
                    .font(.system(size: 7, weight: .heavy))
                    .tracking(0.5)
                    .foregroundStyle(IronroadStyle.header)

                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(snapshot.level, format: .number.grouping(.never))
                    Text("/")
                        .foregroundStyle(IronroadStyle.muted)
                    Text(LevelCurve.maximumLevel, format: .number.grouping(.never))
                }
                .font(IronroadStyle.gameFont(size: 24))
                .foregroundStyle(IronroadStyle.figure)
                .shadow(color: .black, radius: 0, x: 1, y: 1)
            }

            Spacer(minLength: 0)
        }
        .padding(7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .skillTileSurface(
            colour: IronroadStyle.skillStone,
            seed: snapshot.skill.designSeed &+ 2_500,
            cornerCut: 6
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(snapshot.skill.displayName), level \(snapshot.level) of \(LevelCurve.maximumLevel)"
        )
        .accessibilityIdentifier(
            "watch.skill.\(snapshot.skill.rawValue).hero"
        )
    }

    private var progressPanel: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(snapshot.isAtMaximumLevel ? "MAX LEVEL" : "TO LEVEL \(snapshot.level + 1)")
                    .font(IronroadStyle.gameFont(size: 11))
                    .foregroundStyle(
                        snapshot.isAtMaximumLevel
                            ? IronroadStyle.levelUp
                            : IronroadStyle.cream
                    )

                Spacer(minLength: 3)

                Text(progressText)
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .foregroundStyle(IronroadStyle.muted)
            }

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Rectangle().fill(.black.opacity(0.55))
                    Rectangle()
                        .fill(
                            snapshot.isAtMaximumLevel
                                ? IronroadStyle.levelUp
                                : IronroadStyle.progress
                        )
                        .frame(width: proxy.size.width * clampedProgress)
                }
            }
            .frame(height: 5)

            WatchSkillValueRow(
                label: "TOTAL XP",
                value: WatchSkillXPFormat.text(snapshot.totalXP),
                colour: IronroadStyle.figure
            )

            if snapshot.isAtMaximumLevel {
                Text("XP STILL ACCUMULATES")
                    .font(.system(size: 7, weight: .heavy))
                    .tracking(0.35)
                    .foregroundStyle(IronroadStyle.muted)
            } else {
                WatchSkillValueRow(
                    label: "NEXT LEVEL",
                    value: WatchSkillXPFormat.text(nextLevelXP),
                    colour: IronroadStyle.cream
                )
                WatchSkillValueRow(
                    label: "REMAINING",
                    value: snapshot.xpToNextLevel.map {
                        WatchSkillXPFormat.text($0)
                    } ?? "—",
                    colour: IronroadStyle.progress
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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(snapshot.skill.displayName) level progress")
        .accessibilityValue(progressAccessibilityValue)
        .accessibilityIdentifier(
            "watch.skill.\(snapshot.skill.rawValue).progress"
        )
    }

    private var ledgerPanel: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("XP LEDGER")
                .font(IronroadStyle.gameFont(size: 12))
                .foregroundStyle(IronroadStyle.cream)

            WatchSkillValueRow(
                label: "EARNED",
                value: WatchSkillXPFormat.text(snapshot.earnedXP),
                colour: IronroadStyle.progress
            )
            WatchSkillValueRow(
                label: "GRANTED",
                value: WatchSkillXPFormat.text(snapshot.grantedXP),
                colour: IronroadStyle.levelUp
            )
        }
        .padding(7)
        .stoneSurface(
            WatchOSRSStyle.warmStone,
            border: WatchOSRSStyle.darkBronze,
            cornerRadius: 3,
            seed: snapshot.skill.designSeed &+ 2_700
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(snapshot.skill.displayName) XP ledger")
        .accessibilityValue(
            "\(WatchSkillXPFormat.text(snapshot.earnedXP)) earned XP, "
                + "\(WatchSkillXPFormat.text(snapshot.grantedXP)) granted XP, "
                + "\(WatchSkillXPFormat.text(snapshot.totalXP)) total XP"
        )
        .accessibilityIdentifier(
            "watch.skill.\(snapshot.skill.rawValue).xp-ledger"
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

    private var progressAccessibilityValue: String {
        snapshot.isAtMaximumLevel
            ? "Maximum level reached, \(WatchSkillXPFormat.text(snapshot.totalXP)) total XP"
            : "\(progressText) to level \(snapshot.level + 1), "
                + "\(WatchSkillXPFormat.text(snapshot.xpToNextLevel ?? 0)) XP remaining"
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
                .foregroundStyle(IronroadStyle.header)

            Spacer(minLength: 3)

            Text(value)
                .font(IronroadStyle.gameFont(size: 12))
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
        return IronroadStyle.skillStone
    }

    private var progressColour: Color {
        if snapshot.isDecaying { return IronroadStyle.decay }
        return IronroadStyle.progress
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topTrailing) {
                SkillIcon(skill: snapshot.skill)
                    .frame(width: 56, height: 56)
                    .frame(maxWidth: .infinity, alignment: .leading)

                StackedLevel(current: snapshot.displayedCurrentLevel, base: snapshot.level, size: 17)
                    .frame(width: 34, height: 29)
            }
            .frame(height: 56)

            Spacer(minLength: 1)

            HStack(spacing: 2) {
                Text(snapshot.skill.displayName.uppercased())
                    .font(IronroadStyle.gameFont(size: 8))
                    .tracking(0.05)
                    .foregroundStyle(IronroadStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
                    .lineLimit(1)
                    .minimumScaleFactor(0.52)

                Spacer(minLength: 0)

                if let days = snapshot.decayDaysRemaining {
                    Text("v\(days)d")
                        .font(IronroadStyle.gameFont(size: 9))
                        .foregroundStyle(IronroadStyle.decayText)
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

struct WatchQuestsScreen: View {
    var body: some View {
        WatchDestinationScaffold(
            title: ShellDestination.quests.title.uppercased(),
            subtitle: "LOCKED FOR NOW",
            iconRows: WatchPixelArt.scroll,
            seed: 1_700,
            usesWorkoutStyle: true,
            headerAssetName: ShellDestination.quests.navigationAssetName
        ) {
            WatchWorkoutPanel(title: "QUESTS", seed: 1_710) {
                Text("Quest mechanics are not live yet. Future quest progress will use your stored workouts.")
            }
            .accessibilityIdentifier("watch.quests.availability")
        }
        .navigationTitle(ShellDestination.quests.title)
        .toolbar(.visible, for: .navigationBar)
    }
}

struct WatchSettingsScreen: View {
    let connectionLabel: String
    let connectionColour: Color
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var notifications: WatchNotificationCoordinator

    var body: some View {
        WatchDestinationScaffold(
            title: "SETTINGS",
            subtitle: "CONNECTION & ALERTS",
            iconRows: InterfacePixelArt.gear,
            seed: 1_780,
            usesWorkoutStyle: true,
            headerAssetName: ShellDestination.settings.navigationAssetName
        ) {
            HStack(spacing: 7) {
                Circle()
                    .fill(connectionColour)
                    .frame(width: 9, height: 9)
                    .shadow(color: connectionColour.opacity(0.65), radius: 3)

                VStack(alignment: .leading, spacing: 0) {
                    Text(connectionLabel)
                        .font(IronroadStyle.gameFont(size: 14))
                        .foregroundStyle(IronroadStyle.cream)
                    Text("SKILL DATA")
                        .font(.system(size: 7, weight: .heavy))
                        .tracking(0.55)
                        .foregroundStyle(IronroadStyle.header)
                }

                Spacer(minLength: 0)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .stoneSurface(
                WatchOSRSStyle.darkWell,
                border: WatchOSRSStyle.darkBronze,
                cornerRadius: 3,
                seed: 1_781
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Skill data connection \(connectionLabel.lowercased())")

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("NOTIFICATIONS")
                        .font(IronroadStyle.gameFont(size: 13))
                        .foregroundStyle(IronroadStyle.cream)
                    Spacer(minLength: 2)
                    Text(notifications.authorizationState.displayName.uppercased())
                        .font(.system(size: 7, weight: .heavy))
                        .foregroundStyle(notificationColour)
                }

                Text(notifications.registrationState.displayName)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(IronroadStyle.muted)

                if notifications.authorizationState == .notDetermined {
                    Text(
                        "Enable alerts after server-scored workouts. Ironroad asks only when you tap."
                    )
                    .font(.system(size: 9))
                    .foregroundStyle(IronroadStyle.muted)

                    Button("Enable alerts") {
                        Task {
                            await notifications.requestPermissionFromUser()
                        }
                    }
                    .tint(IronroadStyle.phoneBronze)
                    .accessibilityIdentifier("watch.settings.notifications.enable")
                } else if notifications.authorizationState == .denied {
                    Text("Alerts are disabled in system notification settings.")
                        .font(.system(size: 9))
                        .foregroundStyle(IronroadStyle.decayText)
                } else if notifications.authorizationState == .provisional
                            || notifications.authorizationState == .ephemeral {
                    Text("Apple is delivering these alerts quietly or temporarily.")
                        .font(.system(size: 9))
                        .foregroundStyle(IronroadStyle.levelUp)
                }

                if notifications.registrationState == .retryRequired
                    || notifications.registrationState == .missingConfiguration {
                    Button("Retry registration") {
                        Task { await notifications.retryRegistration() }
                    }
                    .accessibilityIdentifier("watch.settings.notifications.retry")
                }

                if let message = notifications.statusMessage {
                    Text(message)
                        .font(.system(size: 8))
                        .foregroundStyle(IronroadStyle.muted)
                }
            }
            .padding(8)
            .stoneSurface(
                WatchOSRSStyle.darkWell,
                border: WatchOSRSStyle.darkBronze,
                cornerRadius: 3,
                seed: 1_783
            )

            NavigationLink {
                WatchConnectionScreen(settings: settings)
            } label: {
                WatchWorkoutNavigationLabel(assetName: "NavSettings", title: "IPHONE SETTINGS") {
                    Text(settings.watchConnectionSource == .local
                         ? "Using saved settings while waiting for iPhone."
                         : "Connection updates automatically.")
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("watch.settings.connection")
            Text("Change your connection in Ironroad Settings on iPhone. Your Watch updates automatically.")
                .font(.footnote)
                .foregroundStyle(WatchWorkoutStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .navigationTitle("Settings")
        .task {
            await notifications.refreshAuthorizationAndRegistration()
        }
    }

    private var notificationColour: Color {
        switch notifications.authorizationState {
        case .authorized: IronroadStyle.progress
        case .provisional, .ephemeral: IronroadStyle.levelUp
        case .notDetermined: IronroadStyle.muted
        case .denied: IronroadStyle.decayText
        }
    }
}

private struct WatchAdventureLogScreen: View {
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var viewModel: WatchWorkoutListViewModel
    var refreshOverride: (() async -> Void)? = nil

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
        .refreshable {
            if let refreshOverride { await refreshOverride() }
            else { await viewModel.refresh() }
        }
    }

    @ViewBuilder
    private var adventureLogContent: some View {
        if (viewModel.isLoading || !viewModel.hasLoadedOnce)
            && viewModel.workouts.isEmpty
            && viewModel.errorMessage == nil
        {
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
                    .font(IronroadStyle.gameFont(size: 10))
                    .foregroundStyle(IronroadStyle.decayText)
                    .multilineTextAlignment(.center)
            }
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
                    .font(IronroadStyle.gameFont(size: 13))
                    .fontWeight(.bold)
                    .foregroundStyle(IronroadStyle.figure)
                    .lineLimit(1)

                Text(metadata)
                    .font(.system(size: 7, weight: .bold))
                    .tracking(0.35)
                    .foregroundStyle(IronroadStyle.header)
                    .lineLimit(1)

                if !workout.detailsAvailable {
                    Text("SUMMARY ONLY")
                        .font(.system(size: 6, weight: .heavy))
                        .tracking(0.35)
                        .foregroundStyle(IronroadStyle.lagging)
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

struct WatchWorkoutDetailScreen: View {
    let summary: WorkoutSummaryPayload?
    @ObservedObject var settings: ConnectionSettings
    @StateObject private var viewModel: WatchWorkoutDetailViewModel
    private let readScope: String
    var resultID: String? = nil
    var onResult: (String) -> Void = { _ in }

    init(summary: WorkoutSummaryPayload, settings: ConnectionSettings) {
        self.summary = summary
        self.settings = settings
        readScope = ReadRequestIdentity.current(settings).scope
        _viewModel = StateObject(
            wrappedValue: WatchWorkoutDetailViewModel(
                workoutID: summary.id,
                settings: settings
            )
        )
    }

    init(workoutID: String, settings: ConnectionSettings, resultID: String? = nil,
         onResult: @escaping (String) -> Void = { _ in }) {
        summary = nil
        self.settings = settings
        self.resultID = resultID
        self.onResult = onResult
        readScope = ReadRequestIdentity.current(settings).scope
        _viewModel = StateObject(wrappedValue: WatchWorkoutDetailViewModel(workoutID: workoutID, settings: settings))
    }

    var body: some View {
        ZStack {
            IronroadStyle.background.ignoresSafeArea()

            if readScope == ReadRequestIdentity.current(settings).scope {
            ScrollView {
                VStack(spacing: 6) {
                    if let title = viewModel.detail?.title ?? summary?.title {
                    WatchWorkoutDetailHeader(
                        title: title,
                        metadata: workoutMetadata,
                        xpText: WatchXPFormat.text(viewModel.detail?.totalXP ?? summary?.totalXP ?? 0)
                    )
                    }

                    detailContent
                    if let resultID {
                        Button("View result") {
                            guard readScope == ReadRequestIdentity.current(settings).scope else { return }
                            onResult(resultID)
                        }
                        .accessibilityIdentifier("watch.workout.view-result")
                    }
                    if let date = viewModel.lastSuccessfulUpdate {
                        Text("Saved \(date.formatted(date: .abbreviated, time: .shortened))").font(.footnote)
                    }
                    if let error = viewModel.cacheError { Text(error).font(.footnote) }
                }
                .padding(.horizontal, 2)
                .padding(.bottom, 6)
            }
            .scrollIndicators(.hidden)
            } else {
                Text("Connection changed. Return to Workouts.")
                    .font(.footnote)
            }
        }
        .navigationTitle("Workout")
        .containerBackground(IronroadStyle.background.gradient, for: .navigation)
        .task(id: settings.configurationVersion) {
            guard readScope == ReadRequestIdentity.current(settings).scope else { return }
            await viewModel.refresh()
        }
        .refreshable {
            guard readScope == ReadRequestIdentity.current(settings).scope else { return }
            await viewModel.refresh()
        }
        .onDisappear { viewModel.cancelRefresh() }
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
        guard let endedAt = viewModel.detail?.endedAt ?? summary?.endedAt else { return "" }
        let startedAt = viewModel.detail?.startedAt ?? summary?.startedAt
        let date = endedAt.formatted(
            .dateTime.day().month(.abbreviated).hour().minute()
        ).uppercased()
        guard let startedAt else { return date }
        let minutes = max(0, Int(endedAt.timeIntervalSince(startedAt) / 60))
        return "\(date) | \(minutes) MIN"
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
                    .font(IronroadStyle.gameFont(size: 12))
                    .fontWeight(.bold)
                    .foregroundStyle(IronroadStyle.figure)
                    .lineLimit(2)

                Text("\(exercise.sets.count) \(exercise.sets.count == 1 ? "SET" : "SETS")")
                    .font(.system(size: 7, weight: .bold))
                    .tracking(0.4)
                    .foregroundStyle(IronroadStyle.header)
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
            IronroadStyle.background.ignoresSafeArea()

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
        .containerBackground(IronroadStyle.background.gradient, for: .navigation)
    }
}

private struct WatchSetRow: View {
    let set: WorkoutSetPayload

    var body: some View {
        HStack(spacing: 7) {
            Text(set.index + 1, format: .number)
                .font(IronroadStyle.gameFont(size: 22))
                .foregroundStyle(set.isScored ? IronroadStyle.figure : IronroadStyle.subdued)
                .frame(width: 25, height: 25)
                .background(IronroadStyle.inset)
                .overlay { Rectangle().stroke(.black, lineWidth: 1) }

            VStack(alignment: .leading, spacing: 1) {
                Text(WatchSetFormat.primaryMetric(set))
                    .font(IronroadStyle.gameFont(size: 12))
                    .fontWeight(.bold)
                    .foregroundStyle(IronroadStyle.cream)
                    .lineLimit(1)

                Text(set.type.uppercased())
                    .font(.system(size: 7, weight: .bold))
                    .tracking(0.35)
                    .foregroundStyle(IronroadStyle.header)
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
            IronroadStyle.background.ignoresSafeArea()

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
        .containerBackground(IronroadStyle.background.gradient, for: .navigation)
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
                .foregroundStyle(IronroadStyle.header)
            Spacer(minLength: 4)
            Text(value)
                .font(IronroadStyle.gameFont(size: 13))
                .foregroundStyle(IronroadStyle.cream)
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
                    .foregroundStyle(IronroadStyle.header)
                Text(title.uppercased())
                    .font(IronroadStyle.gameFont(size: 14))
                    .fontWeight(.bold)
                    .foregroundStyle(IronroadStyle.figure)
                    .lineLimit(2)
                Text(metadata)
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(IronroadStyle.muted)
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
                .font(IronroadStyle.gameFont(size: prominent ? 19 : 15))
                .foregroundStyle(isScored ? IronroadStyle.figure : IronroadStyle.subdued)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            Text("XP")
                .font(.system(size: 6, weight: .heavy))
                .tracking(0.45)
                .foregroundStyle(IronroadStyle.header)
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
                    .foregroundStyle(IronroadStyle.header)
                Spacer()
            }

            if attributions.isEmpty {
                Text("NO SKILL XP")
                    .font(IronroadStyle.gameFont(size: 11))
                    .foregroundStyle(IronroadStyle.subdued)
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
                            .foregroundStyle(IronroadStyle.cream)
                            .lineLimit(1)

                        Spacer(minLength: 2)

                        Text("+\(WatchXPFormat.text(attribution.xp))")
                            .font(IronroadStyle.gameFont(size: 13))
                            .foregroundStyle(IronroadStyle.figure)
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
                .tint(IronroadStyle.figure)
            Text(label)
                .font(IronroadStyle.gameFont(size: 11))
                .foregroundStyle(IronroadStyle.subdued)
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
                .font(IronroadStyle.gameFont(size: 13))
                .fontWeight(.bold)
                .foregroundStyle(IronroadStyle.figure)
            Text(message)
                .font(IronroadStyle.gameFont(size: 11))
                .foregroundStyle(IronroadStyle.muted)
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

enum WatchAdventureLogError {
    static func message(for error: Error) -> String {
        (error as? SkillsAPIError)?.errorDescription
            ?? error.localizedDescription
    }
}

struct WatchDestinationScaffold<Content: View>: View {
    let title: String
    let subtitle: String
    let iconRows: [String]
    let seed: UInt64
    let usesNativeList: Bool
    let usesWorkoutStyle: Bool
    let headerAssetName: String?
    let showsHeader: Bool
    let content: Content
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(
        title: String,
        subtitle: String,
        iconRows: [String],
        seed: UInt64,
        usesNativeList: Bool = false,
        usesWorkoutStyle: Bool = false,
        headerAssetName: String? = nil,
        showsHeader: Bool = true,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.iconRows = iconRows
        self.seed = seed
        self.usesNativeList = usesNativeList
        self.usesWorkoutStyle = usesWorkoutStyle
        self.headerAssetName = headerAssetName
        self.showsHeader = showsHeader
        self.content = content()
    }

    var body: some View {
        ZStack {
            background.ignoresSafeArea()

            if usesNativeList {
                // Keep Watch's native pull-to-refresh behavior on the new
                // workout lists, with the same header and stone content.
                List {
                    if showsHeader {
                        header
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 3, leading: 2, bottom: 3, trailing: 2))
                    }
                    content
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 3, leading: 2, bottom: 3, trailing: 2))
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            } else {
                ScrollView {
                    VStack(spacing: 7) {
                        if showsHeader { header }
                        content
                    }
                    .padding(.horizontal, 2)
                    .padding(.bottom, 6)
                }
                .scrollIndicators(.hidden)
            }
        }
        .containerBackground(background.gradient, for: .navigation)
    }

    private var background: Color {
        usesWorkoutStyle ? WatchWorkoutStyle.background : IronroadStyle.background
    }

    @ViewBuilder
    private var header: some View {
        if usesWorkoutStyle { workoutHeader } else { stoneHeader }
    }

    private var workoutHeader: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 7))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 9))
        return layout {
            if let headerAssetName {
                Image(headerAssetName)
                    .resizable()
                    .renderingMode(.original)
                    .interpolation(.none)
                    .antialiased(false)
                    .scaledToFit()
                    .frame(width: 36, height: 36)
                    .accessibilityHidden(true)
            } else {
                PixelIcon(rows: iconRows)
                    .frame(width: 30, height: 30)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(IronroadStyle.gameFont(size: 17))
                    .foregroundStyle(WatchWorkoutStyle.gold)
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(WatchWorkoutStyle.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(8)
        .stoneSurface(WatchWorkoutStyle.panel, border: WatchWorkoutStyle.bronze.opacity(0.65),
                      cornerRadius: 8, seed: seed)
    }

    private var stoneHeader: some View {
        HStack(spacing: 7) {
            PixelIcon(rows: iconRows)
                .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: -1) {
                Text(title)
                    .font(IronroadStyle.gameFont(size: 13))
                    .fontWeight(.bold)
                    .tracking(0.65)
                    .foregroundStyle(IronroadStyle.figure)
                Text(subtitle)
                    .font(IronroadStyle.gameFont(size: 11))
                    .foregroundStyle(IronroadStyle.header)
            }
            Spacer(minLength: 0)
        }
        .padding(7)
        .stoneSurface(WatchOSRSStyle.panel, border: WatchOSRSStyle.darkBronze,
                      cornerRadius: 2, seed: seed, shadow: true)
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
                    .font(IronroadStyle.gameFont(size: 12))
                    .fontWeight(.bold)
                    .tracking(0.45)
                    .foregroundStyle(IronroadStyle.figure)
                Text(message)
                    .font(IronroadStyle.gameFont(size: 11))
                    .foregroundStyle(IronroadStyle.subdued)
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

enum WatchPixelArt {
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

enum WatchOSRSStyle {
    static let panel = Color(red: 0.32, green: 0.25, blue: 0.16)
    static let warmStone = Color(red: 0.38, green: 0.30, blue: 0.20)
    static let darkWell = Color(red: 0.10, green: 0.075, blue: 0.045)
    static let statusWell = Color(red: 0.075, green: 0.065, blue: 0.045)
    static let destination = Color(red: 0.075, green: 0.065, blue: 0.045)
    static let medallion = Color(red: 0.085, green: 0.078, blue: 0.060)
    static let medallionHighlight = Color(red: 0.18, green: 0.16, blue: 0.12)
    static let backdropGlow = Color(red: 0.12, green: 0.105, blue: 0.065)
    static let bronze = Color(red: 0.60, green: 0.43, blue: 0.22)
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
            WatchInventoryScreen(model: .init(settings: .preview()), refresh: {})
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
