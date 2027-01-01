#if DEBUG
import Foundation
import IronroadCore
import Synchronization
import UserNotifications

/// TRAIN without a server. `--ironroad-train-fixture` answers its reads for the
/// UI tests, with one exercise of each sort. Each launch begins with nothing
/// kept, but with `--ironroad-train-keeps` it finds what the one before left,
/// as a closed app does. `--ironroad-train-draft <newer|damaged|unwritable>`
/// begins with something wrong on the disk. `--ironroad-train-alerts` asks for
/// alerts and sets the rest's, as the real app does. `--ironroad-train-answer`
/// says what becomes of a saved workout. `--ironroad-train-state <board>`
/// opens the real screen with that board's figures and its clocks standing, for
/// the contract's photographs, and so does the name of a `Photograph`. `--ironroad-train-moment <milliseconds>`
/// holds what moves there at that time after the tap, which is on
/// `--ironroad-train-tap <count>` where the board has none of its own. `--ironroad-train-foot` shows a
/// page of Settings, as `Choice` is, from its end. A `Lock` board begins the
/// app's own real panel, whose clock runs: its figures are those of the launch,
/// or of so many milliseconds after it, which leaves time to lock the screen.
/// `--ironroad-train-records-runs` beside the fixture has the Run tile and the panel, and the app's own real recorder.
/// None of them exists in a release build.
enum TrainFixture {
    /// The boards that can be opened, by the names they have in the contract.
    enum Board: String, CaseIterable {
        case noSignal = "TrainNoSignal"
        case routine = "RoutinePage", routineEdit = "RoutineEdit", routineLoad = "RoutineLoad", routineStart = "RoutineStart"
        case padRoutine = "PadRoutine", padRoutineSets = "PadRoutineSets"
        // `design/concepts/2026-12-28-one-routine-screen`. Their routines and their week are in `ChooserBoards`.
        case planRoutines = "PlanRoutines", trainRoutines = "TrainRoutines", trainLongest = "TrainLongest", planAdded = "PlanAdded"
        case routineInTrain = "RoutineInTrain", padTrainRoutines = "PadTrainRoutines", padUpdate = "PadUpdate"
        case update = "Update", newer = "Newer", hevysVersion = "HevyVersion", folders = "Folders"
        case padNewer = "PadNewer", padHevysVersion = "PadHevyVersion", padFolders = "PadFolders"
        case own = "RoutineOwn", ownBlank = "OwnBlank", ownTyping = "OwnTyping", ownFull = "OwnFull", ownNoSignal = "OwnNoSignal"
        case ownCorrect = "OwnCorrect", ownRow = "OwnRow", ownUndo = "OwnUndo"
        case padOwn = "PadRoutineOwn", padOwnWorkout = "PadOwnWorkout", padOwnTall = "PadOwnTall"

