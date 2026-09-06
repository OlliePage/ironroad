import IronroadCore
import SwiftUI

private struct PhoneHomeOutcomeCallout: View {
    let count: Int
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 11) {
                Image("NavLog")
                    .resizable()
                    .interpolation(.none)
                    .scaledToFit()
                    .frame(width: 40, height: 40)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("WORKOUT OUTCOMES")
                        .font(IronroadStyle.gameFont(size: 19))
                        .foregroundStyle(IronroadStyle.figure)
                    Text("\(count) unseen \(count == 1 ? "result" : "results")")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(IronroadStyle.cream)
                }
                Spacer()
                PhoneOutcomeCountBadge(count: count)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .black))
                    .foregroundStyle(IronroadStyle.header)
            }
            .padding(11)
            .stoneSurface(
                IronroadStyle.phoneRail,
                border: IronroadStyle.phoneBronze,
                cornerRadius: 5,
                seed: 4_050,
                shadow: true
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(count) unseen workout outcomes")
        .accessibilityHint("Opens workout outcome inbox")
        .accessibilityIdentifier("phone.home.outcomes")
    }
}

/// The phone's read-only landing page.
///
/// It deliberately presents only facts the server already knows: current
/// headline levels and workouts scored from Hevy webhooks. There are no
/// invented streaks, goals, avatars or client-side workout imports here.
struct PhoneHomeScreen: View {
    @ObservedObject var viewModel: SkillGridViewModel
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var energyStore: RecoveryEnergyStore
    let unseenOutcomeCount: Int
    let openOutcomeInbox: () -> Void
    @StateObject private var workoutStore: PhoneHomeWorkoutStore
    @Environment(\.scenePhase) private var scenePhase

    init(
        viewModel: SkillGridViewModel,
        settings: ConnectionSettings,
        energyStore: RecoveryEnergyStore,
        unseenOutcomeCount: Int,
        openOutcomeInbox: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.settings = settings
        self.energyStore = energyStore
        self.unseenOutcomeCount = unseenOutcomeCount
        self.openOutcomeInbox = openOutcomeInbox
        _workoutStore = StateObject(
            wrappedValue: PhoneHomeWorkoutStore(settings: settings)
        )
    }

