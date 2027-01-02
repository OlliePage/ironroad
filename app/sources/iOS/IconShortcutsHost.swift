import IronroadCore
import SwiftUI
import UIKit

/// Hands a tapped line of the icon's menu from `IronroadSceneDelegate`, outside
/// the view tree, to `IconShortcutsHost`. It waits there until the app can answer.
@MainActor final class PhoneIconShortcutRouter: ObservableObject {
    static let shared = PhoneIconShortcutRouter()
    @Published var pending: IconShortcut.Target?

    private static let type = "ironroad.shortcut", key = "target"

    /// Whether the line was one of ours.
    @discardableResult
    func open(_ item: UIApplicationShortcutItem) -> Bool {
        guard let target = Self.target(of: item) else { return false }
        pending = target
        return true
    }

    static func target(of item: UIApplicationShortcutItem) -> IconShortcut.Target? {
        guard item.type == type, let data = item.userInfo?[key] as? Data else { return nil }
        return try? JSONDecoder().decode(IconShortcut.Target.self, from: data)
    }

    static func item(_ line: IconShortcut) -> UIApplicationShortcutItem? {
        guard let data = try? JSONEncoder().encode(line.target) else { return nil }
        return UIApplicationShortcutItem(type: type, localizedTitle: line.title, localizedSubtitle: line.subtitle,
                                         icon: .init(systemImageName: line.symbol.rawValue), userInfo: [key: data as NSData])
    }
}

/// Puts an event on the icon as its notice arrives. The notice may have started the app, with no window and so no
/// `IconShortcutsHost`, so this works on the lines that iPhone keeps.
@MainActor final class IconShortcutWake: ObservableObject {
    struct Services {
        /// Nil while nobody is signed in.
        let player: () -> ReadRequestIdentity?
        let live: () async throws -> IconShortcuts.Live
        let hasLift: () -> Bool
    }

    struct Woken: Equatable { let scope: String, live: IconShortcuts.Live, at: Date }

    static let shared = IconShortcutWake()
    var services: Services?
    /// What the last notice brought. It counts until the app's own pages have read something newer.
    @Published private(set) var woken: Woken?
    /// Counts the notices that came with the app in front, where the pages need the event too.
    @Published private(set) var seenInFront = 0

    func eventBegan(isInFront: Bool, now: Date = .now, calendar: Calendar = .current) async -> UIBackgroundFetchResult {
        if isInFront {
            seenInFront += 1
            return .newData
        }
        guard let services, let player = services.player() else { return .noData }
        guard let live = try? await services.live() else { return .failed }
        // Signed out or changed while the server answered.
        guard services.player() == player else { return .noData }
        // Read after the answer: the lines may have changed meanwhile.
        let kept = (UIApplication.shared.shortcutItems ?? []).compactMap { item in PhoneIconShortcutRouter.target(of: item).map { (item, $0) } }
        guard let places = IconShortcuts.woken(kept.map(\.1), live: live, hasLift: services.hasLift(), at: now, calendar: calendar) else { return .noData }
        woken = .init(scope: player.scope, live: live, at: now)
        UIApplication.shared.shortcutItems = places.compactMap { place in
            switch place {
            case .kept(let index): kept[index].0
            case .new(let line): PhoneIconShortcutRouter.item(line)
            }
        }
        return .newData
    }
}

extension IconShortcutWake.Services {
    init(settings: ConnectionSettings, lifts: LiveWorkoutStore) {
        self.init(
            player: { settings.configuration == nil ? nil : .current(settings) },
            live: {
                guard let configuration = settings.configuration else { throw SkillsAPIError.notConfigured }
                let client = SkillsAPIClient(baseURL: configuration.url, readKey: configuration.key)
                async let skills = client.skills()
                async let events = client.randomEvents()
                let hidden = try await PhoneRandomEventPersistence().load(scope: settings.accountScope).dismissedSmithID
                return try await .init(weekend: skills.bonusWeekend, events: events, hiddenWagerID: hidden)
            },
            hasLift: { lifts.workout != nil })
    }
}

/// Keeps the lines on the app's icon true while the app is here, and opens what
/// a tapped one is about.
struct IconShortcutsHost: ViewModifier {
    let store: LiveWorkoutStore
    let place: TrainPlace
    /// Nil while nobody is signed in.
    let player: ReadRequestIdentity?
    /// Neither the welcome nor a fight has the window. A tap waits for them.
    let isFree: Bool
    /// When the Log's newest entry ended: the list of what can be raced is read again after it.
    let newestEntry: Date?
    let stakes: IconShortcuts.Stakes
    /// When the server last said what is live.
    let stakesReadAt: Date
    /// Closes whatever lies over the pages.
    let clear: () -> Void
    let openTrain: () -> Void
    let openPage: (IconShortcut.Page) async -> Void
    /// Reads again what is live.
    let refresh: () async -> Void

    @ObservedObject private var router = PhoneIconShortcutRouter.shared
    @ObservedObject private var wake = IconShortcutWake.shared
    @Environment(\.scenePhase) private var scenePhase
    @Environment(LiveRun.self) private var live: LiveRun?
    @State private var done = Done()