        /// An exercise of the player's own, made or corrected from a routine.
        var isOwnInRoutine: Bool {
            [.own, .ownBlank, .ownTyping, .ownFull, .ownNoSignal, .ownCorrect, .ownRow, .ownUndo, .padOwn].contains(self)
        }
        case padPlan = "PadPlan", shrunkOnHome = "Home", shrunkOnLog = "PadTrainShrunk"
        case logRow = "LogRowIronroad", logDetail = "LogDetailIronroad"
        case workout = "Main", workoutUpright = "PadTrainPortrait", workoutNarrow = "PadTrainNarrow", padSet = "PadSet"
        case hit = "Hit", best = "Best", kind = "Kind", load = "Load", loadAdded = "LoadAdded", loadAssist = "LoadAssist"
        case loadDumbbell = "LoadDumbbell", loadMachine = "LoadMachine", dumbbell = "SetsDumbbell", padDumbbell = "PadSetsDumbbell"
        case cable = "SetsCable", padCable = "PadSetsCable", hold = "SetsHold", bodyweight = "SetsBody"
        case setsHeart = "SetsHeart", setsHeartLost = "SetsHeartLost", setsHeartAsking = "SetsHeartAsking"
        case firstTime = "SetsFirst", firstTimeSum = "SetsFirstSum", lastOfExercise = "SetsLastOfExercise", outOfOrder = "SetsOutOfOrder"
        case doneListed = "DoneListed", setRemoved = "SetRemoved"
        case padDoneListed = "PadDoneListed", padDoneListedTall = "PadDoneListedTall", padDoneListedNarrow = "PadDoneListedNarrow"
        case allDone = "SetsAllDone", padAllDone = "PadSetsAllDone"
        case save = "Save", finishEmpty = "FinishEmpty", finishDiscard = "FinishDiscard", finishNoSignal = "FinishNoSignal"
        case finishWaiting = "FinishWaiting", finishTwice = "FinishTwice", logRowWaiting = "LogRowWaiting"
        case padFinish = "PadFinish", padFinishDiscard = "PadFinishDiscard", padFinishNoSignal = "PadFinishNoSignal", padFinishTwice = "PadFinishTwice"
        case restStart = "RestRoadStart", restMid = "RestRoadMid", restEnd = "RestRoadEnd", restNoLine = "RestNoLine", restDumbbell = "RestDumb"
        case restNoPicture = "RestNoPicture", restCable = "RestCable", restSprint = "RestSprint", restFirstSet = "RestFirstSet"
        case restTableReady = "RestTableReady", padRestTable = "PadRestTable"
        case padRestStart = "PadRestStart", padRestMid = "PadRestMid", padRestEnd = "PadRestEnd", padRestReady = "PadRestReady"
        case padRestTall = "PadRestTall", padRestNarrow = "PadRestNarrow"
        case rush = "Rush", rushUp = "RushUp", finish = "Finish", rushDone = "RushDone", rushDoneTwoBests = "RushDoneTwoBests"
        case rushDonePlain = "RushDonePlain", rushNine = "RushNine"
        case padRush = "PadRush", padRushUp = "PadRushUp", padRushDone = "PadRushDone", padRushNarrow = "PadRushNarrow"
        case sprint = "SetsSprint", padSprint = "PadSetsSprint", sprintRunning = "SetsSprintRunning"
        case setRoad = "SetsRoad", padSetRoad = "PadSetsRoad", setRiver = "SetsRiver", padSetRiver = "PadSetsRiver"
        case holdBefore = "HoldBefore", holdGetReady = "HoldGetReady", holding = "Holding", holdLonger = "HoldLonger"
        case holdFirstTime = "HoldFirstTime", holdNoPicture = "HoldNoPicture", stretch = "Stretch"
        case padHoldBefore = "PadHoldBefore", padHoldGetReady = "PadHoldGetReady", padHolding = "PadHolding", padHoldLonger = "PadHoldLonger"
        case swap = "Swap", swapLong = "SwapLong", pick = "RoutinePick", noRoutine = "TrainNoRoutine"
        case choice = "Choice"
        case padHoldFirstTime = "PadHoldFirstTime", padHoldNoPicture = "PadHoldNoPicture"
        // The records away from the workout. Those of a lift's page are in `LiftPageBoards`.
        case liftPage = "LiftPage", liftPageOnce = "LiftPageOnce", padLiftPage = "PadLiftPage", padRecord = "PadTrainRecord"
        case rushDoneRecords = "RushDoneRecords", padRushDoneRecords = "PadRushDoneRecords"
        /// A won pet. `PetResult` and `PetBanner` are outside TRAIN: `PadResultProof` and `PadNoticesProof` open them.
        case petUp = "PetUp", petDone = "PetDone", padPetDone = "PadPetDone", petResult = "PetResult", petBanner = "PetBanner"
        case lock = "LockScreen", lockRestOver = "LockRestOver", lockNoRest = "LockNoRest", lockAllDone = "LockAllDone"
        case lockWaiting = "LockWaiting", lockHold = "LockHold", lockLongName = "LockLongName", lockBodyWeight = "LockBodyWeight"
        case lockRecord = "LockRecord", lockRecordNext = "LockRecordNext"
        // Theirs are in `RunLockProof`.
        case runLock = "RunLock", runLockBehind = "RunLockBehind", runLockPlain = "RunLockPlain", runLockNoHeart = "RunLockNoHeart"
        case runLockPause = "RunLockPause", runLockClock = "RunLockClock"
        // As `runLock`, until the app has been closed for two minutes.
        case runLockOld = "RunLockOld"

