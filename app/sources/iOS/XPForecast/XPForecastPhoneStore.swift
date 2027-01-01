import Foundation
import IronroadCore
import Observation

/// On for players since 4 October 2026; the server has its own switch
/// (`IRONROAD_XP_FORECAST`). The `ironroad.xpForecastEnabled` default set to
/// false turns it off on one phone. UI test runs (`--ironroad-ui-smoke`) keep
/// the Home they were written against unless they pass
/// `--ironroad-xp-forecast`.
enum XPForecastFeature {
    static let launchArgument = "--ironroad-xp-forecast"
    static let defaultsKey = "ironroad.xpForecastEnabled"
    static let uiSmokeArgument = "--ironroad-ui-smoke"

    static func isEnabled(arguments: [String] = ProcessInfo.processInfo.arguments,
                          defaults: UserDefaults = .standard) -> Bool {
        if arguments.contains(launchArgument) { return true }
        if let stored = defaults.object(forKey: defaultsKey) as? Bool { return stored }
        return !arguments.contains(uiSmokeArgument)
    }
}

/// The phone's XP Forecast state: the week and month on show, the saved
/// plans, the routine library and the day being planned.
///
/// Every request is stamped with the connection scope and a generation
/// number, and its result is dropped if either has moved on, so a slow
/// answer for an old week, day or account never overwrites a newer one.
/// Planning goes to the server, which writes only plans: nothing here
/// awards XP, spends Energy or touches Atrophy.
@MainActor
@Observable
final class XPForecastPhoneStore {
    struct Connection: Equatable {
        let baseURL: URL
        let readKey: String
        let writeKey: String?
        /// `RecoveryEnergyScopeIdentity`: one per server and credential.
        let scope: String
    }

    enum Load: Equatable {
        case idle
        case loading
        case failed(String)
        case ready
    }

    private(set) var connection: Connection?
    /// Today's Energy tier, which every estimate is worked out at.
    var energy: RecoveryEnergyXPTier? {
        didSet { if oldValue != energy { askForReread() } }
    }
    let calendar: XPForecastCalendar
    let timeZone: TimeZone

    // The week strip, on Home and on the planning screen.
    var weekOffset = 0
    var selectedDay: Date?
    /// The week on show, or nil until it has been read.
    private(set) var week: XPForecastPayload?
    private(set) var weekLoad: Load = .idle
    /// The current week, kept while the strip pages elsewhere, so Your
    /// progress always speaks about now.
    private(set) var thisWeek: XPForecastPayload?
    /// How reading this week behind another one went.
    private var thisWeekLoad: Load = .idle
    /// This week could not be read again, so what is shown may be out of
    /// date until `retryMissedRead` gets through.
    private(set) var missesThisWeek = false

    // The Month view.
    var monthOffset = 0
    private(set) var month: XPForecastPayload?
    private(set) var monthLoad: Load = .idle

    private(set) var plans: [XPForecastPlanPayload] = []
    /// Counts the changes saved to the plan, so that an answer asked for
    /// before one never takes it back.
    @ObservationIgnored private var planChanges = 0
    /// Whether the server said that it had the last of them.
    @ObservationIgnored private var isLastChangeSaved = true
    /// The plans that took their routine's changes in, or may have, and what
    /// `planChanges` was then: `.max` until the server has answered.
    private var updates: [String: Int] = [:]
    /// What was read before the last change was saved, and not since. It
    /// stands until it is read again, and goes if it cannot be.
    private var outdated: Set<PartialKeyPath<XPForecastPhoneStore>> = []
    /// Each planned session in the newest forecast that had it. A page open on
    /// one stays with those figures once it is done, and is never taken back to
    /// an older forecast's. `changes` is what `planChanges` was when it was read,
    /// and `version` its routine's version in the plans held when it was asked
    /// for: its sets have the places of that one, or of a newer.
    private var lastReads: [String: (session: XPForecastSessionPayload, asOf: Date, changes: Int, version: String?)] = [:]
    /// The last change sent. The next one waits for it.
    @ObservationIgnored private var lastChange: Task<Bool, Never>?

    /// The player's own workouts with what each saves and levels up today, and
    /// what is planned, for Home. Nil until read, and when the server predates it.
    private(set) var holdingAnswer: HoldingWorkoutsPayload?
    var holding: [HoldingWorkout] { holdingAnswer?.workouts ?? [] }
    @ObservationIgnored private var holdingReads = 0

    // The routine picker, for the day being planned.
    private(set) var library: XPForecastRoutineLibraryPayload?
    /// The day `library` was read for.
    private(set) var libraryDate: Date?
    /// Counts the picker's reads: only the last one asked for is kept.
    @ObservationIgnored private var libraryReads = 0
    /// The day the last of them was for, and the last that had the server read
    /// the workout app again.
    @ObservationIgnored private var libraryDay: Date?
    @ObservationIgnored private var lastRefresh = 0
    private(set) var libraryLoad: Load = .idle
    /// Hevy is being asked for its routines.
    private(set) var isRefreshingLibrary = false
    /// What the last refresh brought, or why it brought nothing, for six seconds.
    private(set) var updateWords: String?
    @ObservationIgnored private var fadingUpdate: Task<Void, Never>?
    /// Hevy's IDs of the routines that came with the last update, here or in TRAIN.
    private(set) var newRoutineIDs: Set<String> = []
    /// TRAIN lists the same routines.
    @ObservationIgnored var onUpdate: (XPForecastRoutineLibraryPayload) -> Void = { _ in }
    var pickedRoutineIDs: Set<String> = []
    /// Sessions done in the last 90 days that can be planned again; nil
    /// until read, or when the server predates past sessions.
    private(set) var pastSessions: XPForecastPastSessionListPayload?
    var pickedPastSessionIDs: Set<String> = []
    /// Which routine folders the player has opened; remembered per player.
    private(set) var folderFolding: XPForecastFolderFolding
    /// How many adds are out. The iPad can start one while another is.
    private var adds = 0
    var isSaving: Bool { adds > 0 }
    var actionMessage: String?

    private var generation = 0
    private var rivalReads = 0
    private var rivalSchedule: RivalProfile?
    private var rivalExpiry = Date.distantPast
    @ObservationIgnored private weak var training: LiveWorkoutStore?

