import IronroadCore
import SwiftUI

/// The phone's read-only landing page.
///
/// It deliberately presents only facts the server already knows: current
/// headline levels and workouts scored from Hevy webhooks. There are no
/// invented streaks, goals, avatars or client-side workout imports here.
struct PhoneHomeScreen: View {
    @ObservedObject var viewModel: SkillGridViewModel
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var energyStore: RecoveryEnergyStore
    @ObservedObject var history: PhoneAdventureLogViewModel
    let unseenOutcomeCount: Int
    let openOutcomeInbox: () -> Void
    private let refreshWorkoutProgress: @MainActor () async -> Void
    private let xpFinalizationRevision: Int
    private let outcomeSyncMessage: String?
    private let outcomeInbox: PhoneOutcomeInbox?
    private let openFitnessWiki: () -> Void

    init(
        viewModel: SkillGridViewModel,
        settings: ConnectionSettings,
        energyStore: RecoveryEnergyStore,
        history: PhoneAdventureLogViewModel,
        unseenOutcomeCount: Int,
        openOutcomeInbox: @escaping () -> Void,
        refreshWorkoutProgress: @escaping @MainActor () async -> Void,
        xpFinalizationRevision: Int = 0,
        outcomeSyncMessage: String? = nil,
        outcomeInbox: PhoneOutcomeInbox? = nil,
        openFitnessWiki: @escaping () -> Void = {}
    ) {
        self.viewModel = viewModel
        self.settings = settings
        self.energyStore = energyStore
        self.history = history
        self.unseenOutcomeCount = unseenOutcomeCount
        self.openOutcomeInbox = openOutcomeInbox
        self.refreshWorkoutProgress = refreshWorkoutProgress
        self.xpFinalizationRevision = xpFinalizationRevision
        self.outcomeSyncMessage = outcomeSyncMessage
        self.outcomeInbox = outcomeInbox
        self.openFitnessWiki = openFitnessWiki
    }