        /// On the Lock Screen, where the system keeps the time.
        var isLock: Bool { rawValue.hasPrefix("Lock") || isRunLock }
        // Their figures are in `RunProof`.
        case runPick = "RunPick", runPickNone = "RunPickNone", runPickRefused = "RunPickRefused"
        case runPlain = "RunPlain", runBare = "RunBare", runLooking = "RunLooking", runClock = "RunClock", runHeld = "RunHeld"
        case runDoneRun = "RunDoneRun", runDoneWalk = "RunDoneWalk", runDoneAsk = "RunDoneAsk", runDoneNoSignal = "RunDoneNoSignal"
        case runDoneSame = "RunDoneSame", runDoneDiscard = "RunDoneDiscard", runSavedRun = "RunSavedRun", runSavedWalk = "RunSavedWalk", runDonePlain = "RunDonePlain"
        /// Its Kinetics: before the forge, after it, and too little XP for one.
        case kinForge = "KinForge", kinForged = "KinForged", kinShort = "KinShort"
        // Theirs are in `WrittenRace`.
        case run = "Run", runBehind = "RunBehind", runFar = "RunFar", runPass = "RunPass", runPause = "RunPause", runGhost = "RunGhost"
        /// On the drawn map.
        case runMap = "RunMap", runNear = "RunNear", rideMap = "RideMap", rowMap = "RowMap"
        case padRunMap = "PadRunMap", padRunGhost = "PadRunGhost", padRideMap = "PadRideMap", padRowMap = "PadRowMap"
        case pickDone = "PickDone", pickFast = "PickFast", pickHistory = "PickHist", pickNear = "PickNear", pickPace = "PickPace"
        /// The list of ten from TRAIN and from the week, a page of each sort, and a run for a time (`design/concepts/2026-12-28-one-routine-screen`).
        case exercises = "Exercises", planExercises = "PlanExercises", padExercises = "PadExercises"
        case exerciseRun = "ExerciseRun", exerciseSwim = "ExerciseSwim", planBike = "PlanBike", runTimed = "RunTimed"
        /// The guided stretches, whose figures are in `RunProof`.
        case stretchList = "StretchList", stretchReady = "StretchReady", stretchSides = "StretchSides", stretchHold = "StretchHold"
        case stretchPaused = "StretchPaused", stretchDone = "StretchDone", padStretchReady = "PadStretchReady", padStretch = "PadStretch"
        /// A row by itself, which nothing measures.
        case rowClock = "RowClock", rowDoneAsk = "RowDoneAsk", padRowClock = "PadRowClock"
        /// A ride on a gym's bike that says how far, on one that says nothing, and one outdoors before START.
        case ride = "Ride", rideBehind = "RideBehind", rideLevel = "RideLevel", ridePause = "RidePause", rideGhost = "RideGhost", ridePlain = "RidePlain"
        case rideDone = "RideDone", padRideDone = "PadRideDone"
        /// On an iPad beside a machine that says how far: a treadmill, whose numbers alone are `padRunPlain`, and a bike.
        case padRun = "PadRun", padRunPause = "PadRunPause", padRide = "PadRide", padRidePause = "PadRidePause", padRidePlain = "PadRidePlain"
        case ridePick = "RidePick", rideClock = "RideClock", rideDoneAsk = "RideDoneAsk"
        /// A row on a machine. Those on the way are in `WrittenRow`.
        case row = "Row", rowBehind = "RowBehind", rowPause = "RowPause", rowGhost = "RowGhost", rowPlain = "RowPlain"
        /// Whose are the metres that came after five minutes with nobody there?
        case machineWho = "MachineWho", padMachineWho = "PadMachineWho"
        /// Before a run on a treadmill: those nearby, one that shares no distance, and one that is joined.
        case machineList = "MachineList", padMachineList = "PadMachineList", machineNone = "MachineNone", machineJoined = "MachineJoined"
        case padRow = "PadRow", padRowPause = "PadRowPause", padRowPlain = "PadRowPlain"
        case rowDone = "RowDone", runDoneRow = "RunDoneRow", runSavedRow = "RunSavedRow", padRowDone = "PadRowDone"
        case pickNobody = "PickNobody", pickRun = "PickRun"
        case padRunPick = "PadRunPick", padRunPlain = "PadRunPlain", padRunHeart = "PadRunHeart", padRunTall = "PadRunTall"
        case padRunTallHeart = "PadRunTallHeart", padRunNarrowHeart = "PadRunNarrowHeart"
        case padRunNarrow = "PadRunNarrow", padRunHeld = "PadRunHeld", padRunDone = "PadRunDone", padRunDoneAsk = "PadRunDoneAsk"
        case padRunDoneNoSignal = "PadRunDoneNoSignal", padRunDoneSame = "PadRunDoneSame", padRunSaved = "PadRunSaved"
        case medalLog = "MedalLog", medalPage = "MedalPage", medalHistory = "MedalHist"
        case medalBronze = "MedalBronze", medalSilver = "MedalSilver", medalGold = "MedalGold", medalFirst = "MedalFirst", medalDone = "MedalDone"
        case padMedalGold = "PadMedalGold", padMedalDone = "PadMedalDone"
        case medalPick = "MedalPick", medalTwo = "MedalTwo", medalOne = "MedalOne", medalNear = "MedalNear", medalNone = "MedalNone", medalNew = "MedalNew"
        case medalRun = "MedalRun", medalNumbers = "MedalNumbers", medalPause = "MedalPause"
        /// The medals on the river, on a wide iPad's road and corner map, and on an iPhone's map.
        case medalRow = "MedalRow", medalPad = "MedalPad", medalMap = "MedalMap"

        var isOnMap: Bool { rawValue.hasSuffix("Map") || [.runNear, .padRunGhost].contains(self) }

        /// Its runs have their medals. The boards drawn before there were any have none.
        var isOfMedals: Bool { rawValue.contains("Medal") }
    }

    /// What no board of the contract shows, and a player can still meet. Each is a board's page with one thing different.
    enum Photograph: String, CaseIterable {
        /// `Choice` from its end.
        case choiceFoot = "PhotoChoiceFoot"
        /// `RidePick` before the first ride of all.
        case ridePickNoRides = "PhotoRidePickNoRides"
        /// The question of `MachineWho`, over a gym's bike that tells no distance.
        case machineWhoBike = "PhotoMachineWhoBike"
        /// `MachineList` before its list is opened, with a treadmill near.
        case machineNear = "PhotoMachineNear"
        /// The same with none near, ten seconds on.
        case machineFar = "PhotoMachineFar"
        /// `PadExercises` with a treadmill run chosen and a treadmill near: START is in the list there.
        case padMachineNear = "PhotoPadMachineNear"
        /// The two of them with START pressed, and START with two treadmills near.
        case startAsks = "PhotoStartAsks", startAsksWhich = "PhotoStartAsksWhich", padStartAsks = "PhotoPadStartAsks"

        /// `RunDoneAsk` after a treadmill run that the iPhone's steps came to 4.83 km of.
        case stepsDone = "PhotoStepsDone"
        /// A row of ten minutes behind last time and one in front of it, by the app's own scorer. FINISH and SAVE WORKOUT go on to its result.
        case rowTimed = "PhotoRowTimed", rowTimedWon = "PhotoRowTimedWon"

        /// A gym bike that says nothing, raced by heart rate: its page, the race and its finish.
        case heartPick = "PhotoHeartPick", heartPickNone = "PhotoHeartPickNone"
        case heartRide = "PhotoHeartRide", heartBehind = "PhotoHeartBehind", heartClose = "PhotoHeartClose", heartLost = "PhotoHeartLost"
        case heartPause = "PhotoHeartPause"
        case heartWon = "PhotoHeartWon", heartTie = "PhotoHeartTie", heartBeaten = "PhotoHeartBeaten"