    var body: some View {
        ZStack {
            IronroadStyle.background.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if unseenOutcomeCount > 0 {
                        PhoneHomeOutcomeCallout(
                            count: unseenOutcomeCount,
                            open: openOutcomeInbox
                        )
                    }
                    headlinePanel
                    PhoneEnergyCard(store: energyStore)
                    progressPanel
                    latestWorkoutPanel

                    if let message = secondaryErrorMessage {
                        PhoneHomeNotice(message: message)
                    }
                }
                .frame(maxWidth: 520)
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 30)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .refreshable { await refresh() }
        }
        .preferredColorScheme(.dark)
        .task(id: settings.configurationVersion) {
            await refresh()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await refresh() }
        }
        .onChange(of: energyStore.xpFinalizationRevision) { _, _ in
            // The initial home refresh and the two-phase XP finalization run
            // concurrently. Pull the stored workout outcome as soon as the
            // latter commits so the reward/reduction is visible immediately.
            Task { await workoutStore.refresh() }
        }
        .accessibilityIdentifier("phone.home.screen")
    }

    private var headlinePanel: some View {
        VStack(spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                Text("YOUR PROGRESS")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(1.3)
                    .foregroundStyle(IronroadStyle.header)
                Spacer(minLength: 4)
                PhoneHomeConnectionBadge(state: connectionState)
            }
            .padding(.horizontal, 12)

            HStack(spacing: 0) {
                PhoneHomeHeadlineNumber(
                    label: "TOTAL LEVEL",
                    value: viewModel.totalLevel,
                    accessibilityLabel: "Total level"
                )

                Rectangle()
                    .fill(IronroadStyle.phoneBevelDark)
                    .frame(width: 1, height: 54)
                    .overlay {
                        Rectangle()
                            .fill(IronroadStyle.phoneBevelLight.opacity(0.28))
                            .frame(width: 1)
                            .offset(x: 1)
                    }

                PhoneHomeHeadlineNumber(
                    label: "FITNESS",
                    value: viewModel.fitnessLevel,
                    accessibilityLabel: "Fitness level"
                )
            }
        }
        .padding(.top, 9)
        .padding(.bottom, 12)
        .stoneSurface(
            IronroadStyle.phoneRail,
            border: IronroadStyle.phoneBevelDark,
            cornerRadius: 3,
            seed: 4_100,
            shadow: true
        )
    }

    private var progressPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            PhoneHomeSectionHeading(
                title: latestWorkout == nil ? "STRONGEST SKILLS" : "RECENT PROGRESS",
                detail: "CURRENT LEVELS"
            )

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3),
                spacing: 6
            ) {
                ForEach(highlightedSkills) { item in
                    PhoneHomeSkillPreview(item: item)
                }
            }
        }
    }

    @ViewBuilder
    private var latestWorkoutPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            PhoneHomeSectionHeading(
                title: "LATEST WORKOUT",
                detail: workoutStore.isLoading && !workoutStore.hasContent
                    ? "SYNCING" : "ADVENTURE LOG"
            )

            if let latestWorkout {
                PhoneHomeLatestWorkoutCard(workout: latestWorkout)
            } else if workoutStore.isLoading {
                PhoneHomeStatePanel(
                    title: "CHECKING THE LOG...",
                    message: "Waiting for the latest scored workout.",
                    showsProgress: true
                )
            } else if let errorMessage = workoutStore.errorMessage {
                PhoneHomeStatePanel(
                    title: settings.configuration == nil
                        ? "CONNECT IRONROAD" : "LOG UNAVAILABLE",
                    message: errorMessage,
                    showsProgress: false
                )
            } else {
                PhoneHomeStatePanel(
                    title: "NO ADVENTURES YET",
                    message: "Finish a Hevy workout. Its webhook-scored XP will appear here.",
                    showsProgress: false
                )
            }
        }
    }

    private var latestWorkout: WorkoutSummaryPayload? {
        workoutStore.workouts.max { $0.endedAt < $1.endedAt }
    }

    private var highlightedSkills: [PhoneHomeSkillHighlight] {
        let snapshotsBySkill = Dictionary(
            uniqueKeysWithValues: viewModel.snapshots.map { ($0.skill, $0) }
        )
        let recentXP = (latestWorkout?.attributions ?? []).reduce(
            into: [Skill: Double]()
        ) { totals, attribution in
            guard let skill = Skill(rawValue: attribution.skill) else { return }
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
                PhoneHomeSkillHighlight(snapshot: $0, recentXP: recentXP[skill])
            }
        }
    }

    private var connectionState: PhoneHomeConnectionState {
        switch workoutStore.connectionState {
        case .live(let refreshedAt):
            if viewModel.errorMessage == nil {
                return .live(refreshedAt)
            }
            return .cached(workoutStore.cachedAt ?? refreshedAt)
        case .cached(let savedAt):
            return .cached(savedAt)
        case .loading:
            return .loading
        case .offline:
            return .offline
        case .notConfigured:
            return .notConfigured
        }
    }

    private var secondaryErrorMessage: String? {
        if workoutStore.hasContent, let error = workoutStore.errorMessage {
            return "Showing the saved Adventure Log. \(error)"
        }
        if let error = viewModel.errorMessage,
           error != workoutStore.errorMessage {
            return "Skill levels could not refresh. \(error)"
        }
        return nil
    }

    private func refresh() async {
        async let skills: Void = viewModel.refresh()
        async let workouts: Void = workoutStore.refresh()
        async let energy: Void = energyStore.refresh()
        _ = await (skills, workouts, energy)
    }
}

private struct PhoneHomeHeadlineNumber: View {
    let label: String
    let value: Int
    let accessibilityLabel: String