    func rivalDay(_ date: Date) -> RivalForecastDay? {
        guard let profile = rivalSchedule, let connection, today < rivalExpiry else { return nil }
        return RivalForecastDay(profile, date: date, today: today, calendar: calendar,
                                live: training?.trainingWithRival(in: connection.scope))
    }

    func followRivalSchedule(training: LiveWorkoutStore? = nil) async {
        self.training = training
        guard let connection else { return }
        rivalReads += 1
        let stamp = (generation, rivalReads)
        rivalSchedule = nil
        defer {
            if stamp == (generation, rivalReads) { rivalSchedule = nil }
        }
        while !Task.isCancelled && stamp == (generation, rivalReads) {
            let answer = try? await makeClient(connection).rivalForecast()
            guard !Task.isCancelled, stamp == (generation, rivalReads) else { return }
            let london = SkillWeeklyXP.calendar
            let expiry = london.date(byAdding: .day, value: 1, to: london.startOfDay(for: today))
            rivalExpiry = min(today.addingTimeInterval(300), expiry ?? .distantFuture)
            rivalSchedule = answer
            let seconds = max(1, rivalExpiry.timeIntervalSince(today))
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
        }
    }
    /// How many reads of the week on show are out.
    @ObservationIgnored private var weekReads = 0
    /// The Monday `weekOffset` counted from when the strip was last read.
    private var countedFrom: Date?
    /// Everything on show should be read again, by the pass that is running
    /// or once the first read is in.
    private var needsReread = false
    /// The one pass that reads again. The store owns it, so leaving a screen
    /// or letting go of a pull never cuts it short.
    private var rereading: Task<Void, Never>?
    private let defaults: UserDefaults
    private let now: () -> Date
    private let makeClient: (Connection) -> SkillsAPIClient

    init(timeZone: TimeZone = .current, defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init,
         makeClient: ((Connection) -> SkillsAPIClient)? = nil) {
        self.timeZone = timeZone
        self.calendar = XPForecastCalendar(timeZone: timeZone)
        self.defaults = defaults
        self.folderFolding = XPForecastFolderFolding(defaults: defaults, storageKey: nil)
        self.now = now
        self.makeClient = makeClient ?? { SkillsAPIClient(baseURL: $0.baseURL, readKey: $0.readKey, appWriteKey: $0.writeKey) }
    }

    var today: Date { now() }

    /// Switches to another connection (or none). Everything read under the
    /// old one is cleared at once, so nothing from one account shows under
    /// another.
    func configure(_ connection: Connection?) {
        guard connection != self.connection else { return }
        self.connection = connection
        generation += 1
        rivalSchedule = nil
        rereading?.cancel()
        rereading = nil
        needsReread = false
        missesThisWeek = false
        nudgeDestination = nil
        actionMessage = nil
        weekReads = 0
        week = nil
        thisWeek = nil
        month = nil
        plans = []
        holdingAnswer = nil
        library = nil
        libraryDate = nil
        libraryDay = nil
        say(update: nil)
        newRoutineIDs = []
        isRefreshingLibrary = false
        pickedRoutineIDs = []
        pastSessions = nil
        pickedPastSessionIDs = []
        outdated = []
        lastReads = [:]
        updates = [:]
        weekLoad = .idle
        thisWeekLoad = .idle
        monthLoad = .idle
        libraryLoad = .idle
        weekOffset = 0
        monthOffset = 0
        selectedDay = nil
        let scope = connection?.scope
        folderFolding = XPForecastFolderFolding(defaults: defaults,
                                                storageKey: scope.map { "ironroad.xpForecast.openFolders.\($0)" })
        isHomeBlockOpen = scope.map { defaults.bool(forKey: "ironroad.xpForecast.open.\($0)") } ?? false
        hasSeenReveal = scope.map { defaults.bool(forKey: "ironroad.xpForecast.revealSeen.\($0)") } ?? true
    }

    /// A read that fails keeps what was there: Home still shows what is in
    /// atrophy. Only the last one asked for is kept.
    func readHolding() async {
        guard let connection else { return }
        holdingReads += 1
        let stamp = (generation, holdingReads)
        guard let answer = try? await makeClient(connection).holdingWorkouts(
            plannedAt: plannedInstant(for: today), timeZone: timeZone.identifier, energy: energy), stamp == (generation, holdingReads) else { return }
        holdingAnswer = answer
    }

    /// Once Home has asked for it, it follows the plan as the week does.
    private func readHoldingAgain() async {
        if holdingReads > 0 { await readHolding() }
    }

    /// One of the player's own workouts, or one that is only in the plan.
    func holdingWorkout(id: String) -> HoldingWorkout? {
        holding.first { $0.id == id } ?? holdingAnswer?.planned?.first { $0.workout.id == id }?.workout
    }

    // MARK: Per-player remembered state

    /// Whether Home's XP Forecast block is open, remembered per player.
    var isHomeBlockOpen = false {
        didSet {
            guard let connection, oldValue != isHomeBlockOpen else { return }
            defaults.set(isHomeBlockOpen, forKey: "ironroad.xpForecast.open.\(connection.scope)")
        }
    }

    /// The reveal plays once, on the way out of the first week planned, per player.
    var hasSeenReveal = true {
        didSet {
            guard let connection, oldValue != hasSeenReveal else { return }
            defaults.set(hasSeenReveal, forKey: "ironroad.xpForecast.revealSeen.\(connection.scope)")
        }
    }

    /// Set once this device has put something in the player's plan, or may have.
    static func hasPlannedKey(scope: String) -> String { "ironroad.xpForecast.hasPlanned.\(scope)" }

    // MARK: Periods

    var weekDays: [XPForecastCalendar.Day] { calendar.week(containing: today, offset: weekOffset) }
    private var thisMonday: Date { calendar.week(containing: today)[0].start }
    var weekModel: XPForecastWeekModel {
        XPForecastWeekModel(payload: week, weekOffset: weekOffset, today: today, calendar: calendar)
    }
    var homeModel: XPForecastHomeModel? {
        thisWeek.map { XPForecastHomeModel(payload: $0, today: today, calendar: calendar) }
    }
    var monthModel: XPForecastMonthModel {
        XPForecastMonthModel(payload: month, monthOffset: monthOffset, today: today, calendar: calendar)
    }