        var isOfHearts: Bool { rawValue.hasPrefix("PhotoHeart") }
        var hasPressedStart: Bool { [.startAsks, .startAsksWhich, .padStartAsks].contains(self) }
        var isOnPad: Bool { [.padMachineNear, .padStartAsks].contains(self) }

        var board: Board {
            switch self {
            case .choiceFoot: .choice
            case .ridePickNoRides: .ridePick
            case .machineWhoBike: .rideClock
            case .machineNear, .machineFar, .startAsks, .startAsksWhich: .machineList
            case .padMachineNear, .padStartAsks: .padExercises
            case .stepsDone: .runDoneAsk
            case .rowTimed, .rowTimedWon: .rowBehind
            case _ where isOfHearts: .rideClock
            default: .rideClock
            }
        }
    }

    private static let arguments = ProcessInfo.processInfo.arguments

    static let stateArgument = "--ironroad-train-state"
    private static let state = arguments.firstIndex(of: stateArgument).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
    static let photograph = state.flatMap(Photograph.init(rawValue:))
    static let board = state.flatMap(Board.init(rawValue:)) ?? photograph?.board
    static let isRequested = board != nil || arguments.contains("--ironroad-train-fixture")
    /// 18:04 on the day the boards are drawn for, 18:31 when all is done, and
    /// 18:32 at its finish. The empty one was finished at 17:43.
    static let instant: Date = {
        if board?.isLock == true { return Date(timeIntervalSinceNow: moment ?? 0) }
        let seconds: TimeInterval = switch board {
        case .allDone, .padAllDone: 1_798_396_260
        case .finishEmpty: 1_798_393_380
        // The Saturday the Log is drawn for, after its Push A.
        case .choice: 1_797_100_440
        case .petResult: 1_798_569_120
        case .some(let board) where board.isFinish: 1_798_396_320
        case .some(let board) where board.isRun: board.runInstant
        case .some(let board) where board.isOfRoutines: ChooserBoards.instant
        default: 1_798_394_640
        }
        return Date(timeIntervalSince1970: seconds)
    }()
    /// The finish as it stands once its result has not come.
    static let showsWaited = board == .finishWaiting
    static let scene = board.flatMap(TrainBoards.scene)
    /// Seconds after the tap, where a board shows something on its way.
    static let moment: Double? = {
        guard board != nil else { return nil }
        if let index = arguments.firstIndex(of: "--ironroad-train-moment"), arguments.indices.contains(index + 1),
           let milliseconds = Double(arguments[index + 1]) { return milliseconds / 1_000 }
        return switch board {
        case .hit: 0.435
        // The light has just met its tail: 1.76 of the pill's own seconds.
        case .best: 2.82
        case .firstTimeSum: 0.35
        // Of the pour: 1,529 into Chest, its banner in place, and 3,437 into Triceps.
        case .rush, .padRush: 0.75
        case .padRushUp: 2.6
        case .rushUp: 4.3
        // The levels have had their banners by 7.9.
        case .petUp: 9.2
        case .petBanner: 0.5
        // You have just gone past, and the words are up.
        case .runPass: 0.5
        // As dark as it gets, and long after the two presses.
        case .runPause: 46
        case .medalPause: 64
        case .padRunPause, .ridePause, .padRidePause, .rowPause, .padRowPause, .runGhost, .rideGhost, .rowGhost, .runNear, .padRunGhost: 42
        // As dark, and the question has long since risen.
        case .machineWho, .padMachineWho: 42
        // Of the climb: each with its medal in the sky.
        case .medalBronze: 2
        case .medalSilver: 2.9
        case .medalGold, .medalFirst, .padMedalGold: 3.4
        case .some(let board) where (board.isRace || board.isRowOnItsWay) && !board.setsUpRun: 0
        case .some(let board) where board.isPaid || board.isRun: 60
        default: nil
        }
    }()

    /// The page of Settings is photographed from its end.
    static let showsFoot = arguments.contains("--ironroad-train-foot") || photograph == .choiceFoot

    static let tapped = arguments.firstIndex(of: "--ironroad-train-tap").flatMap { arguments.indices.contains($0 + 1) ? Int(arguments[$0 + 1]) : nil }

    static var openingPage: ShellDestination? {
        switch board {
        case nil: nil
        case .shrunkOnHome, .petBanner, .planRoutines, .planAdded, .planExercises, .planBike: .home
        case .shrunkOnLog, .logRow, .logDetail, .logRowWaiting, .liftPage, .liftPageOnce, .padLiftPage,
             .medalLog, .medalPage: .adventureLog
        case .choice: .settings
        default: .train
        }
    }

    /// `--ironroad-train-run [metres a second]`: a run that goes by itself.
    private static let runSpeed: Double? = arguments.firstIndex(of: "--ironroad-train-run").map {
        arguments.indices.contains($0 + 1) ? Double(arguments[$0 + 1]) ?? 3 : 3
    }

