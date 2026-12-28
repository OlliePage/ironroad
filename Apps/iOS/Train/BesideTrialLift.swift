#if DEBUG
import Foundation
import IronroadCore

/// THROWN AWAY. Plays a lift through the app as it ships: its own store, its own `WatchBeside`, its own end of
/// rest. Nothing here talks to the Watch. With no server set there is nobody to send to, so what would be sent stays and is counted.
@MainActor
enum BesideTrialLift {
    private static func say(_ words: String) { BesideTrial.say(words) }
    private static func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    static func begin(store: LiveWorkoutStore, beside: WatchBeside?) {
        say("the app opened \(BesideTrial.phase.map { "for \($0)" } ?? "BY THE SYSTEM, with no arguments"), sets on the disk: \(sets(store)), Watch part on: \(store.parts[.watch]), a link: \(beside != nil)")
        guard let beside else { return }
        Task { await watch(store, beside) }
        Task {
            switch BesideTrial.phase {
            case "app": await first(store, beside)
            case "app-kill": await untilKilled(store, beside)
            case "app-resume": await resumed(store, beside)
            default: await wait("A3 the Watch is back with an app the system opened", 40) { beside.link.state == .helping }
            }
            say("phase \(BesideTrial.phase ?? "none") done")
        }
    }

    private static func sets(_ store: LiveWorkoutStore) -> String { store.workout.map { "\($0.setsDone)" } ?? "no workout" }

    private static func shows(_ beside: WatchBeside) -> String {
        switch beside.chip(at: Date()) {
        case .beats: "THE HEART"
        case .lost: "a grey heart"
        case .asking: "asking"
        case nil: "no heart"
        }
    }

    /// What the page would show and how the link stands, at each change; and how long the app was asleep.
    private static func watch(_ store: LiveWorkoutStore, _ beside: WatchBeside) async {
        var last = "", at = Date()
        while !Task.isCancelled {
            let gap = Date().timeIntervalSince(at)
            if gap > 2 { say("the iPhone's app was asleep for \(String(format: "%.1f", gap)) s") }
            at = Date()
            let now = "A1 the page shows \(shows(beside)), the link is \(beside.link.state), the app is away: \(store.isAway.map { "\($0)" } ?? "not known")"
            if now != last { say(now) }
            last = now
            await pause(0.2)
        }
    }

    @discardableResult
    private static func wait(_ what: String, _ seconds: Double, _ isSo: () -> Bool) async -> Bool {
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

    private static func start(_ store: LiveWorkoutStore) async -> Bool {
        guard await wait("the app is in front", 30, { store.isAway == false }) else { return false }
        if store.workout != nil { store.discard() }
        let set = LoggedSet(kind: "normal", weightKilograms: 80, repetitions: 8), now = Date()
        do {
            try store.start(TrainStartPayload(
                schemaVersion: 1, routineID: "beside-trial", title: "Beside trial",
                exercises: [.init(templateID: "press", title: "Press", notes: nil, supersetID: nil, restSeconds: 25, targets: Array(repeating: set, count: 9))],
                figures: .init(player: .init(schemaVersion: 1, scoringVersion: 9, instant: now, bodyMassKilograms: 80, energyMultiplier: 1,
                                             trainingMultiplier: nil, comebackMultiplier: nil, drinkMultiplier: nil, totalsBefore: []),
                               exercises: [.init(templateID: "press", title: "Press", entryKind: .weighted, shares: [.init(skill: "chest", share: 1)],
                                                 rollingBest: .init(exerciseID: "press", peak: 100, referenceValue: 100, lastObservation: now.addingTimeInterval(-86_400)))]),
                lastXP: nil))
        } catch {
            say("START did not work: \(BesideTrial.name(error))")
            return false
        }
        say("START, workouts waiting to be sent: \(store.unsent.count)")
        return await wait("A1 from START to the Watch's heart on the iPhone's page", 60) { shows(beside(store)) == "THE HEART" }
    }

    /// The one that the app holds.
    private static var held: WatchBeside?
    private static func beside(_ store: LiveWorkoutStore) -> WatchBeside { held! }

    /// Logs a set and says when its rest ends, for the script.
    private static func rest(_ store: LiveWorkoutStore, _ name: String) -> Date {
        store.log(.repetitions(8))
        let end = store.workout?.rest?.endsAt ?? Date()
        say("REST \(name) ends \(String(format: "%.3f", end.timeIntervalSince1970)), sets: \(sets(store))")
        return end
    }

    private static func over(_ end: Date, _ more: Double) async { await pause(max(0, end.timeIntervalSinceNow) + more) }

    private static func finish(_ store: LiveWorkoutStore) async {
        let before = store.unsent.count
        await store.beginFinish()
        _ = await store.save()
        say("A4 saved: workouts waiting to be sent went from \(before) to \(store.unsent.count), sets in the last: \(store.unsent.last.map { "\($0.setCount)" } ?? "none"), different IDs: \(Set(store.unsent.map(\.id)).count), in hand: \(sets(store))")
        await pause(10)
        await BesideTrial.countWorkouts("on the iPhone, after saving")
    }

    private static func first(_ store: LiveWorkoutStore, _ beside: WatchBeside) async {
        held = beside
        guard await start(store) else { return }
        say("PHOTO heart")
        await pause(3)
        await over(rest(store, "in-front"), 4)
        await over(rest(store, "away"), 14)
        await wait("the app is in front again", 30) { store.isAway == false }
        await pause(2)
        // The link goes in the middle of a rest.
        let end = rest(store, "link-lost")
        await (beside.link as? PhoneBesideLink)?.command("trial:stop")
        await wait("A3 the iPhone knows that the link is lost", 12) { beside.link.state != .helping }
        store.log(.repetitions(8))
        say("A3 a set logged with the link lost, sets: \(sets(store))")
        await wait("A3 the Watch is back by itself", 40) { beside.link.state == .helping && shows(beside) == "THE HEART" }
        await over(max(end, store.workout?.rest?.endsAt ?? end), 3)
        say("A3 sets after the link came back: \(sets(store)), and 4 were logged")
        await finish(store)
    }

    private static func untilKilled(_ store: LiveWorkoutStore, _ beside: WatchBeside) async {
        held = beside
        guard await start(store) else { return }
        _ = rest(store, "first")
        await pause(2)
        store.log(.repetitions(8))
        say("KILL ME, sets: \(sets(store))")
        await pause(60)
    }

    private static func resumed(_ store: LiveWorkoutStore, _ beside: WatchBeside) async {
        held = beside
        await wait("the app is in front", 30) { store.isAway == false }
        say("A3 sets after the iPhone's app was killed: \(sets(store)), and 2 were logged")
        await wait("A3 the Watch's heart is back on the page", 60) { shows(beside) == "THE HEART" }
        await over(rest(store, "watch-gone"), 14)
        await wait("the app is in front again", 30) { store.isAway == false }
        say("A3 sets after the Watch was switched off: \(sets(store)), and 3 were logged")
        await finish(store)
    }
}
#endif