    var body: some View {
        VStack(spacing: 3) {
            Text(label)
                .font(.system(size: 9, weight: .bold))
                .tracking(1.1)
                .foregroundStyle(IronroadStyle.header)
            Text(value, format: .number.grouping(.never))
                .font(IronroadStyle.gameFont(size: 35))
                .foregroundStyle(IronroadStyle.figure)
                .contentTransition(.numericText())
                .shadow(color: .black, radius: 0, x: 1, y: 1)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(accessibilityLabel) \(value)")
    }
}

private struct PhoneHomeSectionHeading: View {
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(IronroadStyle.gameFont(size: 18))
                .foregroundStyle(IronroadStyle.cream)
            Spacer(minLength: 2)
            Text(detail)
                .font(.system(size: 8, weight: .bold))
                .tracking(0.9)
                .foregroundStyle(IronroadStyle.subdued)
        }
    }
}

private struct PhoneHomeSkillHighlight: Identifiable {
    let snapshot: SkillSnapshot
    let recentXP: Double?

    var id: Skill { snapshot.skill }
}

private struct PhoneHomeSkillPreview: View {
    let item: PhoneHomeSkillHighlight

    var body: some View {
        ZStack(alignment: .leading) {
            SkillIcon(skill: item.snapshot.skill)
                .frame(width: 60, height: 66)
                .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .trailing, spacing: 0) {
                Text(item.snapshot.skill.displayName)
                    .font(IronroadStyle.gameFont(size: 13))
                    .foregroundStyle(IronroadStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
                    .lineLimit(1)
                    .minimumScaleFactor(0.42)
                    .allowsTightening(true)
                    .frame(maxWidth: 70, alignment: .trailing)

                Spacer(minLength: 0)

                StackedLevel(current: item.snapshot.displayedCurrentLevel, base: item.snapshot.level, size: 17)
                    .frame(width: 39, height: 34)

                if let recentXP = item.recentXP {
                    Text("+\(PhoneHomeXPFormat.text(recentXP)) XP")
                        .foregroundStyle(IronroadStyle.progress)
                } else {
                    Text("\(Int(item.snapshot.progress * 100))% TO NEXT")
                        .foregroundStyle(IronroadStyle.muted)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        }
        .font(.system(size: 8, weight: .bold, design: .rounded))
        .padding(.top, 7)
        .padding(.horizontal, 7)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, minHeight: 94, alignment: .leading)
        .skillTileSurface(
            colour: IronroadStyle.skillStone,
            seed: item.snapshot.skill.designSeed &+ 4_200,
            cornerCut: 6
        )
        .overlay(alignment: .bottom) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Rectangle().fill(.black.opacity(0.45))
                    Rectangle()
                        .fill(IronroadStyle.progress)
                        .frame(width: proxy.size.width * item.snapshot.progress)
                }
            }
            .frame(height: 2.5)
            .padding(.horizontal, 4)
            .padding(.bottom, 4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        var text = "\(item.snapshot.skill.displayName), level \(item.snapshot.level)"
        if let recentXP = item.recentXP {
            text += ", gained \(PhoneHomeXPFormat.text(recentXP)) XP in the latest workout"
        }
        return text
    }
}

private struct PhoneHomeLatestWorkoutCard: View {
    let workout: WorkoutSummaryPayload

    private var visibleAttributions: [WorkoutXPAttributionPayload] {
        workout.attributions
            .filter { $0.xp > 0 }
            .sorted {
                if $0.xp != $1.xp { return $0.xp > $1.xp }
                return $0.displayName < $1.displayName
            }
            .prefix(4)
            .map { $0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(IronroadStyle.inset)
                    if let dominant = dominantSkill {
                        SkillIcon(skill: dominant)
                            .padding(6)
                    } else {
                        Image(systemName: "dumbbell.fill")
                            .font(.system(size: 22))
                            .foregroundStyle(IronroadStyle.muted)
                    }
                }
                .frame(width: 50, height: 50)
                .overlay {
                    RoundedRectangle(cornerRadius: 2)
                        .stroke(IronroadStyle.phoneBevelLight.opacity(0.5), lineWidth: 1)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(workout.title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(IronroadStyle.cream)
                        .lineLimit(2)

                    Text(metadata)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(IronroadStyle.muted)
                        .lineLimit(2)
                }

                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 0) {
                    Text(xpAmountText)
                        .font(IronroadStyle.gameFont(size: 25))
                        .foregroundStyle(
                            workout.recoveryEnergyXP?.colour
                                ?? IronroadStyle.progress
                        )
                        .shadow(color: .black, radius: 0, x: 1, y: 1)
                    Text(xpCaption)
                        .font(.system(size: 8, weight: .bold))
                        .tracking(1)
                        .foregroundStyle(IronroadStyle.header)
                }
            }

