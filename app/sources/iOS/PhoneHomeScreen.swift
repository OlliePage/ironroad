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
    @ObservedObject var syncStatus: PhoneWorkoutSyncStatusViewModel
    let unseenOutcomeCount: Int
    let openOutcomeInbox: () -> Void
    // iPad's Home is drawn from the same facts, so what it needs is not private.
    let refreshWorkoutProgress: @MainActor () async -> Void
    let xpFinalizationRevision: Int
    private let outcomeSyncMessage: String?
    let outcomeInbox: PhoneOutcomeInbox?
    let openFitnessWiki: () -> Void
    /// The XP Forecast, while its flag is on; nil keeps Home exactly as
    /// before.
    let forecast: XPForecastPhoneStore?
    /// Reads a workout opened from here. A demo has its own answer.
    let workoutRequest: @Sendable (URL, String, String) async throws -> WorkoutDetailPayload
    /// TRAIN, for a workout opened from Home that can be started there.
    let training: HomeTraining
    /// The server holds no weight for the player, so it can score no lift.
    let needsWeight: Bool

    init(
        viewModel: SkillGridViewModel,
        settings: ConnectionSettings,
        energyStore: RecoveryEnergyStore,
        history: PhoneAdventureLogViewModel,
        syncStatus: PhoneWorkoutSyncStatusViewModel,
        unseenOutcomeCount: Int,
        openOutcomeInbox: @escaping () -> Void,
        refreshWorkoutProgress: @escaping @MainActor () async -> Void,
        xpFinalizationRevision: Int = 0,
        outcomeSyncMessage: String? = nil,
        outcomeInbox: PhoneOutcomeInbox? = nil,
        openFitnessWiki: @escaping () -> Void = {},
        forecast: XPForecastPhoneStore? = nil,
        workoutRequest: (@Sendable (URL, String, String) async throws -> WorkoutDetailPayload)? = nil,
        training: HomeTraining = .init(),
        needsWeight: Bool = false
    ) {
        self.viewModel = viewModel
        self.settings = settings
        self.energyStore = energyStore
        self.history = history
        self.syncStatus = syncStatus
        self.unseenOutcomeCount = unseenOutcomeCount
        self.openOutcomeInbox = openOutcomeInbox
        self.refreshWorkoutProgress = refreshWorkoutProgress
        self.xpFinalizationRevision = xpFinalizationRevision
        self.outcomeSyncMessage = outcomeSyncMessage
        self.outcomeInbox = outcomeInbox
        self.openFitnessWiki = openFitnessWiki
        self.forecast = forecast
        self.workoutRequest = workoutRequest ?? PhoneActivityAPI.detail
        self.training = training
        self.needsWeight = needsWeight
    }

    /// The read of a workout that is open on Home, which `place` keeps.
    func workout(_ id: String, in place: HomePlace) -> PhoneWorkoutDetailViewModel {
        place.workout(id, summary: history.workouts.first { $0.id == id }, settings: settings, request: workoutRequest)
    }

    var body: some View {
        ZStack {
            PhoneDestinationBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // Unconnected, the first thing Home says is what is
                    // missing, above the fold rather than under the cards.
                    if settings.configuration == nil {
                        PhoneConnectPrompt()
                    }
                    if needsWeight { PhoneWeightPrompt() }
                    if let weekend = viewModel.bonusWeekend {
                        PhoneBonusWeekendBanner(weekend: weekend)
                    }
                    #if DEBUG
                    if AppraisalReview.enabled, TrainFixture.board == .choice, let latestWorkout,
                       latestWorkout.id == TrainLogBoards.pushA.id {
                        HomeLink(.workout(id: latestWorkout.id)) {
                            PhoneWorkoutDetailScreen(summary: latestWorkout, settings: settings,
                                xpFinalizationRevision: xpFinalizationRevision, outcomeInbox: outcomeInbox)
                                .phoneShellNavigationDepth(PhoneShellNavigationDepth.firstPush)
                        } label: { AppraisalReturn() }
                        .buttonStyle(.plain)
                    }
                    #endif
                    headlinePanel
                    HomeFadingPanel(grid: viewModel, forecast: forecast, revision: xpFinalizationRevision)
                    if let forecast {
                        XPForecastHomeBlock(store: forecast)
                    }
                    PhoneEnergyCard(store: energyStore, latestPolicy: latestEnergyPolicy, canWrite: settings.writeConfiguration != nil,
                                    publishedPolicy: syncStatus.snapshot?.liveWorkoutXPPolicy)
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
        .onAppear { syncForecast() }
        .onChange(of: settings.configurationVersion) { syncForecast() }
        .onChange(of: energyStore.balance) { forecast?.energy = energyTier }
        .onChange(of: energyStore.isKnown) { forecast?.energy = energyTier }
    }

    /// Points the forecast at this connection (clearing anything read under
    /// another) and gives it today's Energy tier as its labelled assumption.
    func syncForecast() {
        guard let forecast else { return }
        if XPForecastDemo.isEnabled {
            forecast.configure(XPForecastDemo.connection)
            return
        }
        if let configuration = settings.configuration {
            forecast.configure(.init(
                baseURL: configuration.url, readKey: configuration.key, writeKey: settings.writeConfiguration?.key,
                scope: settings.accountScope))
        } else {
            forecast.configure(nil)
        }
        forecast.energy = energyTier
    }

    var energyTier: RecoveryEnergyXPTier? {
        energyStore.isKnown ? RecoveryEnergyXPCalculator.tier(for: energyStore.balance) : nil
    }

    private var headlinePanel: some View {
        VStack(spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                SectionLabel("Your progress")
                Spacer(minLength: 4)
                PhoneHomeConnectionBadge(state: connectionState)
            }
            .padding(.horizontal, 12)

            HStack(spacing: 14) {
                VStack(spacing: 5) {
                    Text(HomeHeadline.primaryTitle.uppercased()).font(IronroadStyle.gameFont(size: 15)).lineLimit(1)
                    HStack(spacing: 6) {
                        Image("EquipmentWeapon").resizable().interpolation(.none).scaledToFit()
                            .frame(width: 26, height: 34)
                        Text("\(viewModel.headline.primaryValue)").font(IronroadStyle.gameFont(size: 40))
                    }
                    if let best = viewModel.bestFitnessLevel {
                        Text("best \(best)").font(IronroadStyle.gameFont(size: 16)).foregroundStyle(IronroadStyle.fadedLevel)
                    }
                }
                .foregroundStyle(IronroadStyle.figure)
                .frame(width: 92)
                .accessibilityIdentifier("phone.home.fitness")

                Rectangle().fill(IronroadStyle.phoneBronze.opacity(0.45)).frame(width: 1)

                homeFitnessRoutes
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .containerIdentifier("phone.home.fitness-routes")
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

    var fitnessGuide: FitnessLevelGuide {
        FitnessLevelGuide(
            levelsBySkill: Dictionary(uniqueKeysWithValues: viewModel.snapshots.map { ($0.skill, $0.level) }),
            totalXPBySkill: Dictionary(uniqueKeysWithValues: viewModel.snapshots.map { ($0.skill, $0.totalXP) }))
    }

    @ViewBuilder
    private var homeFitnessRoutes: some View {
        if let forecast, let home = forecast.homeModel, let nextPower = home.nextPower {
            forecastProgress(forecast: forecast, home: home, nextPower: nextPower)
        } else {
            fitnessRoutes
        }
    }

    /// Your progress once a plan exists: when Power next levels, with its
    /// bar, and the next workout that levels skills.
    private func forecastProgress(forecast: XPForecastPhoneStore, home: XPForecastHomeModel, nextPower: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(nextPower.uppercased())
                .font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.header)
                .lineLimit(1)
            XPForecastProgressBar(earned: home.powerProgress, planned: home.powerPlannedGain)
            if let when = home.nextSessionWhen, let title = home.nextSessionTitle, let levels = home.nextSessionLevels,
               let planID = home.nextSessionPlanID,
               let session = forecast.thisWeek?.sessions.first(where: { $0.planID == planID }) {
                HomeLink(.session(planID: planID)) {
                    XPForecastSessionScreen(store: forecast, session: session, isHomes: true)
                        .phoneShellNavigationDepth(PhoneShellNavigationDepth.firstPush)
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        SectionLabel(when, colour: IronroadStyle.muted)
                        HStack(spacing: 6) {
                            Text(title).foregroundStyle(IronroadStyle.cream).lineLimit(1)
                            Spacer(minLength: 2)
                            Text(levels).foregroundStyle(IronroadStyle.progress)
                            PhoneLinkChevron()
                                .foregroundStyle(IronroadStyle.header)
                        }
                        .font(IronroadStyle.gameFont(size: 15))
                    }
                    .frame(minHeight: 40).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("phone.home.forecast.next-session")
            }
        }
    }

    private var fitnessRoutes: some View { fitnessRoutes(isPad: false) }

    /// `isPad` is the same words in the sizes an iPad is read at.
    /// `headingHeight` leaves room for what stands opposite the first line.
    func fitnessRoutes(isPad: Bool, headingHeight: CGFloat? = nil) -> some View {
        VStack(alignment: .leading, spacing: isPad ? 8 : 4) {
            if let next = fitnessGuide.nextLevel {
                Text("NEXT LEVEL: \(next)")
                    .font(IronroadStyle.gameFont(size: isPad ? 17 : 15)).foregroundStyle(IronroadStyle.header)
                    .frame(minHeight: headingHeight)
                if fitnessGuide.routes.isEmpty {
                    Text("Build several skills together.")
                        .ironroadText(.body).foregroundStyle(IronroadStyle.cream)
                } else {
                    // With the forecast on, the routes stand without the
                    // caption or the wiki link (design review, 4 Oct 2026).
                    if forecast == nil {
                        Text("Suggested routes · any one")
                            .ironroadText(.body, size: isPad ? 15 : 13).foregroundStyle(IronroadStyle.muted)
                    }
                    ViewThatFits(in: .horizontal) {
                        if isPad { fitnessRouteRows(size: 18, isPad: true) }
                        fitnessRouteRows(size: 15, isPad: isPad)
                        fitnessRouteRows(size: 13)
                        fitnessRouteRows(size: 13, figureBelow: true)
                    }
                }
            } else {
                Text("LEVEL 99").font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.figure)
                Text("Your Power is at its highest level.")
                    .ironroadText(.body).foregroundStyle(IronroadStyle.cream)
            }
            if forecast == nil {
                Button(action: openFitnessWiki) {
                    Text("All routes & how it works")
                        .font(IronroadStyle.gameFont(size: isPad ? 15 : 13))
                        .frame(minHeight: isPad ? 44 : 30, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(IronroadStyle.header)
                .accessibilityIdentifier("phone.home.fitness-wiki")
            }
        }
    }

    /// Where even the smaller size is too wide, the figure goes under the
    /// name: cut short, it would read as another figure.
    private func fitnessRouteRows(size: CGFloat, figureBelow: Bool = false, isPad: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: isPad ? 8 : 4) {
            ForEach(fitnessGuide.routes.prefix(3)) { route in
                let name = HStack(spacing: isPad ? 10 : 5) {
                    SkillIcon(skill: route.skill).frame(width: isPad ? 24 : 19, height: isPad ? 24 : 19)
                    Text(route.skill.displayName).foregroundStyle(IronroadStyle.cream)
                }
                let figure = HStack(spacing: isPad ? 12 : 5) {
                    IronroadStyle.numberText("\(XPFormat.whole(route.xpNeeded)) XP", size: isPad ? 15 : 12)
                        .foregroundStyle(IronroadStyle.muted)
                    Text("+\(route.gain)").foregroundStyle(IronroadStyle.figure)
                }
                Group {
                    if figureBelow {
                        VStack(alignment: .leading, spacing: 0) { name; figure }
                    } else {
                        // The figure takes its width first: with equal shares, a name
                        // could be cut short beside empty space.
                        HStack(spacing: 0) { name; Spacer(minLength: 4); figure.layoutPriority(1) }
                    }
                }
                .lineLimit(1)
                .font(IronroadStyle.gameFont(size: size))
            }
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
                    PhoneHomeSkillPreview(item: item, nameOnOwnRow: forecast != nil)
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
                HomeLink(.workout(id: latestWorkout.id)) {
                    PhoneWorkoutDetailScreen(summary: latestWorkout, settings: settings,
                        xpFinalizationRevision: xpFinalizationRevision, outcomeInbox: outcomeInbox)
                        .phoneShellNavigationDepth(PhoneShellNavigationDepth.firstPush)
                } label: {
                    PhoneHomeLatestWorkoutCard(workout: latestWorkout)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("phone.home.latest-workout")
            } else {
                PhoneHomeStatePanel(title: workoutWait.title, message: workoutWait.message,
                                    showsProgress: workoutWait.showsProgress)
            }
        }
    }

    /// What stands in the latest workout's place until there is one.
    var workoutWait: (title: String, message: String, showsProgress: Bool) {
        if settings.configuration == nil {
            // Unconnected, there is no log to wait for; the prompt at
            // the top of Home already says what is missing.
            ("NO WORKOUTS YET", "Once Ironroad is connected, your latest workout appears here.", false)
        } else if let sync = readSync, sync.isBringingFirstSession {
            (HevyConnectionCopy.reading, HevyConnectionCopy.readingWhy, true)
        } else if let sync = readSync, sync.configured, let failure = sync.failureCode {
            (HevyConnectionCopy.silent, failure.message, false)
        } else if history.isLoading || (history.lastSuccessfulUpdate == nil && history.errorMessage == nil) {
            ("CHECKING THE LOG...", "Waiting for the latest scored workout.", true)
        } else if let errorMessage = history.errorMessage {
            ("LOG UNAVAILABLE", errorMessage, false)
        } else {
            ("TRAIN, THEN COME BACK", "Your next session shows up here by itself.", false)
        }
    }

    /// What the server says of the player's Hevy, once the log has been read.
    private var readSync: WorkoutSyncPayload? {
        history.lastSuccessfulUpdate != nil && history.errorMessage == nil ? syncStatus.snapshot : nil
    }

    var latestWorkout: WorkoutSummaryPayload? {
        history.workouts.first
    }

    /// Live or cached sync policy wins, including server rollbacks. Older
    /// servers fall back to the newest saved workout policy.
    var latestEnergyPolicy: WorkoutXPFinalizationPolicy? {
        EnergyExplainer.effectivePolicy(live: syncStatus.snapshot?.liveWorkoutXPFinalizationPolicy,
                                        workouts: history.workouts)
    }

    /// "NEXT WORKOUT · FULL XP" and its colour, as on the Energy card.
    func energyHeadline(balance: Int) -> (words: String, colour: Color)? {
        guard energyStore.isKnown else { return nil }
        let canWrite = settings.writeConfiguration != nil
        return EnergyExplainer.forecastHeadline(
            balance: balance, published: syncStatus.snapshot?.liveWorkoutXPPolicy, fallback: latestEnergyPolicy, canWrite: canWrite
        ).map { words in
            (words, latestEnergyPolicy == .immediateNeutral || !canWrite
                ? IronroadStyle.cream : RecoveryEnergyXPCalculator.tier(for: balance).colour)
        }
    }

    /// Energy counts for XP, and this connection may not write any.
    var energyNeedsConnection: Bool { latestEnergyPolicy == .energyEvidence && settings.writeConfiguration == nil }

    var highlightedSkills: [PhoneHomeSkillHighlight] {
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

    var connectionState: PhoneHomeConnectionState {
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

    var secondaryErrorMessage: String? {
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

    var body: some View {
        VStack(spacing: 3) {
            SectionLabel(label)
            Text(value, format: .number.grouping(.never))
                .font(IronroadStyle.gameFont(size: 35))
                .foregroundStyle(IronroadStyle.figure)
                .contentTransition(.numericText())
                .shadow(color: .black, radius: 0, x: 1, y: 1)
        }
        .frame(maxWidth: .infinity)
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
            SectionLabel(detail, colour: IronroadStyle.subdued, size: 12)
        }
    }
}

struct PhoneHomeSkillHighlight: Identifiable {
    let snapshot: SkillSnapshot
    let recentXP: Double?

    var id: Skill { snapshot.skill }
}

private struct PhoneHomeSkillPreview: View {
    let item: PhoneHomeSkillHighlight
    /// The skill's name on a row of its own, so a long name never overlaps
    /// the level (design review, 4 Oct 2026). On with the XP Forecast.
    var nameOnOwnRow = false

    var body: some View {
        if nameOnOwnRow { stacked } else { overlaid }
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.snapshot.skill.displayName)
                .font(IronroadStyle.gameFont(size: 13))
                .foregroundStyle(IronroadStyle.figure)
                .shadow(color: .black, radius: 0, x: 1, y: 1)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(alignment: .bottom, spacing: 2) {
                SkillIcon(skill: item.snapshot.skill).frame(width: 44, height: 48)
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 0) {
                    StackedLevel(current: item.snapshot.displayedCurrentLevel, base: item.snapshot.level, size: 17)
                        .frame(width: 39, height: 34)
                    if let recentXP = item.recentXP {
                        IronroadStyle.numberText("+\(XPFormat.whole(recentXP)) XP", size: 12).foregroundStyle(IronroadStyle.progress)
                    } else {
                        Text("\(Int(item.snapshot.progress * 100))%").foregroundStyle(IronroadStyle.muted)
                    }
                }
            }
        }
        .font(IronroadStyle.font(.label, size: 12))
        .padding(.top, 7)
        .padding(.horizontal, 7)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, minHeight: 94, alignment: .leading)
        .skillTileSurface(colour: IronroadStyle.skillStone, seed: item.snapshot.skill.designSeed &+ 4_200, cornerCut: 6)
        .overlay(alignment: .bottom) { progressLine }
    }

    private var progressLine: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Rectangle().fill(.black.opacity(0.45))
                Rectangle().fill(IronroadStyle.progress).frame(width: proxy.size.width * item.snapshot.progress)
            }
        }
        .frame(height: 2.5)
        .padding(.horizontal, 4)
        .padding(.bottom, 4)
    }

    private var overlaid: some View {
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
                    IronroadStyle.numberText("+\(XPFormat.whole(recentXP)) XP", size: 12)
                        .foregroundStyle(IronroadStyle.progress)
                } else {
                    Text("\(Int(item.snapshot.progress * 100))% TO NEXT")
                        .foregroundStyle(IronroadStyle.muted)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        }
        .font(IronroadStyle.font(.label, size: 12))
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
    }
}