    @MainActor
    static func arrange(_ place: TrainPlace) {
        if photograph?.hasPressedStart == true {
            Task {
                while place.run.machine?.isOneNear != true { try? await Task.sleep(for: .milliseconds(100)) }
                place.run.press()
            }
        }
        if let board, board.isRun {
            if let photograph, photograph.isOfHearts {
                let written = WrittenHearts(photograph, at: instant)
                place.run.source = written
                if written.stage == nil { place.run.show(written.aim, isChoosing: false) }
            } else if board.isRowOnItsWay {
                place.run.source = WrittenRow(board, at: instant, moment: moment ?? 0)
            } else if board.isRace {
                place.run.source = WrittenRace(board, at: instant, moment: moment)
            } else {
                place.run.source = RunProof(board, at: instant)
            }
            // The boards of the numbers are the slice before the road's.
            place.run.showsRoad = (board.isRow || board == .rideClock || board.isRace) && ![.runPlain, .medalNumbers, .ridePlain, .rowPlain, .padRowPlain, .padRunPlain, .padRidePlain].contains(board)
            place.run.history = [.pickHistory: .newest, .pickFast: .fastest, .pickNear: .nearest, .medalHistory: .fastest][board]
            if board.isOnMap { place.run.view = .map }
            place.run.isChoosing = board == .runDoneDiscard
            place.run.findsMachine = board.machineScript != nil && photograph == nil
            if board.setsUpRun {
                var aim = RunAim()
                if board.machineScript != nil { aim.kind = .init(activity: .running, isIndoor: true) }
                if board == .exerciseSwim {
                    aim.kind = .init(activity: .swimming, isIndoor: true)
                    (aim.choice, aim.target) = (.time, .seconds(1_200))
                } else if board == .exerciseRun {
                    (aim.choice, aim.target) = (.time, .seconds(900))
                } else {
                    if board.isRide { aim.kind = .init(activity: .cycling, isIndoor: false) }
                    aim.target = board == .runPickNone ? .none : .metres(board.isRide ? 20_000 : board == .medalNear ? 15_000 : 6_000)
                }
                place.run.show(aim, isChoosing: false)
            }
        } else if HeartRaceTrial.isOn {
            place.run.source = LiveRunSource(HeartRaceTrial.begin(), client: { nil }, inbox: PhoneOutcomeInbox(clientProvider: { nil }), refresh: {}, lifts: nil)
        } else if board == nil, let speed = runSpeed {
            place.run.source = RunProof(speed: speed)
        } else if ChooserBoards.isOn {
            place.run.source = RunProof(speed: 3)
        }
        switch board {
        case .exercises: place.list = .exercises
        case .padExercises:
            place.list = .exercises
            var aim = RunAim()
            (aim.choice, aim.target) = (.time, .seconds(900))
            if photograph?.isOnPad == true { aim.kind = .init(activity: .running, isIndoor: true) }
            place.run.show(aim, isChoosing: false, isAlone: false)
        case .stretchList: place.list = .exercises
        case .stretchReady: place.run.setUpStretches()
        case .padStretchReady:
            place.run.chooseStretches()
            place.list = .exercises
        case .padPlan, .routine, .routineEdit, .routineLoad, .routineStart, .padRoutine, .padRoutineSets:
            place.isRoutineOpen = true
            guard let routine, [.routineEdit, .routineLoad, .padRoutineSets].contains(board) else { return }
            let open = routine.routine.exercises[0]
            place.routineExercise = open.id
            if board == .routineLoad, let set = open.sets.first(where: { !$0.set.isWarmUp }) {
                place.panel = .weight(.init(block: open.id, row: set.id))
            }
        case .newer, .padNewer, .routineInTrain: place.isRoutineOpen = true
        case .padHevysVersion: place.lookedAtID = ChooserBoards.newerID
        case .hevysVersion, .folders, .padFolders:
            place.isRoutineOpen = true
            place.panel = [.folders, .padFolders].contains(board) ? .folders : .hevysVersion
        // The list itself, which TRAIN is, or the week, which is `ChooserBoards.arrange`'s.
        case .some(let board) where board.isOfRoutines: break
        case .some(let board) where board.isOwnInRoutine || board == .pick:
            place.isRoutineOpen = true
            if board != .padOwn { place.panel = .addExercises }
            place.ownExercise = TrainBoards.form(for: board)
        case .shrunkOnHome, .shrunkOnLog: break
        default:
            place.isWorkoutOpen = scene != nil
            place.panel = scene?.panel
            place.ownExercise = board.flatMap(TrainBoards.form)
            if let workout = scene?.workout, workout.restFace == .road { place.showRoad(after: workout.rest?.after) }
            // The board with the clock in the set's card is the road shrunk.
            if board == .sprintRunning, let clock = scene?.workout.distanceClock { place.shrinkSetRoad(clock) }
        }
    }