            if let debit = workout.recoveryEnergyDebit {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        RecoveryEnergyBootIcon()
                            .frame(width: 23, height: 23)
                        Text("\(debit.cost) ENERGY COST")
                            .font(.system(size: 9, weight: .heavy))
                            .tracking(0.6)
                            .foregroundStyle(IronroadStyle.levelUp)
                        Spacer(minLength: 0)
                        if let outcome = workout.recoveryEnergyXP {
                            Text(outcome.headline)
                                .font(.system(size: 8, weight: .heavy))
                                .foregroundStyle(outcome.colour)
                        }
                    }
                    if let outcome = workout.recoveryEnergyXP {
                        Text(outcome.explanation)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(IronroadStyle.muted)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(
                    "Workout Energy cost \(debit.cost). \(workout.recoveryEnergyXP.map { "\($0.headline). \($0.explanation)" } ?? "This earlier workout has no Energy XP outcome.")"
                )
            }

            if workout.recoveryEnergyXP?.status == .pending {
                Text("Base XP is recorded and will appear after pre-workout Energy is verified.")
                    .font(.system(size: 11))
                    .foregroundStyle(IronroadStyle.muted)
            } else if visibleAttributions.isEmpty {
                Text("This saved workout does not include a skill breakdown.")
                    .font(.system(size: 11))
                    .foregroundStyle(IronroadStyle.muted)
            } else {
                VStack(spacing: 7) {
                    ForEach(visibleAttributions) { attribution in
                        PhoneHomeAttributionRow(
                            attribution: attribution,
                            workoutXP: workout.totalXP
                        )
                    }
                }

                let remaining = workout.attributions.filter { $0.xp > 0 }.count
                    - visibleAttributions.count
                if remaining > 0 {
                    Text("+ \(remaining) MORE SKILL\(remaining == 1 ? "" : "S")")
                        .font(.system(size: 8, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(IronroadStyle.subdued)
                }
            }
        }
        .padding(12)
        .stoneSurface(
            IronroadStyle.well,
            border: IronroadStyle.phoneBevelDark,
            cornerRadius: 4,
            seed: PhoneHomeStableSeed.value(for: workout.id, base: 4_300),
            shadow: true
        )
        .accessibilityElement(children: .contain)
    }

    private var dominantSkill: Skill? {
        workout.attributions
            .max { $0.xp < $1.xp }
            .flatMap { Skill(rawValue: $0.skill) }
    }

    private var xpAmountText: String {
        if workout.recoveryEnergyXP?.status == .pending { return "PENDING" }
        return "+\(PhoneHomeXPFormat.text(workout.totalXP))"
    }

    private var xpCaption: String {
        workout.recoveryEnergyXP?.status == .pending ? "XP RECORDED" : "XP"
    }

    private var metadata: String {
        let date = workout.endedAt.formatted(
            .dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()
        )
        let exerciseNoun = workout.exerciseCount == 1 ? "exercise" : "exercises"
        var parts = [date, "\(workout.exerciseCount) \(exerciseNoun)"]

        if let startedAt = workout.startedAt {
            let seconds = max(0, workout.endedAt.timeIntervalSince(startedAt))
            if seconds >= 60 {
                parts.append(PhoneHomeDurationFormat.text(seconds))
            }
        }
        if !workout.detailsAvailable {
            parts.append("summary only")
        }
        return parts.joined(separator: "  |  ")
    }
}

private struct PhoneHomeAttributionRow: View {
    let attribution: WorkoutXPAttributionPayload
    let workoutXP: Double

