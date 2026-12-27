#if DEBUG
import Foundation
import IronroadCore

/// TRAIN without a server. `--ironroad-train-fixture` answers its reads for the
/// UI tests, with one exercise of each sort, and `--ironroad-train-first-look`
/// beside it is the app before a set can be logged. Each launch begins with
/// nothing kept, but with `--ironroad-train-keeps` it finds what the one before
/// left, as a closed app does. `--ironroad-train-draft <newer|damaged|unwritable>`
/// begins with something wrong on the disk. `--ironroad-train-state <board>`
/// opens the real screen with that board's figures and its clocks standing, for
/// the contract's photographs. None of them exists in a release build.
enum TrainFixture {
    /// The boards that can be opened, by the names they have in the contract.
    enum Board: String {
        case home = "TrainHome", noSignal = "TrainNoSignal", padHome = "PadTrainHome", padPick = "PadTrainPick"
        case padPlan = "PadPlan", shrunkOnHome = "Home", shrunkOnLog = "PadTrainShrunk"
        case workout = "Main", workoutUpright = "PadTrainPortrait", workoutNarrow = "PadTrainNarrow"
    }

    private static let arguments = ProcessInfo.processInfo.arguments

    static let stateArgument = "--ironroad-train-state"
    static let board: Board? = arguments.firstIndex(of: stateArgument)
        .flatMap { arguments.indices.contains($0 + 1) ? Board(rawValue: arguments[$0 + 1]) : nil }
    static let isRequested = board != nil || arguments.contains("--ironroad-train-fixture")
    /// 18:04 on the day the boards are drawn for.
    static let instant = Date(timeIntervalSince1970: 1_798_394_640)

    static var openingPage: ShellDestination? {
        switch board {
        case nil: nil
        case .shrunkOnHome: .home
        case .shrunkOnLog: .adventureLog
        default: .train
        }
    }

    @MainActor
    static func arrange(_ place: TrainPlace) {
        switch board {
        case .padPick: place.chosenRoutineID = "pull-b"
        case .padPlan: place.isRoutineOpen = true
        case .workout, .workoutUpright, .workoutNarrow: place.isWorkoutOpen = true
        default: break
        }
    }

    @MainActor
    static func makeStore() -> LiveWorkoutStore? {
        guard isRequested else { return nil }
        let isOffline = board == .noSignal
        let client = SkillsAPIClient(baseURL: URL(string: "https://ironroad-train-fixture.invalid")!, readKey: "fixture",
                                     appWriteKey: "fixture", transport: { request in
            if isOffline { throw URLError(.notConnectedToInternet) }
            return try respond(to: request)
        })
        let defaults = UserDefaults(suiteName: "ironroad-train-fixture")!
        defaults.removePersistentDomain(forName: "ironroad-train-fixture")
        let store = LiveWorkoutStore(.init(client: { client }, scope: { "fixture" }, energy: { nil }, isReady: true,
                                           canLog: !arguments.contains("--ironroad-train-first-look"), defaults: defaults,
                                           files: LiveWorkoutFiles(directory: folder())))
        guard let board else { return store }
        let opened = board == .padPlan ? pushA : nil
        store.adopt(home: home, opened: opened, workout: workout(for: board), problem: isOffline ? .noSignal : nil)
        return store
    }

    /// Its own, so that no real workout is touched, set out as the launch asks.
    @MainActor
    private static func folder() -> URL {
        let files = FileManager.default
        let url = files.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("TrainFixture", isDirectory: true)
        func lock(_ isLocked: Bool) { try? files.setAttributes([.posixPermissions: isLocked ? 0o500 : 0o700], ofItemAtPath: url.path) }
        lock(false)
        if !arguments.contains("--ironroad-train-keeps") { try? files.removeItem(at: url) }
        guard let index = arguments.firstIndex(of: "--ironroad-train-draft"), arguments.indices.contains(index + 1) else { return url }
        if arguments[index + 1] == "unwritable" {
            try? files.createDirectory(at: url, withIntermediateDirectories: true)
            lock(true)
            return url
        }
        // Written by the app itself, for its place on the disk, and then spoilt.
        try? LiveWorkoutFiles(directory: url).write(
            LiveWorkoutDraft(deviceID: "fixture", revision: 1, updatedAt: instant, body: LiveWorkout(start, id: UUID(), at: instant)), scope: "fixture")
        let draft = (files.enumerator(at: url, includingPropertiesForKeys: nil)?.allObjects as? [URL])?.first { $0.pathExtension == "json" }
        let text = arguments[index + 1] == "newer" ? #"{"schemaVersion":2,"kind":"lift"}"# : #"{"schemaVersion":1,"ki"#
        if let draft { try? Data(text.utf8).write(to: draft) }
        return url
    }

