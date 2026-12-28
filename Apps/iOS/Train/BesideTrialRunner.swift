#if DEBUG
import Foundation
import HealthKit
import IronroadCore
import UserNotifications

/// THROWN AWAY. Plays a workout on the iPhone against the real `PhoneBesideLink`
/// and the real Watch app, and writes down what Apple does (`BesideTrial`).
@MainActor
final class BesideTrialRunner {
    private static var current: BesideTrialRunner?

    private let watch: any WatchCalling
    private let link: PhoneBesideLink
    private let settings: ConnectionSettings
    /// The workout "on the disk": it is still there after the app was closed.
    private var workout: BesideState? {
        didSet { UserDefaults.standard.set(workout?.data, forKey: "beside.trial.workout") }
    }
    private var own: AnyObject?

    static func begin(settings: ConnectionSettings, store: LiveWorkoutStore, beside: WatchBeside?) {
        if BesideTrial.usesBench { current = BesideTrialRunner(settings) } else { BesideTrialLift.begin(store: store, beside: beside) }
    }

    private init(_ settings: ConnectionSettings) {
        self.settings = settings
        let watch: any WatchCalling = BesideTrial.usesMessages ? MessagedWatchCalling { settings.watchPresence } : AppleWatchCalling { settings.watchPresence }
        self.watch = watch
        final class Desk { var standing: () -> WorkoutInHand.Standing = { .unknown } }
        let desk = Desk()
        link = PhoneBesideLink(watch: watch, services: .init(standing: { desk.standing() }))
        workout = UserDefaults.standard.data(forKey: "beside.trial.workout").flatMap { BesideState($0) }
        desk.standing = { [weak self] in self?.workout.map { WorkoutInHand.Standing.going($0) } ?? WorkoutInHand.Standing.none }
        say("the app opened \(BesideTrial.phase.map { "for \($0)" } ?? "BY THE SYSTEM, with no arguments"), by \(BesideTrial.usesMessages ? "messages" : "mirroring"), a workout on the disk: \(workout != nil)")
        Task { await self.watchTheLink() }
        Task {
            await self.play(BesideTrial.phase)
            self.say("phase \(BesideTrial.phase ?? "none") done")
        }
    }

    private func say(_ words: String) { BesideTrial.say(words) }

    private func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    /// Every change of the link, and the first number after each.
    private func watchTheLink() async {
        var state = link.state, hadHeart = false
        while !Task.isCancelled {
            if link.state != state {
                state = link.state
                hadHeart = false
                say("link is \(state)")
            }
            if !hadHeart, state == .helping, let heart = link.heart(at: Date()) {
                hadHeart = true
                say("link has a heart rate, \(String(format: "%.1f", Date().timeIntervalSince(heart.at))) s old")
            }
            await pause(0.1)
        }
    }

    @discardableResult
    private func wait(_ what: String, _ seconds: Double, _ isSo: () -> Bool) async -> Bool {
        let began = Date()
        while Date().timeIntervalSince(began) < seconds {
            if isSo() {
                say("\(what): YES after \(BesideTrial.seconds(since: began))")
                return true
            }
            await pause(0.1)
        }
        say("\(what): NO in \(Int(seconds)) s")
        return false
    }

    private func play(_ phase: String?) async {
        switch phase {
        case "health": await askHealth()
        case "lift": await lift()
        case "own-first": await run(ownFirst: true)
        case "watch-first": await run(ownFirst: false)
        case "hold": await hold(isNew: true)
        case "resume": await hold(isNew: false)
        default:
            // Opened unseen. Whatever the Watch shows is taken by the link itself.
            if await wait("Q3 the system opened the iPhone's app, and the Watch's session came with it", 30, { self.link.state == .helping }) {
                await hold(isNew: false)
            }
        }
    }

    private func askHealth() async {
        await LiftHealthWriter().ask()
        if #available(iOS 26.0, *) { await AppleWorkoutRecorder(heart: SessionHeartRateSource()).ask(for: .init(activity: .running, isIndoor: false)) }
        // The server switches the Watch's part on. There is none here.
        UserDefaults.standard.set(try? JSONEncoder().encode(TrainParts(Set(TrainPart.allCases))), forKey: "ironroad.train.parts.\(settings.accountScope)")
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        say("Health lets the iPhone save workouts: \(HKHealthStore().authorizationStatus(for: .workoutType()) == .sharingAuthorized)")
    }

    // MARK: - The phases

    private func fresh(_ kind: BesideState.Kind) -> BesideState {
        BesideState(workoutID: UUID().uuidString.lowercased(), kind: kind, isIndoor: kind == .lift, startedAt: Date(), next: "Bench Press")
    }

