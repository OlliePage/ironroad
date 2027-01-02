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
        guard item.type == Self.type, let data = item.userInfo?[Self.key] as? Data,
              let target = try? JSONDecoder().decode(IconShortcut.Target.self, from: data) else { return false }
        pending = target
        return true
    }

    static func item(_ line: IconShortcut) -> UIApplicationShortcutItem? {
        guard let data = try? JSONEncoder().encode(line.target) else { return nil }
        return UIApplicationShortcutItem(type: type, localizedTitle: line.title, localizedSubtitle: line.subtitle,
                                         icon: .init(systemImageName: line.symbol.rawValue), userInfo: [key: data as NSData])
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
    /// Closes whatever lies over the pages.
    let clear: () -> Void
    let openTrain: () -> Void
    let openPage: (IconShortcut.Page) async -> Void

    @ObservedObject private var router = PhoneIconShortcutRouter.shared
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
        return IconShortcuts.lines(home: store.home, going: going, last: last, stakes: stakes, now: store.now, calendar: .current)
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