    @MainActor
    static func makeStore() -> LiveWorkoutStore? {
        guard isRequested else { return nil }
        let isOffline = board == .noSignal || board == .logRowWaiting && asked == nil, hasAlerts = arguments.contains("--ironroad-train-alerts")
        let client = SkillsAPIClient(baseURL: URL(string: "https://ironroad-train-fixture.invalid")!, readKey: "fixture",
                                     appWriteKey: "fixture", transport: { request in
            if isOffline { throw URLError(.notConnectedToInternet) }
            return try respond(to: request)
        })
        let defaults = UserDefaults(suiteName: "ironroad-train-fixture")!
        defaults.removePersistentDomain(forName: "ironroad-train-fixture")
        let store = LiveWorkoutStore(.init(client: { client }, scope: { "fixture" }, energy: { nil },
                                           now: { board == nil || board?.isLock == true ? Date() : instant }, isReady: true,
                                           canLog: true, defaults: defaults,
                                           files: LiveWorkoutFiles(directory: folder()),
                                           restAlert: hasAlerts ? LocalRestAlert() : nil, askForAlerts: {
                                               guard hasAlerts else { return true }
                                               return (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
                                           }, resultWait: .seconds(2), undoWait: board == .setRemoved ? .seconds(86_400) : .seconds(6)))
        guard let board else { return store }
        store.exerciseList.adopt((board == .ownRow || board == .ownCorrect ? [TrainBoards.carry] : []) + (board == .pick ? TrainBoards.exercisesToPick : TrainBoards.exerciseList),
                                 removed: board == .ownUndo ? TrainBoards.carry : nil)
        store.asDrawn = TrainBoards.drawn
        store.skillsAsDrawn = board.isFinish ? TrainBoards.finishGains : nil
        store.adopt(home: shelf.withLock { $0.shown }, routine: routine, workout: scene?.workout,
                    problem: isOffline ? .noSignal : nil, rivalProfile: scene?.rivalProfile)
        if [Board.update, .padUpdate].contains(board) { Task { await store.refreshRoutines() } }
        // By the app's own way, so its XP is on its way as it would be.
        if let tap = scene?.tap { store.log(tap) }
        // Its first set, so the rest after the second goes on.
        if board == .setRemoved, let block = store.workout?.blocks[1] { store.removeSet(.init(block: block.id, row: block.rows[0].id)) }
        // By the app's own way too: what the server says is in `respond`.
        if [Board.finishNoSignal, .finishWaiting, .finishTwice, .padFinishNoSignal, .padFinishTwice].contains(board) || board.isPaid {
            Task { await store.save() }
        }
        return store
    }

    /// The workout as the Log has it, with sample rewards for the records board.
    @MainActor static var pourServices: WorkoutPourServices {
        WorkoutPourServices(readWorkout: { _ in
            guard let detail = board?.collected else { throw URLError(.notConnectedToInternet) }
            return detail
        }, openSealedReward: { id in
            guard board == .rushDoneRecords else { throw URLError(.notConnectedToInternet) }
            return OpenDropsResponse(workoutID: id, items: [
                .init(itemID: "lamp_lesser", quantity: 2), .init(itemID: "preservation_potion", quantity: 1)
            ], opened: true, duplicate: false)
        })
    }

    /// Its own, so that no real workout is touched, set out as the launch asks.
    @MainActor
    private static func folder() -> URL {
        let files = FileManager.default
        let url = files.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("TrainFixture", isDirectory: true)
        func lock(_ isLocked: Bool) { try? files.setAttributes([.posixPermissions: isLocked ? 0o500 : 0o700], ofItemAtPath: url.path) }
        lock(false)
        if !arguments.contains("--ironroad-train-keeps") { try? files.removeItem(at: url) }
        if board == .logRowWaiting { try? LiveWorkoutFiles(directory: url).write(TrainLogBoards.waiting, scope: "fixture") }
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
        if request.httpMethod == "POST", path == ["train", "workouts"] { return try save(request, url) }
        if path.count >= 3, path.prefix(2) == ["train", "routines"], request.httpMethod != "GET" { return try keep(request, url, path) }
        if path.count == 3, path.prefix(2) == ["train", "exercises"] { return try keepExercise(request, url) }
        if path == ["train", "figures"], board != .noRoutine { return try figures(url) }
        if path == ["forecast", "routines", "refresh"] {
            let brought = XPForecastRoutineLibraryPayload(fetchedAt: instant, problem: nil, folders: [], weekXP: nil, weekKinetics: nil,
                                                          update: [Board.update, .padUpdate].contains(board) ? ChooserBoards.update : .init(added: [], updated: 0, newer: 0))
            return (try APIJSONCoding.encode(brought), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        let body: Data? = switch (request.httpMethod ?? "GET", path.count) {
        case ("GET", 1) where path == ["train"]: try APIJSONCoding.encode(shelf.withLock { $0.shown })
        case ("GET", 4) where path.prefix(2) == ["train", "routines"] && path[3] == "hevy":
            try APIJSONCoding.encode(HevyVersionPayload(revision: "two", start: ChooserBoards.hevys))
        case ("GET", 3) where path.prefix(2) == ["train", "plans"] && ChooserBoards.isOn: try ChooserBoards.start(plan: path[2]).map(APIJSONCoding.encode)
        case ("GET", 3) where path.prefix(2) == ["train", "routines"] && ChooserBoards.isOn && kept.withLock({ $0.isEmpty }):
            try ChooserBoards.start(routine: path[2]).map(APIJSONCoding.encode)
        case ("GET", 3) where path.prefix(2) == ["train", "routines"]: try APIJSONCoding.encode(kept.withLock { kept in kept[path[2]] ?? kept.values.first { $0.sourceRoutineID == path[2] } }.map(start.carrying) ?? routine ?? (board == nil ? start : TrainBoards.planned))
        default: nil
        }
        return (body ?? Data(), HTTPURLResponse(url: url, statusCode: body == nil ? 404 : 200, httpVersion: nil, headerFields: nil)!)
    }

    /// The routine a board is of.
    static let routine: TrainStartPayload? = switch board {
    case .padPlan: TrainBoards.planned
    case .routine, .routineEdit, .routineLoad, .padRoutine, .padRoutineSets, .pick: TrainBoards.own(TrainBoards.planned)
    case .some(let board) where board.isOwnInRoutine: TrainBoards.own(TrainBoards.planned)
    case .routineStart: TrainBoards.starter.carrying(StarterRoutines.all[1].document(at: instant))
    case .routineInTrain: ChooserBoards.dayFive
    case .newer, .hevysVersion, .folders, .padNewer, .padHevysVersion, .padFolders: TrainBoards.own(ChooserBoards.fullBody, id: "re")
    default: nil
    }

    /// The routines changed here, as a server would have them.
    private static let kept = Mutex<[String: RoutineDocument]>([:])

    /// What the exercises asked for would pay: each like another of its sort.
    private static func figures(_ url: URL) throws -> (Data, URLResponse) {
        let ids = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "ids" }?.value?.split(separator: ",").map(String.init) ?? []
        let known = TrainBoards.planned.figures
        let read = TrainFiguresPayload(player: known.player, exercises: ids.compactMap { id in
            if let own = known.exercises.first(where: { $0.templateID == id }) { return own }
            if let own = made.withLock({ $0[id] }) {
                let shares: [(Skill, Double)] = [(own.main, 1)] + own.others.map { ($0, 0.33) }
                return TrainExerciseFigures(templateID: id, title: own.name, entryKind: own.counted.entryKind, needsWeight: false,
                                            shares: shares.map { .init(skill: $0.0.rawValue, share: $0.1) }, lastSets: [])
            }
            guard let listing = TrainBoards.exerciseList.first(where: { $0.id == id }) else { return nil }
            return TrainExerciseFigures(templateID: id, title: listing.title, entryKind: listing.entryKind, needsWeight: listing.entryKind == .weighted,
                                        shares: listing.mainSkills.map { .init(skill: $0.rawValue, share: 1) }, lastSets: listing.last?.sets ?? [])
        })
        return (try APIJSONCoding.encode(read), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }

    /// The exercises made here, as a server would have them.
    private static let made = Mutex<[String: OwnExercise]>([:])

    private static func keepExercise(_ request: URLRequest, _ url: URL) throws -> (Data, URLResponse) {
        if board == .ownNoSignal { throw URLError(.notConnectedToInternet) }
        guard request.httpMethod == "PUT" else {
            return (Data(), HTTPURLResponse(url: url, statusCode: 204, httpVersion: nil, headerFields: nil)!)
        }
        let sent = try APIJSONCoding.decode(OwnExercisePayload.self, from: request.httpBody ?? Data())
        made.withLock { $0[sent.exercise.id] = sent.exercise }
        return (try APIJSONCoding.encode(sent), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }

    /// The routines as a server would keep them: which are gone, and where each is.
    private struct Shelf {
        var gone: Set<String> = []
        var folders = ChooserBoards.folders
        var places: [String: Int] = ChooserBoards.isOn ? ChooserBoards.places : ["pull-b": 7, "legs": 7, "shoulders": -1]
        var isNewer = ChooserBoards.hasNewer
        private let newer = ChooserBoards.newerID

        func count(_ id: Int?) -> Int { home.routines.count { !gone.contains($0.routineID) && places[$0.routineID] == id } }

        var shown: TrainHomePayload {
            func card(_ card: TrainRoutineCard) -> TrainRoutineCard? {
                guard !gone.contains(card.routineID) else { return nil }
                let folder = places[card.routineID]
                return TrainRoutineCard(routineID: card.routineID, title: card.title, folderTitle: folders.first { $0.id == folder }?.title, source: card.source,
                                        exerciseCount: card.exerciseCount, setCount: card.setCount, minutes: card.minutes, lastXP: card.lastXP,
                                        lastDoneAt: card.lastDoneAt, skills: card.skills, templateIDs: card.templateIDs, inReach: card.inReach,
                                        recordInReach: card.recordInReach,
                                        isFromHevy: card.source == "hevy" || isNewer && card.routineID == newer,
                                        isNewerInHevy: isNewer && card.routineID == newer, folderID: folder)
            }
            return TrainHomePayload(schemaVersion: 1, parts: home.parts, suggested: home.suggested.flatMap(card), routines: home.routines.compactMap(card),
                                    problem: nil, fetchedAt: home.fetchedAt,
                                    folders: folders.map { RoutineFolder(folderID: $0.id, title: $0.title, count: count($0.id)) }.filter { $0.count > 0 }, planned: home.planned)
        }
    }

    private static let shelf = Mutex(Shelf())

    /// What the server says to a change, a move and the end of a routine.
    private static func keep(_ request: URLRequest, _ url: URL, _ path: [String]) throws -> (Data, URLResponse) {
        func answer(_ status: Int, _ body: Data) -> (Data, URLResponse) {
            (body, HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
        // A changed one goes by its own ID, and its card by the first one.
        let id = kept.withLock { $0[path[2]]?.sourceRoutineID } ?? path[2]
        switch (request.httpMethod, path.dropFirst(3).first) {
        case ("PUT", "folder"):
            let sent = try APIJSONCoding.decode(RoutineMoveRequest.self, from: request.httpBody ?? Data())
            let folder = shelf.withLock { shelf -> RoutineFolder? in
                switch sent.place {
                case .none: shelf.places[id] = nil
                case .folder(let folder): shelf.places[id] = folder
                case .new(let title):
                    let new = min(0, shelf.folders.map(\.id).min() ?? 0) - 1
                    shelf.folders.append((new, title))
                    shelf.places[id] = new
                }
                return shelf.folders.first { $0.id == shelf.places[id] }.map { RoutineFolder(folderID: $0.id, title: $0.title, count: shelf.count($0.id)) }
            }
            return answer(200, try APIJSONCoding.encode(RoutineMovedPayload(folder: folder)))
        case ("PUT", "hevy"):
            shelf.withLock { $0.isNewer = false }
            return answer(204, Data())
        case ("DELETE", nil):
            shelf.withLock { _ = $0.gone.insert(id) }
            return answer(204, Data())
        case ("POST", "restore"):
            shelf.withLock { _ = $0.gone.remove(id) }
            let back = kept.withLock { $0[path[2]] } ?? (routine ?? TrainBoards.planned).routine
            return answer(200, try APIJSONCoding.encode(RoutinePayload(routine: back)))
        case ("PUT", nil): break
        default: return answer(404, Data())
        }
        let sent = try APIJSONCoding.decode(RoutineSaveRequest.self, from: request.httpBody ?? Data())
        var document = sent.routine
        document.revision = sent.baseRevision + 1
        kept.withLock { $0[document.id] = document }
        return answer(200, try APIJSONCoding.encode(RoutinePayload(routine: document)))
    }

    private static let asked = arguments.firstIndex(of: "--ironroad-train-answer")
        .flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }

    /// What the server says to a workout: `--ironroad-train-answer
    /// <pending|weight|none|there|refused>`, or what the board is of. One the player
    /// keeps beside the other is taken.
    private static func save(_ request: URLRequest, _ url: URL) throws -> (Data, URLResponse) {
        let answer = switch board {
        case .finishNoSignal, .padFinishNoSignal: "none"
        case .finishTwice, .padFinishTwice: "there"
        default: asked ?? "pending"
        }
        if answer == "refused" {
            let refusal = Data(#"{"error":{"code":"logged_workout_invalid","message":"No.","reason":"title"}}"#.utf8)
            return (refusal, HTTPURLResponse(url: url, statusCode: 400, httpVersion: nil, headerFields: nil)!)
        }
        let sent = try APIJSONCoding.decode(LoggedWorkoutSubmission.self, from: request.httpBody ?? Data())
        let reply: (Int, Data)
        switch answer {
        case "none": throw URLError(.notConnectedToInternet)
        case "there" where !sent.keepBoth:
            reply = try (409, APIJSONCoding.encode(AlreadyInLogPayload(
                error: .init(code: "already_in_log", message: "Already in your Log."), workoutID: "push-a", title: sent.title,
                startedAt: sent.startedAt, endedAt: sent.endedAt.addingTimeInterval(-60))))
        default:
            reply = try (200, APIJSONCoding.encode(LoggedWorkoutReceipt(
                schemaVersion: 1, workoutID: LoggedWorkouts.workoutID(for: sent.id), state: .pending, duplicate: false, resultID: nil,
                needsWeight: answer == "weight" ? true : nil)))
        }
        return (reply.1, HTTPURLResponse(url: url, statusCode: reply.0, httpVersion: nil, headerFields: nil)!)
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
        if ChooserBoards.isOn { return ChooserBoards.home }
        if board == .noRoutine {
            return TrainHomePayload(schemaVersion: 1, parts: .init([.lift]), suggested: nil, routines: [], problem: nil, fetchedAt: instant)
        }
        let routines = [
            pushACard(inReach: []),
            card("pull-b", "Pull B", sets: 16, minutes: 42, xp: 11_908, skills: [.back, .biceps, .forearms],
                 templates: ["55E6546F", "6A6C31A5", "F1E57334", "37FCC2BB", "7E3BC8B6"],
                 inReach: [.init(skill: Skill.biceps.rawValue, from: 49, to: 50), .init(skill: Skill.forearms.rawValue, from: 47, to: 48)]),
            card("legs", "Legs", sets: 16, minutes: 49, skills: [.quads, .hamstrings, .calves],
                 templates: ["D04AC939", "B8127AD1", "AA52E8D2"]),
            card("shoulders", "Shoulders, Arms and a Bit of Core", source: "ironroad", sets: 12, minutes: 29,
                 skills: [.shoulders, .biceps, .core], templates: ["7B8D84E8", "422B08F1", "7E3BC8B6"]),
        ]
        let running: Set<TrainPart> = board?.machineScript == nil && photograph?.isOnPad != true ? [.lift, .run] : [.lift, .run, .machines]
        // With `--ironroad-train-run` as well, `--ironroad-train-stretch` can be played by hand.
        let stretches = board?.isStretch == true || arguments.contains("--ironroad-train-stretch")
        return TrainHomePayload(
            schemaVersion: 1, parts: stretches ? .init([.lift, .run, .stretch])
                : .init(board?.isLock == true ? [.lift, .lockScreen]
                                           : arguments.contains("--ironroad-train-records-runs") ? [.lift, .run, .lockScreen]
                                           : board?.isRun == true || runSpeed != nil ? running : [.lift]),
            suggested: pushACard(inReach: [.init(skill: Skill.chest.rawValue, from: 55, to: 56),
                                           .init(skill: Skill.triceps.rawValue, from: 50, to: 51)]),
            routines: routines, problem: nil, fetchedAt: instant)
    }()

    /// How far off each level is on the boards, for the tiles in reach and
    /// Home's strongest skills.
    static let skills: [(skill: Skill, level: Int, xpLeft: Int)] = ChooserBoards.isOn ? ChooserBoards.levels :
        [(.chest, 55, 2_429), (.triceps, 50, 4_900), (.biceps, 49, 2_691), (.forearms, 47, 1_104),
         (.endurance, 61, 30_300), (.back, 58, 16_200)]

    /// One exercise of every sort a player logs.
    static let start = TrainBoards.everySort
}
#endif