    private static func respond(to request: URLRequest) throws -> (Data, URLResponse) {
        guard let url = request.url else { throw URLError(.badURL) }
        let path = url.path.split(separator: "/").map(String.init)
        let body: Data? = switch (request.httpMethod ?? "GET", path.count) {
        case ("GET", 1) where path == ["train"]: try APIJSONCoding.encode(home)
        case ("GET", 3) where path.prefix(2) == ["train", "routines"]: try APIJSONCoding.encode(board == nil ? start : pushA)
        default: nil
        }
        return (body ?? Data(), HTTPURLResponse(url: url, statusCode: body == nil ? 404 : 200, httpVersion: nil, headerFields: nil)!)
    }

    // MARK: - The routines on the boards

    private static func card(_ id: String, _ title: String, source: String = "hevy", sets: Int, minutes: Int, xp: Double? = nil,
                             skills: [Skill], templates: [String], inReach: [XPForecastLevelUpPayload] = []) -> TrainRoutineCard {
        TrainRoutineCard(routineID: id, title: title, folderTitle: nil, source: source, exerciseCount: templates.count,
                         setCount: sets, minutes: minutes, lastXP: xp, lastDoneAt: nil, skills: skills.map(\.rawValue),
                         templateIDs: templates, inReach: inReach)
    }

    private static func pushACard(inReach: [XPForecastLevelUpPayload]) -> TrainRoutineCard {
        card("push-a", "Push A", source: "ironroad", sets: 16, minutes: 52, xp: 11_571, skills: [.chest, .triceps, .shoulders],
             templates: ["79D0BB3A", "07B38369", "7B8D84E8", "422B08F1", "94B7239B"], inReach: inReach)
    }

    static let home: TrainHomePayload = {
        var routines = [
            pushACard(inReach: []),
            card("pull-b", "Pull B", sets: 16, minutes: 42, xp: 11_908, skills: [.back, .biceps, .forearms],
                 templates: ["55E6546F", "6A6C31A5", "F1E57334", "37FCC2BB", "7E3BC8B6"],
                 inReach: [.init(skill: Skill.biceps.rawValue, from: 49, to: 50), .init(skill: Skill.forearms.rawValue, from: 47, to: 48)]),
            card("legs", "Legs", sets: 16, minutes: 49, skills: [.quads, .hamstrings, .calves],
                 templates: ["D04AC939", "B8127AD1", "AA52E8D2"]),
        ]
        // `TrainHome` lists the two that fit above its foot.
        if board != .home, board != .noSignal {
            routines.append(card("shoulders", "Shoulders, Arms and a Bit of Core", source: "ironroad", sets: 12, minutes: 29,
                                 skills: [.shoulders, .biceps, .core], templates: ["7B8D84E8", "422B08F1", "7E3BC8B6"]))
        }
        return TrainHomePayload(
            schemaVersion: 1, parts: .init([.lift]),
            suggested: pushACard(inReach: [.init(skill: Skill.chest.rawValue, from: 55, to: 56),
                                           .init(skill: Skill.triceps.rawValue, from: 50, to: 51)]),
            routines: routines, problem: nil, fetchedAt: instant)
    }()