    var body: some View {
        ZStack {
            PhoneDestinationBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    headlinePanel
                    PhoneEnergyCard(store: energyStore, xpPolicy: history.xpPolicy)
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
            .refreshable { await refreshWorkoutProgress() }
        }
        .preferredColorScheme(.dark)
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

            HStack(spacing: 14) {
                // The Watch's Home leads with the same `homeHeadline`.
                let headline = viewModel.homeHeadline
                VStack(spacing: 5) {
                    Text(headline.lead.metric.title.uppercased()).font(IronroadStyle.gameFont(size: 15))
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Image(headlineArt(headline.lead.metric)).resizable().interpolation(.none).scaledToFit()
                            .frame(width: 26, height: 34).accessibilityHidden(true)
                        Text("\(headline.lead.value)").font(IronroadStyle.gameFont(size: 40))
                    }
                    Text("\(headline.secondary.metric.title) \(headline.secondary.value)")
                        .font(IronroadStyle.gameFont(size: 13))
                        .foregroundStyle(IronroadStyle.cream)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .foregroundStyle(IronroadStyle.figure)
                .frame(width: 106)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(headline.lead.metric.title) \(headline.lead.value)")
                .accessibilityValue("\(headline.secondary.metric.title) \(headline.secondary.value)")
                .accessibilityIdentifier("phone.home.fitness")

                Rectangle().fill(IronroadStyle.phoneBronze.opacity(0.45)).frame(width: 1)

                homeFitnessRoutes
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("phone.home.fitness-routes")
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12)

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

    private func headlineArt(_ metric: HomeHeadline.Metric) -> String {
        switch metric {
        case .power: "EquipmentWeapon"
        case .total: "NavSkills"
        }
    }

    private var fitnessGuide: FitnessLevelGuide {
        FitnessLevelGuide(levelsBySkill: Dictionary(uniqueKeysWithValues:
            viewModel.snapshots.map { ($0.skill, $0.level) }))
    }

    private var homeFitnessRoutes: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let next = fitnessGuide.nextLevel {
                Text("NEXT LEVEL: \(next)")
                    .font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.header)
                if fitnessGuide.routes.isEmpty {
                    Text("Build several skills together.")
                        .font(.system(size: 11)).foregroundStyle(IronroadStyle.cream)
                } else {
                    Text("Suggested routes · any one")
                        .font(.system(size: 10)).foregroundStyle(IronroadStyle.muted)
                    ForEach(fitnessGuide.routes.prefix(3)) { route in
                        HStack(spacing: 5) {
                            SkillIcon(skill: route.skill).frame(width: 19, height: 19).accessibilityHidden(true)
                            Text(route.skill.displayName).foregroundStyle(IronroadStyle.cream)
                            Spacer(minLength: 2)
                            Text("+\(route.gain)").foregroundStyle(IronroadStyle.figure)
                        }
                        .font(IronroadStyle.gameFont(size: 15))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(route.skill.displayName), gain \(route.gain) levels")
                    }
                }
            } else {
                Text("LEVEL 99").font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.figure)
                Text("Your Power is at its highest level.")
                    .font(.system(size: 11)).foregroundStyle(IronroadStyle.cream)
            }
            Button(action: openFitnessWiki) {
                Text("All routes & how it works")
                    .font(IronroadStyle.gameFont(size: 13))
                    .frame(minHeight: 30, alignment: .leading)
            }
            .buttonStyle(.plain).foregroundStyle(IronroadStyle.header)
            .accessibilityIdentifier("phone.home.fitness-wiki")
        }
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
                detail: history.isLoading && history.lastSuccessfulUpdate == nil
                    ? "SYNCING" : "ADVENTURE LOG"
            )

            if let latestWorkout {
                NavigationLink {
                    PhoneWorkoutDetailScreen(summary: latestWorkout, settings: settings,
                        xpFinalizationRevision: xpFinalizationRevision, outcomeInbox: outcomeInbox,
                        currentXPPolicy: history.xpPolicy?.finalizationPolicy)
                        .phoneShellNavigationDepth(PhoneShellNavigationDepth.firstPush)
                } label: {
                    PhoneHomeLatestWorkoutCard(workout: latestWorkout,
                        currentXPPolicy: history.xpPolicy?.finalizationPolicy)
                }
                .buttonStyle(.plain)
                .phoneLinkIndicatorHidden()
                .accessibilityHint("Opens the stored workout and set history")
                .accessibilityIdentifier("phone.home.latest-workout")
            } else if history.isLoading || (history.lastSuccessfulUpdate == nil && history.errorMessage == nil) {
                PhoneHomeStatePanel(
                    title: "CHECKING THE LOG...",
                    message: "Waiting for the latest scored workout.",
                    showsProgress: true
                )
            } else if let errorMessage = history.errorMessage {
                PhoneHomeStatePanel(
                    title: settings.configuration == nil
                        ? "CONNECT IRONROAD" : "LOG UNAVAILABLE",
                    message: errorMessage,
                    showsProgress: false
                )
            } else {
                PhoneHomeStatePanel(
                    title: "NO WORKOUTS YET",
                    message: "Complete a workout and it will appear here.",
                    showsProgress: false
                )
            }
        }
    }

    private var latestWorkout: WorkoutSummaryPayload? {
        history.workouts.first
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
        guard settings.configuration != nil else { return .notConfigured }
        if let savedAt = history.lastSuccessfulUpdate {
            if history.errorMessage != nil || viewModel.errorMessage != nil {
                return .cached(savedAt)
            }
            // The shared model may have restored this successful read from
            // disk. Its timestamp is authoritative; a live connection is not.
            return .updated(savedAt)
        }
        if history.isLoading || history.errorMessage == nil { return .loading }
        return .offline
    }

    private var secondaryErrorMessage: String? {
        if history.lastSuccessfulUpdate != nil, let error = history.errorMessage {
            return "Showing the saved Adventure Log. \(error)"
        }
        if let error = viewModel.errorMessage,
           error != history.errorMessage {
            return "Skill levels could not refresh. \(error)"
        }
        return history.cacheErrorMessage ?? viewModel.cacheErrorMessage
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
                    Text("+\(XPFormat.text(recentXP)) XP")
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
            text += ", gained \(XPFormat.text(recentXP)) XP in the latest workout"
        }
        return text
    }
}

