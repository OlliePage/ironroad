#if DEBUG
import Foundation
import IronroadCore
import UserNotifications

/// TRAIN without a server. `--ironroad-train-fixture` answers its reads for the
/// UI tests, with one exercise of each sort, and `--ironroad-train-first-look`
/// beside it is the app before a set can be logged. Each launch begins with
/// nothing kept, but with `--ironroad-train-keeps` it finds what the one before
/// left, as a closed app does. `--ironroad-train-draft <newer|damaged|unwritable>`
/// begins with something wrong on the disk. `--ironroad-train-alerts` asks for
/// alerts and sets the rest's, as the real app does. `--ironroad-train-state <board>`
/// opens the real screen with that board's figures and its clocks standing, for
/// the contract's photographs, and `--ironroad-train-moment <milliseconds>`
/// holds what moves there at that time after the tap. None of them exists in a
/// release build.
enum TrainFixture {
    /// The boards that can be opened, by the names they have in the contract.
    enum Board: String, CaseIterable {
        case home = "TrainHome", noSignal = "TrainNoSignal", padHome = "PadTrainHome", padPick = "PadTrainPick"
        case padPlan = "PadPlan", shrunkOnHome = "Home", shrunkOnLog = "PadTrainShrunk"
        case logRow = "LogRowIronroad", logDetail = "LogDetailIronroad"
        case workout = "Main", workoutUpright = "PadTrainPortrait", workoutNarrow = "PadTrainNarrow", padSet = "PadSet"
        case hit = "Hit", kind = "Kind", load = "Load", loadAdded = "LoadAdded", loadAssist = "LoadAssist"
        case loadDumbbell = "LoadDumbbell", loadMachine = "LoadMachine", dumbbell = "SetsDumbbell", padDumbbell = "PadSetsDumbbell"
        case cable = "SetsCable", padCable = "PadSetsCable", hold = "SetsHold", bodyweight = "SetsBody"
        case firstTime = "SetsFirst", firstTimeSum = "SetsFirstSum", lastOfExercise = "SetsLastOfExercise", outOfOrder = "SetsOutOfOrder"
        case allDone = "SetsAllDone", padAllDone = "PadSetsAllDone"
        case sprint = "SetsSprint", padSprint = "PadSetsSprint", sprintRunning = "SetsSprintRunning"
    }

    private static let arguments = ProcessInfo.processInfo.arguments

    static let stateArgument = "--ironroad-train-state"
    static let board: Board? = arguments.firstIndex(of: stateArgument)
        .flatMap { arguments.indices.contains($0 + 1) ? Board(rawValue: arguments[$0 + 1]) : nil }
    static let isRequested = board != nil || arguments.contains("--ironroad-train-fixture")
    /// 18:04 on the day the boards are drawn for, and 18:31 when all is done.
    static let instant = Date(timeIntervalSince1970: board == .allDone || board == .padAllDone ? 1_798_396_260 : 1_798_394_640)
    static let scene = board.flatMap(TrainBoards.scene)
    /// Seconds after the tap, where a board shows something on its way.
    static let moment: Double? = {
        guard board != nil else { return nil }
        if let index = arguments.firstIndex(of: "--ironroad-train-moment"), arguments.indices.contains(index + 1),
           let milliseconds = Double(arguments[index + 1]) { return milliseconds / 1_000 }
        return switch board {
        case .hit: 0.435
        case .firstTimeSum: 0.35
        default: nil
        }
    }()

    static var openingPage: ShellDestination? {
        switch board {
        case nil: nil
        case .shrunkOnHome: .home
        case .shrunkOnLog, .logRow, .logDetail: .adventureLog
        default: .train
        }
    }

    @MainActor
    static func arrange(_ place: TrainPlace) {
        switch board {
        case .padPick: place.chosenRoutineID = "pull-b"
        case .padPlan: place.isRoutineOpen = true
        case .shrunkOnHome, .shrunkOnLog: break
        default:
            place.isWorkoutOpen = scene != nil
            place.panel = scene?.panel
        }
    }

    @MainActor
    static func makeStore() -> LiveWorkoutStore? {
        guard isRequested else { return nil }
        let isOffline = board == .noSignal, hasAlerts = arguments.contains("--ironroad-train-alerts")
        let client = SkillsAPIClient(baseURL: URL(string: "https://ironroad-train-fixture.invalid")!, readKey: "fixture",
                                     appWriteKey: "fixture", transport: { request in
            if isOffline { throw URLError(.notConnectedToInternet) }
            return try respond(to: request)
        })
        let defaults = UserDefaults(suiteName: "ironroad-train-fixture")!
        defaults.removePersistentDomain(forName: "ironroad-train-fixture")
        let store = LiveWorkoutStore(.init(client: { client }, scope: { "fixture" }, energy: { nil },
                                           now: { board == nil ? Date() : instant }, isReady: true,
                                           canLog: !arguments.contains("--ironroad-train-first-look"), defaults: defaults,
                                           files: LiveWorkoutFiles(directory: folder()),
                                           restAlert: hasAlerts ? LocalRestAlert() : nil, askForAlerts: {
                                               guard hasAlerts else { return true }
                                               return (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
                                           }))
        guard let board else { return store }
        store.asDrawn = TrainBoards.drawn
        store.adopt(home: home, opened: board == .padPlan ? TrainBoards.planned : nil, workout: scene?.workout,
                    problem: isOffline ? .noSignal : nil)
        // By the app's own way, so its XP is on its way as it would be.
        if let tap = scene?.tap { store.log(tap) }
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
        case ("GET", 3) where path.prefix(2) == ["train", "routines"]: try APIJSONCoding.encode(board == nil ? start : TrainBoards.planned)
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

    /// One exercise of every sort a player logs.
    static let start = TrainBoards.everySort
}
#endif