    /// The selected tile, defaulting to today in this week or the first
    /// planned day in another.
    var selectedTile: XPForecastWeekModel.Tile? {
        let model = weekModel
        if let selectedDay, let tile = model.tiles.first(where: { $0.day.start == calendar.day(containing: selectedDay).start }) {
            return tile
        }
        return model.tiles.first(where: \.isToday)
            ?? model.tiles.first { !$0.sessions.isEmpty }
            ?? model.tiles.first
    }

    // MARK: Opening from a nudge

    /// Where a tapped planner nudge lands once Home's block is open on its
    /// week: the session it names, or the day to plan a slipped one into.
    enum NudgeDestination: Hashable, Identifiable {
        case session(planID: String)
        case plan(day: Date)
        var id: Self { self }
    }

    var nudgeDestination: NudgeDestination?

    /// Opens Home's block on the nudge's week and day; the week ahead stops
    /// there, the others go on to the screen they name.
    func open(_ nudge: XPForecastNudgePushPayload) async {
        let parts = nudge.day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, connection != nil,
              let day = calendar.calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        else { return }
        isHomeBlockOpen = true
        // A page an earlier nudge opened may be of another week.
        nudgeDestination = nil
        await showWeek(offset: calendar.weekOffset(of: day, from: today), selecting: day)
        // Another nudge was tapped meanwhile, and that one opens.
        guard !Task.isCancelled else { return }
        switch nudge.nudge {
        case .weekAhead:
            break
        case .trainingDay, .powerDay:
            nudgeDestination = nudge.planID.flatMap { id in
                week?.sessions.contains { $0.planID == id } == true ? .session(planID: id) : nil
            }
        case .sessionSlipped:
            nudgeDestination = calendar.canPlan(calendar.day(containing: day), today: today) ? .plan(day: day) : nil
        }
    }

    func showWeek(offset: Int, selecting day: Date? = nil) async {
        weekOffset = offset
        selectedDay = day
        await refreshWeek()
    }

    func showMonth(offset: Int) async {
        monthOffset = offset
        await refreshMonth()
    }

    func refreshWeek() async { await readWeekOnShow() }

    /// Home's first read, unless one is out already.
    func readWeekIfNeeded() async {
        if week == nil, weekReads == 0 { await refreshWeek() }
    }

    /// The store owns the read of the week on show: it goes on when the
    /// screen that asked for it goes away.
    private func readWeekOnShow() async {
        let stamp = generation
        weekReads += 1
        await Task {
            guard stamp == generation else { return }
            await readWeek()
            guard stamp == generation else { return }
            weekReads -= 1
            // Something changed while the first read was out.
            if needsReread, rereading == nil { await startPass().value }
        }.value
    }

    @discardableResult
    private func readWeek() async -> Bool {
        let days = weekDays
        guard let first = days.first, let last = days.last else { return false }
        // Another week's answer has no place under this one's name.
        if week?.from != first.start {
            week = thisWeek?.from == first.start ? thisWeek : nil
            if outdated.contains(\.thisWeek) { outdated.insert(\.week) } else { outdated.remove(\.week) }
        }
        countedFrom = thisMonday
        let stamp = generation, askedWith = plans
        let isUpToDate = await load(from: first.start, to: calendar.end(of: last), into: \.week, state: \.weekLoad,
                                    current: { [weak self] in self?.weekDays.first?.start })
        guard stamp == generation else { return false }
        if weekOffset == 0, let week, week.from == first.start, !Self.isOutdated(week, by: thisWeek) {
            thisWeek = week
            if !outdated.contains(\.week) { outdated.remove(\.thisWeek) }
        }
        if week == nil {
            // The page a nudge opened would stand empty.
            if case .session = nudgeDestination { nudgeDestination = nil }
            // This week has gone, and from Your progress with it.
            if weekOffset == 0, thisWeek?.from == first.start {
                thisWeek = nil
                thisWeekLoad = weekLoad
                outdated.remove(\.thisWeek)
                missesThisWeek = true
            }
        }
        await refreshPlans()
        if isUpToDate, !outdated.contains(\.week) { settleVersions(askedWith: askedWith) }
        return isUpToDate
    }

    /// The plans are read right after the week. A session that is new to them
    /// was read in the version they name now. One whose version has moved on
    /// was updated on another device, so its week is read once more: which of
    /// the two its sets are in is not known.
    private func settleVersions(askedWith held: [XPForecastPlanPayload]) {
        for id in week?.sessions.map(\.planID) ?? [] {
            guard let version = plan(id: id)?.sourceRevision else { continue }
            if let before = held.first(where: { $0.id == id })?.sourceRevision {
                if before != version { needsReread = true }
            } else if lastReads[id]?.version == nil {
                lastReads[id]?.version = version
            }
        }
    }

    /// This week, read behind another one that is on show.
    private func readThisWeek() async -> Bool {
        let days = calendar.week(containing: today)
        return await load(from: days[0].start, to: calendar.end(of: days[6]), into: \.thisWeek, state: \.thisWeekLoad,
                          current: { days[0].start })
    }

    func refreshMonth() async { await Task { await readMonth() }.value }

    @discardableResult
    private func readMonth() async -> Bool {
        let days = calendar.month(containing: today, offset: monthOffset)
        guard let first = days.first, let last = days.last else { return false }
        if month?.from != first.start { month = nil }
        return await load(from: first.start, to: calendar.end(of: last), into: \.month, state: \.monthLoad,
                          current: { [weak self] in
                              guard let self else { return nil }
                              return self.calendar.month(containing: self.today, offset: self.monthOffset).first?.start
                          })
    }

    // MARK: Reading again

    /// Reads everything on show again. Each forecast replays the player's
    /// whole history on the server, so nothing asks for this on a timer:
    /// only a change to the player's progress, Energy tier, outfit or waiting
    /// shake, coming back to the app, a pull and a new day. Before Home's
    /// first read it does nothing.
    func refreshShown() async { await askForReread()?.value }

    /// Makes up for a re-read of this week that failed. Only this week: one
    /// the player has paged to is never tried again by itself.
    func retryMissedRead() async {
        guard missesThisWeek, rereading == nil else { return }
        await startPass().value
    }