    /// Asks as START does. If Apple does not open the Watch's app, the script opens it by hand.
    private func ask(_ state: BesideState) async -> Bool {
        workout = state
        await wait("Q4 a Watch with Ironroad is known", 30) { self.watch.hasWatch == true }
        let began = Date()
        await link.ask(state)
        say("Q4 startWatchApp came back after \(BesideTrial.seconds(since: began)), link is \(link.state)")
        if !(await wait("Q4 from START to the Watch's session", 40) { self.link.state == .helping }) {
            say("NEEDS HANDLE")
            guard await wait("the Watch's session, opened by hand", 40, { self.link.state == .helping }) else { return false }
        }
        await wait("Q4 from the session to the first heart rate", 60) { self.link.latest != nil }
        say("Q4 from START to here: \(BesideTrial.seconds(since: began))")
        return true
    }

    private func leave() async {
        guard let last = workout else { return }
        workout = nil
        await link.end(last)
        await pause(8)
    }

    private func lift() async {
        let state = fresh(.lift)
        guard await ask(state) else { return }
        let resting = BesideState(workoutID: state.workoutID, kind: .lift, startedAt: state.startedAt,
                                  rest: .init(startedAt: Date(), endsAt: Date().addingTimeInterval(6)), next: "Bench Press", records: 1)
        workout = resting
        await link.send(resting)
        await pause(8)

        await link.command("trial:twice")
        await pause(5)
        await link.command("trial:stop")
        await wait("Q3 the iPhone hears that mirroring stopped", 10) { self.link.state == .lost }
        await wait("Q3 the Watch shows its session a second time", 40) { self.link.state == .helping }

        say("Q8 asking again with the helper running")
        do { try await watch.open(nil) } catch { say("Q8 \(BesideTrial.name(error))") }
        await pause(12)
        say("Q8 link is \(link.state)")

        // Q5: the iPhone saves its lift, and the Watch must leave none.
        do { try await LiftHealthWriter().save(LiftForHealth(id: state.workoutID, startedAt: state.startedAt, endedAt: Date())) } catch {
            say("Q5 the lift was not saved: \(BesideTrial.name(error))")
        }
        await leave()
        await BesideTrial.countWorkouts("on the iPhone, with one lift saved")
    }

    private func run(ownFirst: Bool) async {
        guard #available(iOS 26.0, *) else { return }
        let session = OwnTrialSession(), order = ownFirst ? "the iPhone's own first" : "the Watch's first"
        own = session
        if ownFirst { await session.start() }
        let isHelped = await ask(fresh(.run))
        if !ownFirst { await session.start() }
        await pause(15)
        say("Q1 \(order): the iPhone's own session runs: \(session.isRunning), the Watch helps: \(isHelped && link.state == .helping), heart: \(link.heart(at: Date()) != nil)")
        await leave()
        say("Q1 \(order): with the Watch gone, the iPhone's own session runs: \(session.isRunning)")
        session.discard()
        await pause(2)
        own = nil
    }

    /// Goes on until the script stops it. The metres change, so there is something to send each second.
    private func hold(isNew: Bool) async {
        if isNew {
            guard await ask(fresh(.walk)) else { return }
        } else {
            await wait("Q3 opened by hand, the Watch's session comes back", 40) { self.link.state == .helping }
        }
        say("hold begun")
        var metres = 0.0, lostAt: Date?, hasAsked = false
        while let last = workout {
            metres += 3
            let next = BesideState(workoutID: last.workoutID, kind: last.kind, isIndoor: false, startedAt: last.startedAt, metres: metres)
            workout = next
            await link.send(next)
            lostAt = link.state == .helping ? nil : lostAt ?? Date()
            if lostAt == nil { hasAsked = false }
            if let lostAt, !hasAsked, Date().timeIntervalSince(lostAt) > 25 {
                hasAsked = true
                say("Q3 still lost after 25 s: the iPhone asks again")
                await link.ask(next)
            }
            await pause(1)
        }
    }
}

/// The session that `AppleWorkoutRecorder` holds for a run, with Apple's own words for what becomes of it.
@available(iOS 26.0, *)
@MainActor
final class OwnTrialSession: NSObject {
    private let health = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?

    var isRunning: Bool { session?.state == .running }

    func start() async {
        do {
            let configuration = WorkoutConfiguration.make(WorkoutRecordingKind(activity: .running, isIndoor: false))
            let session = try HKWorkoutSession(healthStore: health, configuration: configuration)
            let builder = session.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: health, workoutConfiguration: configuration)
            session.delegate = self
            (self.session, self.builder) = (session, builder)
            let now = Date()
            session.startActivity(with: now)
            try await builder.beginCollection(at: now)
            BesideTrial.say("Q1 the iPhone's own session began, state \(session.state.rawValue)")
        } catch { BesideTrial.say("Q1 the iPhone's own session did not begin: \(BesideTrial.name(error))") }
    }

    func discard() {
        session?.end()
        builder?.discardWorkout()
        (session, builder) = (nil, nil)
    }
}

@available(iOS 26.0, *)
extension OwnTrialSession: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        BesideTrial.say("Q1 the iPhone's own session went from \(fromState.rawValue) to \(toState.rawValue)")
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: any Error) {
        BesideTrial.say("Q1 the iPhone's own session failed: \(BesideTrial.name(error))")
    }
}
#endif