    /// The newest of each kind that can be raced, and whose they are.
    private struct Done: Equatable { var scope = "", outings: [IconShortcuts.Outing] = [] }
    private struct Reading: Equatable { let player: ReadRequestIdentity?, newestEntry: Date?, isActive, hasSource, isOpen: Bool }

    private var desk: RunDesk { place.run }

    private var going: IconShortcuts.Going? {
        if let workout = store.workout { return .lift(title: workout.title) }
        switch desk.source?.stage {
        case .going, .paused, .finish(.no): return desk.source?.reading(at: .now).map { .outing($0.body.activity) }
        // Saved, and only its result is still on the screen.
        case .finish, nil: return nil
        }
    }

    private var lines: [IconShortcut]? {
        guard let player else { return [] }
        let last = done.scope == player.scope ? done.outings.first { desk.canRace($0.kind) } : nil
        let woken = wake.woken.flatMap { $0.scope == player.scope && $0.at > stakesReadAt ? $0.live : nil }
        return IconShortcuts.lines(home: store.home, going: going, last: last, stakes: stakes.with(woken), now: store.now, calendar: .current)
    }

    /// The tap to answer now.
    private var ready: IconShortcut.Target? {
        // What records a run is joined just after the app opens.
        isFree && (live?.canRecord != true || desk.source != nil) ? router.pending : nil
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: lines, initial: true) { old, new in
                guard let lines = IconShortcuts.publish(new, isFirst: old == new) else { return }
                UIApplication.shared.shortcutItems = lines.compactMap(PhoneIconShortcutRouter.item)
            }
            .onChange(of: scenePhase) { _, phase in
                // A notice may have changed the icon without this. Leaving, what the app knows now goes there.
                if phase == .background, let lines { UIApplication.shared.shortcutItems = lines.compactMap(PhoneIconShortcutRouter.item) }
            }
            .onChange(of: wake.seenInFront) { Task { await refresh() } }
            .onChange(of: ready, initial: true) { _, target in
                guard let target else { return }
                router.pending = nil
                guard player != nil else { return }
                Task { await open(target) }
            }
            .task(id: Reading(player: player, newestEntry: newestEntry, isActive: scenePhase == .active, hasSource: desk.source != nil, isOpen: desk.isOpen)) {
                await readDone()
            }
    }

    private func open(_ target: IconShortcut.Target) async {
        // Opened by the tap, the app may not have looked at the disk yet.
        store.load()
        await live?.load()
        clear()
        // The page before START would stand over the workout.
        if desk.isSettingUp { desk.close() }
        switch IconShortcuts.opens(target, home: store.home, going: going, now: store.now, calendar: .current) {
        // A run stands over everything by itself.
        case .back: if store.workout != nil { place.isWorkoutOpen = true }
        case .train: openTrain()
        case .startPlan(let id): await start(.plan(id))
        case .startRoutine(let id): await start(.routine(id))
        case .setUp(let plan): if let kind = plan.exercise?.kind, desk.source != nil { desk.setUp(kind, plan: plan) } else { openTrain() }
        case .race(let kind, let startedAt): if desk.source != nil { desk.setUpRace(kind, from: startedAt) } else { openTrain() }
        case .stretch: if desk.source != nil { desk.setUpStretches() } else { openTrain() }
        case .empty:
            openTrain()
            if (try? await store.startEmpty()) != nil, store.workout != nil { (place.panel, place.isWorkoutOpen) = (.addExercises, true) }
        case .page(let page): await openPage(page)
        }
    }

    /// TRAIN is there first, and says why when it cannot start.
    private func start(_ start: LiveWorkoutStore.Start) async {
        openTrain()
        if (try? await store.start(start)) != nil { place.isWorkoutOpen = true }
    }

    private func readDone() async {
        guard let player, scenePhase == .active, let source = desk.source else { return }
        let scope = player.scope
        // The list is otherwise read only as the page before START opens, and would be one behind.
        // When a workout ended is in no backup, so it is not a setting.
        let figures = BodyFigures(folder: PlayerTraces.folder), name = BodyFigures.racedAfter(of: scope)
        if let mark = newestEntry.map({ Data("\($0.timeIntervalSince1970)".utf8) }), figures.data(name) != mark {
            for activity in IconShortcuts.raced { await source.runsToRace(activity)?.refresh() }
            guard !Task.isCancelled else { return }
            figures.set(mark, name)
        }
        let outings = await Task.detached {
            IconShortcuts.raced.flatMap { activity in RunsToRace.keptRuns(activity, scope: scope).map { IconShortcuts.Outing($0, activity: activity) } }
                .filter { $0.item.distanceMetres > 0 }.sorted { $0.item.startedAt > $1.item.startedAt }
        }.value
        guard !Task.isCancelled else { return }
        var kinds = Set<WorkoutRecordingKind>()
        done = Done(scope: scope, outings: outings.filter { kinds.insert($0.kind).inserted })
    }
}