    /// Reads again when the player's progress moves, and tries a missed read
    /// again after each of the coordinator's passes.
    func follow(_ coordinator: PhoneWorkoutRefreshCoordinator) {
        coordinator.onProgressionChanged = { [weak self] in Task { await self?.refreshShown() } }
        coordinator.onCycleFinished = { [weak self] in Task { await self?.retryMissedRead() } }
    }

    @discardableResult
    private func askForReread() -> Task<Void, Never>? {
        guard connection != nil, weekLoad != .idle else { return nil }
        needsReread = true
        // The first read is still out: `readWeekOnShow` reads again after it.
        if week == nil, weekReads > 0, rereading == nil { return nil }
        return startPass()
    }

    /// Starts the pass, or joins the one that is running, which goes round
    /// again for anything asked meanwhile.
    private func startPass() -> Task<Void, Never> {
        if let rereading { return rereading }
        let stamp = generation
        let pass = Task {
            repeat {
                guard stamp == generation else { return }
                let everything = needsReread
                needsReread = false
                await readAgain(everything: everything)
            } while needsReread
            if stamp == generation { rereading = nil }
        }
        rereading = pass
        return pass
    }

    /// Everything on show, or only this week to make up for a missed read.
    private func readAgain(everything: Bool) async {
        let stamp = generation
        if let countedFrom, countedFrom != thisMonday {
            // Monday has come: the strip starts again on the new week.
            week = nil
            thisWeek = nil
            weekOffset = 0
            selectedDay = nil
            if case .session = nudgeDestination { nudgeDestination = nil }
        }
        let showsThisWeek = weekOffset == 0
        var isUpToDate = false
        if showsThisWeek || everything { isUpToDate = await readWeek() }
        guard stamp == generation else { return }
        if !showsThisWeek { isUpToDate = await readThisWeek() }
        guard stamp == generation else { return }
        missesThisWeek = !isUpToDate
        if case .session(let planID) = nudgeDestination,
           week?.sessions.contains(where: { $0.planID == planID }) != true {
            nudgeDestination = nil
        }
        if everything, monthLoad != .idle { await readMonth() }
        guard everything, stamp == generation else { return }
        await readHoldingAgain()
    }

    /// Whether `answer` was worked out before the one held for its period.
    private static func isOutdated(_ answer: XPForecastPayload, by held: XPForecastPayload?) -> Bool {
        guard let held, held.from == answer.from else { return false }
        return held.asOf > answer.asOf
    }

    /// True once the period holds this read's answer or a newer one. An answer
    /// asked for before a change was saved is dropped: the change does a read
    /// of its own.
    @discardableResult
    private func load(from: Date, to: Date, into target: ReferenceWritableKeyPath<XPForecastPhoneStore, XPForecastPayload?>,
                      state: ReferenceWritableKeyPath<XPForecastPhoneStore, Load>,
                      current: @escaping () -> Date?) async -> Bool {
        guard let connection else { self[keyPath: state] = .failed(Self.notConnected); return false }
        let stamp = (generation, planChanges), held = plans
        if self[keyPath: target] == nil { self[keyPath: state] = .loading }
        do {
            let payload = try await makeClient(connection).xpForecast(
                from: from, to: to, timeZone: timeZone.identifier, energy: energy)
            guard stamp == (generation, planChanges), connection == self.connection else { return false }
            // The player may have paged to another period meanwhile: only
            // the period now on show is kept.
            guard current() == from, payload.from == from else { return false }
            if Self.isOutdated(payload, by: self[keyPath: target]) { return true }
            self[keyPath: target] = payload
            for session in payload.sessions where lastReads[session.planID].map({ $0.asOf <= payload.asOf }) ?? true {
                lastReads[session.planID] = (session, payload.asOf, planChanges, held.first { $0.id == session.planID }?.sourceRevision)
            }
            self[keyPath: state] = .ready
            outdated.remove(target)
            return true
        } catch {
            guard stamp == (generation, planChanges), current() == from else { return false }
            if outdated.remove(target) != nil, self[keyPath: target] != nil {
                self[keyPath: target] = nil
                self[keyPath: state] = .failed("\(isLastChangeSaved ? "Your plan was saved, but the" : "The") \(target == \.month ? "month" : "week") could not be read again.")
            } else {
                self[keyPath: state] = .failed(Self.message(error))
            }
            return false
        }
    }

    func refreshPlans() async {
        guard let connection else { return }
        let stamp = (generation, planChanges)
        do {
            let list = try await makeClient(connection).xpForecastPlans()
            guard stamp == (generation, planChanges) else { return }
            plans = list.plans
            // Planned on another of the player's devices, which played the reveal.
            // What is still being added here may be among them already.
            if !isSaving, !plans.isEmpty, !defaults.bool(forKey: Self.hasPlannedKey(scope: connection.scope)) { hasSeenReveal = true }
        } catch {
            // Plans also arrive inside each forecast; a failed list read
            // leaves the last good one in place.
        }
    }

    // MARK: Planning a day

    /// What the list of routines is worked out for: the chosen day, or today
    /// when that one is over and nothing can be added to it. It is the start of
    /// a day, never the time now: a page that reads again when it changes would
    /// otherwise never stop reading.
    var dayToPlan: Date {
        guard let chosen = selectedTile?.day, calendar.canPlan(chosen, today: today) else { return calendar.day(containing: today).start }
        return chosen.start
    }

    /// The instant a routine added to `day` is planned for: 18:00 local, or
    /// the next minute if today is already past that.
    func plannedInstant(for day: Date) -> Date {
        let start = calendar.day(containing: day).start
        let evening = calendar.calendar.date(byAdding: .hour, value: 18, to: start) ?? start
        let soon = today.addingTimeInterval(60)
        return evening > soon ? evening : max(soon, start)
    }