private struct PhoneHomeLatestWorkoutCard: View {
    let workout: WorkoutSummaryPayload
    /// The deployment's policy now, so a legacy outcome reads the same here
    /// as on the Energy card above it (audit F15).
    let currentXPPolicy: WorkoutXPFinalizationPolicy?

    private var outcomeCopy: RecoveryEnergyXPOutcomeCopy? {
        workout.recoveryEnergyXP?.copy(currentPolicy: currentXPPolicy)
    }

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

                // The title takes the width the XP figure leaves before any
                // spacer does (F17): the figure never shrinks, so the title
                // wraps rather than truncating beside it.
                VStack(alignment: .leading, spacing: 3) {
                    Text(workout.title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(IronroadStyle.cream)
                        .lineLimit(3)

                    Text(metadata)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(IronroadStyle.muted)
                        .lineLimit(2)
                }
                .layoutPriority(1)

                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 0) {
                    if workout.recoveryEnergyXP?.status == .pending {
                        Text("PENDING")
                            .font(IronroadStyle.gameFont(size: XPAmount.Size.headline.points))
                            .foregroundStyle(
                                workout.recoveryEnergyXP?.colour
                                    ?? IronroadStyle.progress
                            )
                            .shadow(color: .black, radius: 0, x: 1, y: 1)
                            .fixedSize()
                    } else {
                        XPAmount(
                            xp: workout.totalXP,
                            size: .headline,
                            colour: workout.recoveryEnergyXP?.colour
                                ?? IronroadStyle.progress
                        )
                    }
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
                        if let outcome = workout.recoveryEnergyXP, let outcomeCopy {
                            Text(outcomeCopy.headline)
                                .font(.system(size: 8, weight: .heavy))
                                .foregroundStyle(outcome.colour)
                        }
                    }
                    if let outcomeCopy {
                        Text(outcomeCopy.explanation)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(IronroadStyle.muted)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(
                    "Workout Energy cost \(debit.cost). \(outcomeCopy.map { "\($0.headline). \($0.explanation)" } ?? "This earlier workout has no Energy XP outcome.")"
                )
            }

            if workout.recoveryEnergyXP?.status == .pending {
                Text(outcomeCopy?.isNeutral == true
                    ? outcomeCopy?.pendingHistoryExplanation ?? ""
                    : "Base XP is recorded and will appear after pre-workout Energy is verified.")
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
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    XPAmount(xp: attribution.xp, size: .caption, showsUnit: true)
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
            "\(attribution.displayName), \(XPFormat.text(attribution.xp)) XP"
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
    case updated(Date)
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
        case .updated: "UPDATED"
        case .cached: "CACHED"
        case .offline: "OFFLINE"
        case .notConfigured: "SETUP"
        }
    }

    private var colour: Color {
        switch state {
        case .updated: IronroadStyle.progress
        case .loading, .cached: IronroadStyle.lagging
        case .offline, .notConfigured: IronroadStyle.decay
        }
    }

    private var accessibilityText: String {
        switch state {
        case .loading:
            "Refreshing your progress"
        case .updated(let date):
            "Last successful workout update, \(date.formatted(.relative(presentation: .named)))"
        case .cached(let date):
            "Cached data, saved \(date.formatted(.relative(presentation: .named)))"
        case .offline:
            "Server offline"
        case .notConfigured:
            "Connection setup required"
        }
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