struct PhoneHomeLatestWorkoutCard: View {
    let workout: WorkoutSummaryPayload

    private var visibleAttributions: [WorkoutXPAttributionPayload] { Array(attributions.prefix(4)) }

    /// Every skill the workout paid, the most XP first.
    var attributions: [WorkoutXPAttributionPayload] {
        WorkoutSkillTileFigure.figures(attributions: workout.attributions, bonus: workout.bonusAttributions)
            .map(\.attribution)
            .filter { $0.xp > 0 }
            .sorted {
                if $0.xp != $1.xp { return $0.xp > $1.xp }
                return $0.displayName < $1.displayName
            }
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
                        IconAsset(.lift)
                            .padding(8)
                    }
                }
                .frame(width: 50, height: 50)
                .overlay {
                    RoundedRectangle(cornerRadius: 2)
                        .stroke(IronroadStyle.phoneBevelLight.opacity(0.5), lineWidth: 1)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(workout.title)
                        .ironroadText(.title, size: 20)
                        .foregroundStyle(IronroadStyle.cream)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(metadata)
                        .ironroadText(.body, size: 13)
                        .foregroundStyle(IronroadStyle.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 0) {
                    xpAmountView
                        .shadow(color: .black, radius: 0, x: 1, y: 1)
                    SectionLabel(xpCaption, size: 12)
                    // Under the figure, where it takes no width from the title.
                    if let badge = workout.logBadge { LogBadgeMark(badge: badge).padding(.top, 4) }
                }
                .fixedSize()
                .layoutPriority(1)
            }

            if let debit = workout.recoveryEnergyDebit {
                HStack(spacing: 6) {
                    RecoveryEnergyBootIcon()
                        .frame(width: 23, height: 23)
                    SectionLabel("\(debit.cost) Energy cost", colour: IronroadStyle.levelUp)
                    Spacer(minLength: 0)
                    if let outcome = workout.recoveryEnergyXP, outcome.showsHomeEnergyContext {
                        HStack(spacing: 6) {
                            SectionLabel("WORKOUT XP", size: 12)
                            Text(outcome.multiplierLabel)
                                .font(IronroadStyle.gameFont(size: 15))
                                .foregroundStyle(outcome.multiplierColour)
                        }
                        .accessibilityIdentifier("phone.home.energy-multiplier")
                    }
                }
            }

            if workout.recoveryEnergyXP?.status != .pending, let note = workout.recoveryEnergyXP?.receiptCopy.explanation {
                Text(note)
                    .font(IronroadStyle.gameFont(size: 11))
                    .foregroundStyle(IronroadStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("phone.home.energy-note")
            }

            if workout.recoveryEnergyXP?.status == .pending {
                if let note = workout.recoveryEnergyXP?.receiptCopy.explanation {
                    Text(note)
                        .font(IronroadStyle.gameFont(size: 11))
                        .foregroundStyle(IronroadStyle.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if visibleAttributions.isEmpty {
                Text("This saved workout does not include a skill breakdown.")
                    .ironroadText(.body)
                    .foregroundStyle(IronroadStyle.muted)
            } else {
                VStack(spacing: 7) {
                    ForEach(visibleAttributions) { attribution in
                        PhoneHomeAttributionRow(
                            attribution: attribution,
                            workoutXP: workout.totalXPIncludingMuscleMemory
                        )
                    }
                }

                let remaining = workout.attributions.filter { $0.xp > 0 }.count
                    - visibleAttributions.count
                if remaining > 0 {
                    SectionLabel("+ \(remaining) more skill\(remaining == 1 ? "" : "s")",
                                 colour: IronroadStyle.subdued, size: 12)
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
    }

    var dominantSkill: Skill? {
        workout.attributions
            .max { $0.xp < $1.xp }
            .flatMap { Skill(rawValue: $0.skill) }
    }

    @ViewBuilder
    private var xpAmountView: some View {
        if workout.recoveryEnergyXP?.status == .pending {
            Text("PENDING")
                .font(IronroadStyle.houseFont(size: XPAmount.Size.large.points))
                .foregroundStyle(workout.recoveryEnergyXP?.colour ?? IronroadStyle.progress)
        } else {
            XPAmount(
                value: workout.totalXPIncludingMuscleMemory, size: .large, showsUnit: false,
                colour: workout.recoveryEnergyXP?.colour ?? IronroadStyle.progress
            )
        }
    }

    var xpCaption: String {
        workout.recoveryEnergyXP?.status == .pending ? "XP RECORDED" : "XP"
    }

    var metadata: String {
        let date = workout.endedAt.formatted(
            .dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()
        )
        var parts = [date, workout.countedLine].compactMap { $0 }

        if let startedAt = workout.startedAt {
            let seconds = max(0, workout.endedAt.timeIntervalSince(startedAt))
            if seconds >= 60 {
                parts.append(PhoneHomeDurationFormat.text(seconds))
            }
        }
        // An entry with no workout behind it is missing nothing.
        if !workout.detailsAvailable, ActivityReceipts.recordingApp(entryID: workout.id) == nil {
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
                IconAsset(.fist)
                    .frame(width: 27, height: 27)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(attribution.displayName.uppercased())
                        .font(IronroadStyle.gameFont(size: 12))
                        .lineLimit(1)
                        .foregroundStyle(IronroadStyle.cream)
                    Spacer(minLength: 2)
                    XPAmount(value: attribution.xp, size: .small)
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
                IconAsset(.logBook)
                    .frame(width: 30, height: 30)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(IronroadStyle.gameFont(size: 14))
                    .foregroundStyle(IronroadStyle.cream)
                Text(message)
                    .ironroadText(.body)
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

struct PhoneHomeNotice: View {
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(verbatim: "!")
                .ironroadText(.number)
                .foregroundStyle(IronroadStyle.lagging)
            Text(message)
                .ironroadText(.body)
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

enum PhoneHomeConnectionState {
    case loading
    case updated(Date)
    case cached(Date)
    case offline
    case notConfigured
}

struct PhoneHomeConnectionBadge: View {
    let state: PhoneHomeConnectionState
    var textSize: CGFloat = 12

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(colour)
                .frame(width: 6, height: 6)
            SectionLabel(label, colour: IronroadStyle.cream, size: textSize)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(IronroadStyle.inset)
        .clipShape(Capsule())
        .overlay {
            Capsule().stroke(colour.opacity(0.55), lineWidth: 1)
        }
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