    /// `isFirst` is a refresh the player did not ask for, whose routines are all new.
    func loadLibrary(for day: Date, refresh: Bool, isFirst: Bool = false) async {
        guard let connection else { libraryLoad = .failed(Self.notConnected); return }
        libraryReads += 1
        libraryDay = day
        if refresh {
            lastRefresh = libraryReads
            isRefreshingLibrary = true
        }
        let stamp = (generation, libraryReads)
        let week = calendar.week(containing: day)
        if library == nil || refresh { libraryLoad = .loading }
        do {
            let payload = try await makeClient(connection).xpForecastRoutines(
                plannedAt: plannedInstant(for: day), weekStart: week.first?.start,
                weekEnd: week.last.map { calendar.end(of: $0) }, timeZone: timeZone.identifier,
                energy: energy, refresh: refresh)
            if refresh, stamp == (generation, lastRefresh) {
                isRefreshingLibrary = false
                if !isFirst {
                    updated(payload)
                    say(update: WorkoutLogCopy.update(payload))
                    onUpdate(payload)
                }
            }
            guard stamp == (generation, libraryReads) else {
                if refresh, stamp == (generation, lastRefresh) { await takeIn(payload) }
                return
            }
            library = payload
            // The row to untick is gone with the routine.
            if payload.fetchedAt != nil { pickedRoutineIDs.formIntersection(payload.folders.flatMap(\.routines).map(\.id)) }
            libraryDate = day
            libraryLoad = .ready
            if !payload.folders.isEmpty {
                folderFolding.prune(keeping: Set(payload.folders.map { XPForecastFolderFolding.key(forFolderID: $0.folderID) })
                    .union([XPForecastFolderFolding.pastSessionsKey]))
            }
            // A plan is told apart from its routine by the list as last read.
            if refresh { await refreshPlansAndSets() }
            await loadPastSessions(for: day, stamp: stamp)
            // Never read: read it now, once.
            if payload.fetchedAt == nil, payload.problem == nil, !refresh {
                await loadLibrary(for: day, refresh: true, isFirst: true)
            }
        } catch {
            if refresh, stamp == (generation, lastRefresh) { isRefreshingLibrary = false }
            guard stamp == (generation, libraryReads) else { return }
            libraryLoad = .failed(Self.message(error))
            // With no list, its place says so.
            if refresh, library != nil { say(update: Self.message(error)) }
        }
    }

    /// TRAIN refreshes the same library, and the rows here say the same of it.
    func updated(_ library: XPForecastRoutineLibraryPayload) {
        if let update = library.update { newRoutineIDs = Set(update.added) }
    }