    var body: some View {
        HStack(spacing: 8) {
            if let skill = Skill(rawValue: attribution.skill) {
                SkillIcon(skill: skill)
                    .frame(width: 27, height: 27)
            } else {
                Image(systemName: "sparkles")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(IronroadStyle.figure)
                    .frame(width: 27, height: 27)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(attribution.displayName.uppercased())
                        .font(IronroadStyle.gameFont(size: 12))
                        .foregroundStyle(IronroadStyle.cream)
                    Spacer(minLength: 2)
                    Text("+\(PhoneHomeXPFormat.text(attribution.xp)) XP")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(IronroadStyle.progress)
                }

                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.black.opacity(0.48))
                        Capsule()
                            .fill(IronroadStyle.progress)
                            .frame(width: proxy.size.width * share)
                    }
                }
                .frame(height: 3)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(attribution.displayName), \(PhoneHomeXPFormat.text(attribution.xp)) XP"
        )
    }

    private var share: Double {
        guard workoutXP > 0 else { return 0 }
        return min(1, max(0, attribution.xp / workoutXP))
    }
}

private struct PhoneHomeStatePanel: View {
    let title: String
    let message: String
    let showsProgress: Bool

    var body: some View {
        HStack(spacing: 12) {
            if showsProgress {
                ProgressView()
                    .tint(IronroadStyle.progress)
            } else {
                Image(systemName: "book.closed.fill")
                    .font(.system(size: 21))
                    .foregroundStyle(IronroadStyle.muted)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(IronroadStyle.gameFont(size: 14))
                    .foregroundStyle(IronroadStyle.cream)
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(IronroadStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 78, alignment: .leading)
        .stoneSurface(
            IronroadStyle.well,
            border: IronroadStyle.phoneBevelDark,
            cornerRadius: 4,
            seed: 4_400
        )
    }
}

private struct PhoneHomeNotice: View {
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "wifi.exclamationmark")
                .foregroundStyle(IronroadStyle.lagging)
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(IronroadStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(10)
        .stoneSurface(
            IronroadStyle.phoneRail,
            border: IronroadStyle.lagging.opacity(0.42),
            cornerRadius: 3,
            seed: 4_410
        )
    }
}

private enum PhoneHomeConnectionState {
    case loading
    case live(Date)
    case cached(Date)
    case offline
    case notConfigured
}

private struct PhoneHomeConnectionBadge: View {
    let state: PhoneHomeConnectionState

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(colour)
                .frame(width: 6, height: 6)
            Text(label)
                .font(.system(size: 8, weight: .heavy))
                .tracking(0.8)
                .foregroundStyle(IronroadStyle.cream)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(IronroadStyle.inset)
        .clipShape(Capsule())
        .overlay {
            Capsule().stroke(colour.opacity(0.55), lineWidth: 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var label: String {
        switch state {
        case .loading: "SYNCING"
        case .live: "LIVE"
        case .cached: "CACHED"
        case .offline: "OFFLINE"
        case .notConfigured: "SETUP"
        }
    }

    private var colour: Color {
        switch state {
        case .live: IronroadStyle.progress
        case .loading, .cached: IronroadStyle.lagging
        case .offline, .notConfigured: IronroadStyle.decay
        }
    }

    private var accessibilityText: String {
        switch state {
        case .loading:
            "Syncing with the server"
        case .live(let date):
            "Live data, refreshed \(date.formatted(.relative(presentation: .named)))"
        case .cached(let date):
            "Cached data, saved \(date.formatted(.relative(presentation: .named)))"
        case .offline:
            "Server offline"
        case .notConfigured:
            "Connection setup required"
        }
    }
}

@MainActor
private final class PhoneHomeWorkoutStore: ObservableObject {
    enum ConnectionState {
        case loading
        case live(Date)
        case cached(Date)
        case offline
        case notConfigured
    }

    @Published private(set) var workouts: [WorkoutSummaryPayload] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var connectionState: ConnectionState = .notConfigured
    @Published private(set) var cachedAt: Date?

    private let settings: ConnectionSettings
    private var activeCacheScope: String?
    private var refreshGeneration = 0

    var hasContent: Bool { !workouts.isEmpty }

    init(settings: ConnectionSettings) {
        self.settings = settings
        switchCacheScopeIfNeeded()
    }

    func refresh() async {
        switchCacheScopeIfNeeded()

        guard let configuration = settings.configuration else {
            errorMessage = SkillsAPIError.notConfigured.errorDescription
            connectionState = cachedAt.map(ConnectionState.cached) ?? .notConfigured
            isLoading = false
            return
        }

        refreshGeneration &+= 1
        let generation = refreshGeneration
        let configurationVersion = settings.configurationVersion
        isLoading = true
        if !hasContent {
            connectionState = .loading
        }

        do {
            let payload = try await SkillsAPIClient(
                baseURL: configuration.url,
                readKey: configuration.key
            ).workouts()

            guard generation == refreshGeneration,
                  configurationVersion == settings.configurationVersion
            else { return }

            workouts = payload.workouts.sorted { $0.endedAt > $1.endedAt }
            let now = Date()
            cachedAt = now
            saveCache(payload, savedAt: now, for: configuration.url)
            errorMessage = nil
            connectionState = .live(now)
        } catch {
            guard generation == refreshGeneration else { return }
            errorMessage = Self.message(for: error)
            connectionState = cachedAt.map(ConnectionState.cached) ?? .offline
        }

        if generation == refreshGeneration {
            isLoading = false
        }
    }

    private func switchCacheScopeIfNeeded() {
        let baseURL = settings.cacheBaseURL
        let scope = baseURL.map(Self.cacheScope)
        guard scope != activeCacheScope else { return }

        activeCacheScope = scope
        workouts = []
        cachedAt = nil
        errorMessage = nil
        connectionState = settings.configuration == nil ? .notConfigured : .loading

        guard let baseURL,
              let data = try? Data(contentsOf: cacheURL(for: baseURL)),
              let cache = try? JSONDecoder().decode(PhoneHomeWorkoutCache.self, from: data)
        else { return }

        workouts = cache.payload.workouts.sorted { $0.endedAt > $1.endedAt }
        cachedAt = cache.savedAt
        connectionState = .cached(cache.savedAt)
    }

    private func saveCache(_ payload: WorkoutListPayload, savedAt: Date, for baseURL: URL) {
        let cache = PhoneHomeWorkoutCache(savedAt: savedAt, payload: payload)
        guard let data = try? JSONEncoder().encode(cache) else { return }

        let url = cacheURL(for: baseURL)
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? data.write(
            to: url,
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        )
    }

    private func cacheURL(for baseURL: URL) -> URL {
        let manager = FileManager.default
        let root = manager.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? manager.temporaryDirectory
        return root
            .appendingPathComponent("Ironroad", isDirectory: true)
            .appendingPathComponent("home-workouts-\(Self.cacheScope(baseURL)).json")
    }

    private static func cacheScope(_ baseURL: URL) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in baseURL.absoluteString.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return String(hash, radix: 16)
    }

    private static func message(for error: Error) -> String {
        (error as? SkillsAPIError)?.errorDescription ?? error.localizedDescription
    }
}

private struct PhoneHomeWorkoutCache: Codable {
    let savedAt: Date
    let payload: WorkoutListPayload
}

private enum PhoneHomeXPFormat {
    static func text(_ value: Double) -> String {
        max(0, value).formatted(
            .number.grouping(.automatic).precision(.fractionLength(0))
        )
    }
}

private enum PhoneHomeDurationFormat {
    static func text(_ seconds: TimeInterval) -> String {
        let totalMinutes = max(0, Int(seconds / 60))
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0, minutes > 0 { return "\(hours)h \(minutes)m" }
        if hours > 0 { return "\(hours)h" }
        return "\(minutes)m"
    }
}

private enum PhoneHomeStableSeed {
    static func value(for string: String, base: UInt64) -> UInt64 {
        var hash = base &+ 14_695_981_039_346_656_037
        for byte in string.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return hash
    }
}