    /// How far off each level is on the boards, for the tiles in reach and
    /// Home's strongest skills.
    static let skills: [(skill: Skill, level: Int, xpLeft: Int)] =
        [(.chest, 55, 2_429), (.triceps, 50, 4_900), (.biceps, 49, 2_691), (.forearms, 47, 1_104),
         (.endurance, 61, 30_300), (.back, 58, 16_200)]

    private struct Planned {
        let id: String, title: String, kind: LiftEntryKind, superset: Int?, rest: Int
        let sets: [LoggedSet]
        init(_ id: String, _ title: String, kind: LiftEntryKind = .weighted, superset: Int? = nil, rest: Int = 120, _ sets: [LoggedSet]) {
            self.id = id
            self.title = title
            self.kind = kind
            self.superset = superset
            self.rest = rest
            self.sets = sets
        }
    }

    private static func sets(_ count: Int, _ kilograms: Double, _ repetitions: Int, kind: String = "normal") -> [LoggedSet] {
        Array(repeating: LoggedSet(kind: kind, weightKilograms: kilograms, repetitions: repetitions), count: count)
    }

    private static func payload(_ planned: [Planned]) -> TrainStartPayload {
        let player = TrainPlayerFigures(schemaVersion: 1, scoringVersion: 9, instant: instant, bodyMassKilograms: 82,
                                        energyMultiplier: 1, trainingMultiplier: nil, comebackMultiplier: nil,
                                        drinkMultiplier: nil, totalsBefore: [])
        return TrainStartPayload(
            schemaVersion: 1, routineID: "push-a", title: "Push A",
            exercises: planned.map { .init(templateID: $0.id, title: $0.title, notes: nil, supersetID: $0.superset,
                                           restSeconds: $0.rest, targets: $0.sets) },
            figures: .init(player: player, exercises: planned.map {
                .init(templateID: $0.id, title: $0.title, entryKind: $0.kind, needsWeight: $0.kind == .weighted, shares: [],
                      lastSets: $0.sets)
            }), lastXP: 11_571)
    }

    /// One exercise of every sort a player logs.
    static let start = payload([
        .init("79D0BB3A", "Bench Press", rest: 150, sets(2, 40, 10, kind: "warmup") + sets(4, 80, 8)),
        .init("422B08F1", "Lateral Raise", superset: 0, sets(3, 10, 15)),
        .init("94B7239B", "Rope Pushdown", superset: 0, sets(3, 27.5, 12)),
        .init("C6C9B8A0", "Plank", kind: .timed, Array(repeating: LoggedSet(kind: "normal", durationSeconds: 45), count: 3)),
        .init("9283BABA", "Sprints", kind: .distance, Array(repeating: LoggedSet(kind: "normal", distanceMetres: 400), count: 3)),
    ])

    /// Push A as the boards have it.
    private static let pushA = payload([
        .init("79D0BB3A", "Bench Press", rest: 150,
              sets(1, 40, 10, kind: "warmup") + sets(1, 60, 5, kind: "warmup") + sets(4, 80, 8)),
        .init("07B38369", "Incline Press", sets(3, 28, 10)),
        .init("7B8D84E8", "Overhead Press", sets(3, 45, 8)),
        .init("422B08F1", "Lateral Raise", sets(3, 10, 15)),
        .init("94B7239B", "Rope Pushdown", sets(3, 27.5, 12)),
    ])

    /// The boards' workout: 24:10 in, with 1:36 of rest left. The bar is drawn
    /// one set later than the page.
    private static func workout(for board: Board) -> LiveWorkout? {
        let logged: Int
        switch board {
        case .workout, .workoutUpright, .workoutNarrow: logged = 4
        case .shrunkOnHome, .shrunkOnLog: logged = 5
        default: return nil
        }
        var workout = LiveWorkout(pushA, id: UUID(), at: instant.addingTimeInterval(-1_450))
        for index in 0..<logged {
            let repetitions = index == 0 ? 10 : index == 1 ? 5 : 8
            try? workout.log(.repetitions(repetitions), at: instant.addingTimeInterval(TimeInterval(-54 - 180 * (logged - 1 - index))))
        }
        return workout
    }
}
#endif