    private func say(update words: String?) {
        fadingUpdate?.cancel()
        updateWords = words
        guard words != nil else { return }
        fadingUpdate = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(6)) } catch { return }
            self?.updateWords = nil
        }
    }

    /// The routines are up to date on the server, but another day was chosen or
    /// something planned while they were read. That read had the list from
    /// before, so it is made once more, for the day it was for.
    private func takeIn(_ refreshed: XPForecastRoutineLibraryPayload) async {
        guard let libraryDay else { return }
        let stamp = generation
        await loadLibrary(for: libraryDay, refresh: false)
        await refreshPlansAndSets()
        // Only the refresh says that the workout app could not be read.
        guard stamp == generation, let problem = refreshed.problem, let list = library else { return }
        library = .init(fetchedAt: list.fetchedAt, problem: problem, folders: list.folders, weekXP: list.weekXP,
                        weekKinetics: list.weekKinetics, weekKineticsRemainderXP: list.weekKineticsRemainderXP, takesExercises: list.takesExercises,
                        takesLifts: list.takesLifts)
    }

    /// A plan that another device has updated from its routine may have its
    /// sets in other places than the forecast on show, which is read again then.
    private func refreshPlansAndSets() async {
        await refreshPlans()
        if plans.contains(where: { holds(planID: $0.id) && $0.sourceRevision != versionRead(planID: $0.id) }) { askForReread() }
    }

    /// Past sessions are offered beside the routines. A server from before
    /// them, or a failed read, leaves the group out; routines still work.
    private func loadPastSessions(for day: Date, stamp: (Int, Int)) async {
        guard let connection else { return }
        let week = calendar.week(containing: day)
        let payload = try? await makeClient(connection).xpForecastPastSessions(
            plannedAt: plannedInstant(for: day), weekStart: week.first?.start,
            weekEnd: week.last.map { calendar.end(of: $0) }, timeZone: timeZone.identifier, energy: energy)
        guard stamp == (generation, libraryReads) else { return }
        if let payload { pastSessions = payload }
        let listed = Set(pastSessions?.sessions.map(\.id) ?? [])
        pickedPastSessionIDs.formIntersection(listed)
    }

    func toggleFolder(_ key: String) { folderFolding.toggle(key) }

    /// What is ticked for the week, whichever of the two lists it is in.
    var ticked: Set<ChooserPick> {
        get { Set(pickedRoutineIDs.map(ChooserPick.routine) + pickedPastSessionIDs.map(ChooserPick.pastSession)) }
        set {
            pickedRoutineIDs = Set(newValue.compactMap { if case .routine(let id) = $0 { id } else { nil } })
            pickedPastSessionIDs = Set(newValue.compactMap { if case .pastSession(let id) = $0 { id } else { nil } })
        }
    }

    var hasPicked: Bool { !ticked.isEmpty }

    /// Ticks a row, or takes its tick off.
    func tick(_ pick: ChooserPick) { ticked.formSymmetricDifference([pick]) }

    /// The list for `day`: the routines, the past sessions, and what the ticked ones add to its week.
    /// `home` is TRAIN's, which has the levels in reach.
    func chooser(for day: Date, matching search: String = "", home: TrainHomePayload? = nil) -> ChooserModel {
        // Another week's total has no place under this one's name.
        let isItsWeek = libraryDate.map { calendar.week(containing: $0).first?.start == calendar.week(containing: day).first?.start } == true
        let shown = library.map {
            isItsWeek ? $0 : XPForecastRoutineLibraryPayload(fetchedAt: $0.fetchedAt, problem: $0.problem, folders: $0.folders, weekXP: nil, weekKinetics: nil,
                                                             takesExercises: $0.takesExercises, takesLifts: $0.takesLifts)
        }
        return ChooserModel(way: .planning(day: day), home: home, library: shown, past: pastSessions, ticked: ticked, search: search,
                            newIDs: newRoutineIDs, week: planned(inWeekOf: day), now: today, calendar: calendar)
    }

    /// When each routine and past session is still planned for in that week, by its ID. Nothing
    /// while another week is on show.
    private func planned(inWeekOf day: Date) -> [String: [Date]] {
        let tiles = weekModel.tiles, start = calendar.day(containing: day).start
        guard tiles.contains(where: { $0.day.start == start }) else { return [:] }
        var dates: [String: [Date]] = [:]
        for session in tiles.flatMap(\.sessions) {
            if let id = session.routineID { dates[id, default: []].append(session.plannedAt) }
        }
        return dates
    }

    /// Nil while what was read last is for another day of the week.
    var libraryForToday: XPForecastRoutineLibraryPayload? {
        libraryDate.map { calendar.day(containing: $0) == calendar.day(containing: today) } == true ? library : nil
    }

    /// A routine was changed here, and the server has it: what it pays may be another figure.
    func routinesWereSaved() {
        guard let libraryDay else { return }
        Task { await loadLibrary(for: libraryDay, refresh: false) }
    }

    /// Saves one plan per ticked routine and past session on `day`, and reads
    /// the week they went into. Returns what to say if not every one was
    /// saved, for once the picker has gone: an alert does not show behind it.
    @discardableResult
    func addPicked(to day: Date) async -> String? {
        await add(routineIDs: pickedRoutineIDs, pastSessionIDs: pickedPastSessionIDs, to: day) { _ in
            pickedRoutineIDs = []
            pickedPastSessionIDs = []
            selectedDay = day
        }
    }

    /// The same for these alone, on a page where the list stays in view. What
    /// was refused stays ticked, to try again, and so does anything else, even
    /// one of these ticked since; the player may be on another day by the time
    /// they are in. One whose answer was lost may be in the plan by now, and
    /// would go in twice.
    @discardableResult
    func add(routineIDs: Set<String>, pastSessionIDs: Set<String>, to day: Date) async -> String? {
        let ticked = pickedRoutineIDs.intersection(routineIDs), tickedPast = pickedPastSessionIDs.intersection(pastSessionIDs)
        return await add(routineIDs: routineIDs, pastSessionIDs: pastSessionIDs, to: day) { refused in
            pickedRoutineIDs.subtract(ticked.subtracting(refused.compactMap(\.routineID)))
            pickedPastSessionIDs.subtract(tickedPast.subtracting(refused.compactMap(\.pastSessionID)))
        }
    }

    private func add(routineIDs: Set<String>, pastSessionIDs: Set<String>, to day: Date,
                     whenAnswered: (_ refused: [XPForecastPlanCreateRequest]) -> Void) async -> String? {
        let plannedAt = plannedInstant(for: day), timeZone = timeZone.identifier
        return await add(routineIDs.sorted().map {
            XPForecastPlanCreateRequest(routineID: $0, plannedAt: plannedAt, timeZone: timeZone)
        } + pastSessionIDs.sorted().map {
            XPForecastPlanCreateRequest(pastSessionID: $0, plannedAt: plannedAt, timeZone: timeZone)
        }, whenAnswered: whenAnswered)
    }

    /// Plans an exercise by itself on `day`. Returns what to say if it was not saved.
    @discardableResult
    func add(_ exercise: PlannedExercisePayload, to day: Date) async -> String? {
        await add(XPForecastPlanCreateRequest(exercise: exercise, plannedAt: plannedInstant(for: day), timeZone: timeZone.identifier), to: day)
    }

    /// The same of one lift, which the server gives last time's sets.
    @discardableResult
    func add(lift templateID: String, to day: Date) async -> String? {
        await add(XPForecastPlanCreateRequest(templateID: templateID, plannedAt: plannedInstant(for: day), timeZone: timeZone.identifier), to: day)
    }

    private func add(_ request: XPForecastPlanCreateRequest, to day: Date) async -> String? {
        await add([request]) { refused in
            if refused.isEmpty { selectedDay = day }
        }
    }

    private func add(_ requests: [XPForecastPlanCreateRequest], whenAnswered: (_ refused: [XPForecastPlanCreateRequest]) -> Void) async -> String? {
        guard let connection, !requests.isEmpty else { return nil }
        let stamp = generation
        adds += 1
        defer { adds -= 1 }
        let client = makeClient(connection)
        var added = false, isCertain = true, refused: [XPForecastPlanCreateRequest] = [], reason: String?
        for request in requests {
            do {
                _ = try await client.createXPForecastPlan(request)
                added = true
            } catch {
                if Self.isRefusal(error) { refused.append(request) } else { isCertain = false }
                reason = if case SkillsAPIError.server(status: 404) = error {
                    "That \(request.routineID == nil ? "session" : "routine") is no longer in your list."
                } else {
                    Self.message(error)
                }
            }
        }
        if added || !isCertain { defaults.set(true, forKey: Self.hasPlannedKey(scope: connection.scope)) }
        guard stamp == generation else { return nil }
        whenAnswered(refused)
        if added {
            noteChange()
            let change = planChanges
            async let holding: Void = readHoldingAgain()
            await readWeekOnShow()
            await holding
            Task { await readTheRest(since: change) }
        } else {
            // Nothing to wait for, but the server may have taken more than it said.
            askForReread()
        }
        guard let reason, stamp == generation else { return nil }
        let result = switch (added, isCertain) {
        case (true, true): "Not everything was added."
        case (true, false): "Some of it may not have been added."
        case (false, true): "Nothing was added."
        case (false, false): "It may not have been added."
        }
        return "\(result) \(reason)"
    }

    func remove(planID: String) async {
        await change { client in
            try await client.deleteXPForecastPlan(id: planID)
            return { $0.removeAll { $0.id == planID } }
        }
    }

    /// Sets a planned exercise to another target. The server changes no plan's
    /// exercise, so a new one is put in its place, and only then is the old one
    /// taken out: at worst the day has them both, and never neither.
    func replan(_ exercise: PlannedExercisePayload, planID: String) async {
        await change { [self] client in
            guard let old = try await client.xpForecastPlans().plans.first(where: { $0.id == planID }) else { throw PlanIsGone() }
            // Its hour may have gone by, on a day that has not.
            let plannedAt = max(old.plannedAt, plannedInstant(for: old.plannedAt))
            let new = try await client.createXPForecastPlan(.init(exercise: exercise, plannedAt: plannedAt, timeZone: old.timeZone))
            do {
                try await client.deleteXPForecastPlan(id: planID)
            } catch {
                // With no answer the old one may be out already, and the new one is all there is.
                if Self.isRefusal(error) { try? await client.deleteXPForecastPlan(id: new.id) }
                throw error
            }
            return { plans in
                plans.removeAll { $0.id == planID }
                plans.append(new)
            }
        }
    }

    /// What an exercise by itself would add on `day`. Nil where that cannot be read.
    func estimate(_ exercise: PlannedExercisePayload, on day: Date) async -> XPForecastRoutineEstimatePayload? {
        guard let connection else { return nil }
        return try? await makeClient(connection).xpForecastExercise(exercise, plannedAt: plannedInstant(for: day), timeZone: timeZone.identifier, energy: energy)
    }

    /// Moves a plan to another day, keeping its overrides.
    func move(planID: String, to day: Date) async {
        let instant = plannedInstant(for: day)
        await update(planID) { ($0.overrides, instant) }
    }

    /// Saves set changes for this plan only; the routine itself never
    /// changes. They go to the account they were made for, which need not be
    /// the one connected by the time their page closes. `version` is what
    /// `versionRead` was when the page took its sets. `whenAnswered` hears
    /// as soon as it is known whether the plan has them now.
    func save(_ edit: XPForecastSetEdit, planID: String, version: String? = nil, for owner: Connection? = nil,
              whenAnswered: @escaping (_ isSaved: Bool) -> Void = { _ in }) async {
        let version = version ?? versionRead(planID: planID)
        await update(planID, for: owner, whenAnswered: whenAnswered) { plan in
            guard version == nil || plan.sourceRevision == version else { throw PlanWasUpdated() }
            return (edit.applied(to: plan.overrides), plan.plannedAt)
        }
    }

    /// Takes the routine's newer version into the plan ("Update").
    func refreshSource(planID: String) async {
        await update(planID, refreshSource: true) { ($0.overrides, $0.plannedAt) }
    }

    /// Whether the plan is taking its routine's changes in, and its session
    /// has not been read again since. The sets last read have the places they
    /// had before, and a change to one would be saved to another. One that is
    /// done or gone by then is waited for only until all on show has been read.
    func isUpdating(planID: String) -> Bool {
        guard let change = updates[planID], (lastReads[planID]?.changes ?? 0) < change else { return false }
        return change == .max || unread != nil || showsOutdated
    }

    /// Whether anything on show was read before the last change was saved.
    private var showsOutdated: Bool {
        (week != nil && outdated.contains(\.week)) || (thisWeek != nil && outdated.contains(\.thisWeek))
            || (month != nil && outdated.contains(\.month))
    }

    private struct PlanIsGone: Error {}
    private struct PlanWasUpdated: Error {}

    private func update(_ planID: String, for owner: Connection? = nil, refreshSource: Bool = false,
                        whenAnswered: @escaping (Bool) -> Void = { _ in },
                        _ values: @escaping (XPForecastPlanPayload) throws -> (overrides: [XPForecastOverridePayload], plannedAt: Date)) async {
        await change(for: owner, updating: refreshSource ? planID : nil, whenAnswered: whenAnswered) { client in
            // The whole plan is sent, so it is read first: another of the
            // player's devices may have changed it since this one read it.
            guard let plan = try await client.xpForecastPlans().plans.first(where: { $0.id == planID }) else { throw PlanIsGone() }
            let new = try values(plan)
            let saved: XPForecastPlanPayload
            do {
                saved = try await client.updateXPForecastPlan(id: planID, .init(
                    plannedAt: new.plannedAt, timeZone: plan.timeZone, overrides: new.overrides, refreshSource: refreshSource))
            } catch SkillsAPIError.server(status: 404) {
                throw PlanIsGone()
            }
            return { plans in
                if let index = plans.firstIndex(where: { $0.id == planID }) { plans[index] = saved } else { plans.append(saved) }
            }
        }
    }

    /// Sends one change to the saved plans, once the change before it is in,
    /// so each starts from the plan as the last one left it. `send` answers
    /// with what the change makes of `plans`. `updating` is the plan that takes
    /// its routine's changes in by it.
    private func change(for owner: Connection? = nil, updating planID: String? = nil, whenAnswered: @escaping (Bool) -> Void = { _ in },
                        _ send: @escaping (SkillsAPIClient) async throws -> (inout [XPForecastPlanPayload]) -> Void) async {
        // The same account may have a new key since, and be refused with the old one.
        let isSameAccount = owner?.scope == connection?.scope
        guard let connection = isSameAccount ? connection : owner ?? connection else { return }
        let stamp = generation, earlier = lastChange
        if let planID { updates[planID] = .max }
        let change = Task {
            _ = await earlier?.value
            do {
                let apply = try await send(makeClient(connection))
                whenAnswered(true)
                guard stamp == generation, connection == self.connection else { return true }
                noteChange()
                apply(&plans)
                if let planID { updates[planID] = planChanges }
                return true
            } catch {
                let isRefusal = Self.isRefusal(error)
                if isRefusal { whenAnswered(false) }
                guard stamp == generation, connection == self.connection else { return false }
                if let planID {
                    if isRefusal {
                        updates[planID] = nil
                    } else {
                        // The server may have the new version, and with it other places.
                        noteChange(isSaved: false)
                        plans.removeAll { $0.id == planID }
                        updates[planID] = planChanges
                    }
                }
                actionMessage = "That change \(isRefusal ? "wasn't" : "may not have been") saved. " + Self.message(error)
                return false
            }
        }
        lastChange = change
        let isSaved = await change.value
        guard stamp == generation, connection == self.connection else { return }
        // The plan on the server is not the one on show, or may not be.
        guard isSaved else { return await refreshShown() }
        let changes = planChanges
        async let holding: Void = readHoldingAgain()
        await readWeekOnShow()
        await holding
        await readTheRest(since: changes)
    }

    /// The plan is no longer the one that anything on show was read from, or
    /// may not be.
    private func noteChange(isSaved: Bool = true) {
        planChanges += 1
        isLastChangeSaved = isSaved
        outdated = [\.week, \.thisWeek, \.month]
    }

    /// Reads what a change made out of date besides the week on show: the
    /// month once it has been opened, and this week, which Your progress
    /// speaks from, behind another one. A later change does it for both.
    private func readTheRest(since change: Int) async {
        guard change == planChanges else { return }
        if monthLoad != .idle, outdated.contains(\.month) { await refreshMonth() }
        guard change == planChanges, outdated.contains(\.thisWeek) else { return }
        if rereading != nil { needsReread = true } else { _ = startPass() }
    }

    /// Whether the server has answered that it changed nothing. After any
    /// other failure the change may be saved, and only its answer lost.
    private static func isRefusal(_ error: any Error) -> Bool {
        switch error {
        case is PlanIsGone, is PlanWasUpdated, is XPForecastPlanIsFull, is XPForecastRoutineIsGone, SkillsAPIError.invalidRequest,
             SkillsAPIError.unauthorised, SkillsAPIError.conflict, SkillsAPIError.writeNotConfigured: true
        case SkillsAPIError.server(let status): (400..<500).contains(status)
        default: false
        }
    }

    /// With `planID` it is that plan, done on `day` in place of its own.
    func routineDetail(routineID: String?, planID: String? = nil, pastSessionID: String?, day: Date) async throws -> XPForecastRoutineDetailPayload {
        guard let connection else { throw SkillsAPIError.notConfigured }
        return try await makeClient(connection).xpForecastRoutine(
            routineID: routineID, planID: planID, pastSessionID: pastSessionID, plannedAt: plannedInstant(for: day),
            timeZone: timeZone.identifier, energy: energy)
    }

    func plan(id: String) -> XPForecastPlanPayload? { plans.first { $0.id == id } }

    /// A planned session as last read, in whichever forecast that was. No
    /// forecast holds it any more once it is done.
    func session(planID: String) -> XPForecastSessionPayload? { lastReads[planID]?.session }

    /// The version of its routine that a plan's sets were last read in, which
    /// gives them their places. The plan on hand may have a newer one.
    func versionRead(planID: String) -> String? { lastReads[planID]?.version }

    /// The set changes in a plan, when its session was last read before the
    /// newest of them was saved: that forecast is still without them, or has
    /// some that Reset took away. Nil once it has been worked out again.
    func changesNotWorkedOut(planID: String) -> [XPForecastOverridePayload]? {
        // Read first, so that a page watching the session hears of a new plan.
        let changes = plan(id: planID)?.overrides
        return lastReads[planID]?.changes == planChanges ? nil : changes
    }

    /// Whether a forecast on hand has the planned session in it.
    func holds(planID: String) -> Bool {
        [week, thisWeek, month].contains { $0?.sessions.contains { $0.planID == planID } == true }
    }

    /// A period that was asked for and is not held: how reading it goes, and
    /// how to read it again. A session no forecast holds may be in it.
    var unread: (load: Load, retry: @MainActor () async -> Void)? {
        if week == nil, weekLoad != .idle { return (weekLoad, refreshWeek) }
        if thisWeek == nil, thisWeekLoad != .idle { return (thisWeekLoad, retryMissedRead) }
        if month == nil, monthLoad != .idle { return (monthLoad, refreshMonth) }
        return nil
    }

    // MARK: Copy

    static let notConnected = "Connect Ironroad in Settings to plan your week."

    static func message(_ error: any Error) -> String {
        switch error {
        case is PlanIsGone: "That session is no longer in your plan."
        case is PlanWasUpdated: "Its routine was updated on another device. Check the sets, then change them again."
        case is XPForecastPlanIsFull: "Your plan is full. Remove something from it first."
        case is XPForecastRoutineIsGone: "That routine is no longer in your list."
        // Off and in trouble both answer 503.
        case SkillsAPIError.server(503): "The XP forecast isn't available right now. Try again shortly."
        // A page left open past midnight still asks for yesterday.
        case SkillsAPIError.invalidRequest: "The server didn't accept it. The day may already be over."
        case SkillsAPIError.writeNotConfigured: ConnectionCopy.needsFullAccess(to: "save plans")
        case SkillsAPIError.conflict: "Your routines have not been read yet. Pull to refresh them."
        case let known as SkillsAPIError: known.errorDescription ?? "Something went wrong."
        default: "Something went wrong."
        }
    }
}

