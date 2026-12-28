#if DEBUG
import Foundation
import HealthKit
import IronroadCore
import WatchConnectivity

/// THROWN AWAY. The trial of `BesideLink` on a paired iPhone and Watch
/// (`tools/qa/beside_trial.py`). This branch is never merged. Each side writes
/// what Apple does, and when, into its own Documents/beside-trial.log.
enum BesideTrial {
    static let argument = "--ironroad-beside-trial"

    /// What this launch is for. Nil when the system opened the app by itself.
    static let phase: String? = {
        let given = ProcessInfo.processInfo.arguments
        guard let place = given.firstIndex(of: argument), place + 1 < given.count else { return nil }
        return given[place + 1]
    }()

    /// Kept from launch to launch, because Apple opens an app with no arguments.
    static let isOn: Bool = {
        let kept = UserDefaults.standard
        if phase != nil {
            kept.set(true, forKey: "beside.trial")
            let route = ProcessInfo.processInfo.arguments.last ?? ""
            if ["mirror", "messages"].contains(route) { kept.set(route, forKey: "beside.trial.route") }
        }
        return kept.bool(forKey: "beside.trial")
    }()

    /// The phases that ask Apple alone, on a link of their own. The others play the app as it ships.
    static var usesBench: Bool { isOn && ["health", "route", "lift", "own-first", "watch-first", "hold", "resume"].contains(phase ?? "") }

    /// The other way: `BesidePost`, and not Apple's mirrored session.
    static var usesMessages: Bool { isOn && UserDefaults.standard.string(forKey: "beside.trial.route") == "messages" }

    #if os(watchOS)
    private static let side = "watch"
    #else
    private static let side = "phone"
    #endif
    private static let desk = DispatchQueue(label: "beside.trial")
    private static let paper = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("beside-trial.log")

    static func say(_ words: String) {
        guard isOn else { return }
        let line = String(format: "%.3f", Date().timeIntervalSince1970) + " \(side) \(words)\n"
        desk.sync {
            guard let file = try? FileHandle(forWritingTo: paper) else {
                try? Data(line.utf8).write(to: paper)
                return
            }
            _ = try? file.seekToEnd()
            try? file.write(contentsOf: Data(line.utf8))
            try? file.close()
        }
    }

    static func name(_ error: any Error) -> String {
        let error = error as NSError
        return "ERROR \(error.domain) \(error.code) \(error.localizedDescription)"
    }

    static func seconds(since start: Date) -> String { String(format: "%.1f s", Date().timeIntervalSince(start)) }

    /// How many workouts of this app's own Health holds from the last hour.
    static func countWorkouts(_ why: String) async {
        let mine = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(from: .default()),
            HKQuery.predicateForSamples(withStart: Date().addingTimeInterval(-3_600), end: nil),
        ])
        do {
            let found = try await HKSampleQueryDescriptor(predicates: [.workout(mine)], sortDescriptors: [], limit: nil).result(for: HKHealthStore())
            say("Q5 Health holds \(found.count) of this app's workouts \(why): \(found.map(\.workoutActivityType.rawValue))")
        } catch { say("Q5 Health will not say \(why): \(name(error))") }
    }
}

/// The other way between the two, for a run whose iPhone cannot hold a session of
/// its own beside a mirrored one: `WCSession.sendMessageData`. Every message is
/// answered, so one that did not arrive is known at once.
enum BesidePost {
    enum Sort: UInt8, Sendable { case here, words, end }

    static let inbox = AsyncStream.makeStream(of: Data.self)

    static func receive(_ data: Data) { inbox.continuation.yield(data) }

    static func send(_ sort: Sort, _ words: Data = Data()) async throws {
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else { throw WCError(.notReachable) }
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            session.sendMessageData(Data([sort.rawValue]) + words, replyHandler: { _ in done.resume() }, errorHandler: { done.resume(throwing: $0) })
        }
    }

    static func open(_ data: Data) -> (sort: Sort, words: Data)? {
        data.first.flatMap(Sort.init(rawValue:)).map { ($0, Data(data.dropFirst())) }
    }
}
#endif