/// A view of the schedule, kept separate from the player's forecast and totals.
struct RivalForecastDay {
    let headline: String
    private let joinedPlanID: String?
    private let routineID: String?

    init?(_ profile: RivalProfile, date: Date, today: Date, calendar: XPForecastCalendar, live: LiveWorkout? = nil) {
        guard profile.settings.state == .active, let season = profile.season else { return nil }
        let start = calendar.day(containing: date).start
        let current = calendar.day(containing: today).start
        func matches(_ instant: Date) -> Bool { calendar.day(containing: instant).start == start }
        let rival = profile.settings.name
        // A visit being drawn or a scheduled training day says nothing about
        // consent. A live draft knows which invitation the player accepted.
        if let live, live.trainingWithRival, live.rookName == rival, start == current,
           live.rivalMatch?.plannedVisit.map({ $0.revision == profile.settings.revision }) ?? true {
            headline = "Training with \(rival)"
            joinedPlanID = live.rivalMatch?.plannedVisit?.plan.id
            routineID = live.routineID
            return
        }
        joinedPlanID = nil
        routineID = nil
        if let completed = profile.confirmedTrainingDay, matches(completed) {
            headline = "Trained with \(rival)"
        } else if let entry = season.sessions?.first(where: { matches($0.date) }) {
            headline = entry.title == "Training together" ? "Trained with \(rival)" : "\(rival) trained · \(entry.title)"
        } else if start >= current, let next = season.plan?.first(where: { matches($0.date) }) {
            headline = "\(rival) trains\(start == current ? " today" : "") · \(next.title)"
        } else { return nil }
    }

    /// A measured race, a direct routine and a finished day do not identify a
    /// particular planned session. Never infer one from its exercise or name.
    func suggestion(for session: XPForecastSessionPayload) -> String? {
        guard let joinedPlanID, joinedPlanID == session.planID, let routineID, routineID == session.routineID else { return nil }
        return headline
    }

    /// Month cards each have their own date. If the accepted lift isn't among
    /// them, keep the status on the day instead of attaching it to a card.
    func joinedSession(in sessions: [XPForecastSessionPayload]) -> String? {
        sessions.first { suggestion(for: $0) != nil }?.planID
    }
}
