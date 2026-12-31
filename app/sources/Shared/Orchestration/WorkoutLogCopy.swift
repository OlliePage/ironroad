import Foundation
import IronroadCore

/// What a routine's page has to say about a change to it.
enum RoutineNotice: Equatable {
    case ownVersion, exerciseRemoved, routineDeleted
    /// To the folder of that name, or out of its folder.
    case moved(String?)
    /// Which of the two versions is the routine now.
    case yoursStays, hevysNow
    case notSavedYet, changedElsewhere, deletedElsewhere, notDeleted, notMoved, notChanged, notOpened, refused

    static let all: [RoutineNotice] = [
        .ownVersion, .exerciseRemoved, .routineDeleted, .moved("Winter block"), .moved(nil), .yoursStays, .hevysNow,
        .notSavedYet, .changedElsewhere, .deletedElsewhere, .notDeleted, .notMoved, .notChanged, .notOpened, .refused
    ]
}

/// The words of TRAIN and of a workout logged in Ironroad, in one table so
/// that `DisplayCopyRegistry` can judge them. They register under
/// `workoutLog`, which may name an exercise, a load and a set, because logging
/// one has to; the rest of the app may not.
public enum WorkoutLogCopy {
    /// The tab's own (`ShellDestination.train`). The Lock Screen's extension has this file and not that one.
    public static let title = "Train", compactTitle = "TRAIN"
    public static let start = "START"
    /// Over the list of routines, and why one of them is ticked.
    public static let trainNow = "TRAIN NOW", plannedForToday = "Planned for today", longestSince = "Longest since you did it"
    public static let inReach = "IN REACH TODAY"
    public static let noRoutines = "Your routines show here"
    public static let noSignal = "No signal"
    public static let serverBusy = "Ironroad isn't answering"
    public static let tryAgain = "Try again"
    public static let warmUp = "Warm-up set"

    public static let finish = "Finish"
    public static let finishAll = "FINISH"
    public static let allSetsDone = "All sets done"
    /// On a set of a finished exercise, on the Watch.
    public static let change = "Change"
    /// Under the name of an exercise with nothing left to do.
    public static let finished = "Finished"
    public static let nextExercise = "NEXT EXERCISE"
    public static let addSet = "Add a set"
    public static let startNow = "START NOW"
    public static let done = "DONE"
    /// A hold: its ring, and the strip in the ring's place.
    public static let typeIt = "Type it"
    public static let getIntoPlace = "Get into place"
    public static let stop = "Stop"
    public static let holdLonger = "HOLD LONGER"
    /// Under its ring: what follows it, and the level it works towards.
    public static let then = "Then"
    static let topLevel = "The top level"
    static func toGo(_ xp: String) -> String { "\(xp) to go" }
    static func levelAtSave(_ level: Int) -> String { "\(level) when you save" }
    public static let firstTime = "First time"
    public static let xpWaiting = "XP waiting"
    /// The heads of the set table.
    public static let setHead = "Set", lastHead = "Last", xpHead = "XP"
    public static let kilogramsHead = "kg", repsHead = "reps", secondsHead = "seconds", metresHead = "m", timeHead = "time"
    public static let setType = "Set type"
    public static let normalSet = "Normal set", failureSet = "Failure set", dropSet = "Drop set", removeSet = "Remove set"
    /// Beside `undo`, once a set that was done has been taken out.
    public static let setRemoved = "Set removed"
    /// Under the weight, whose own unit is beside it.
    public static let eachHand = "each hand", added = "added", ofHelp = "of help"
    /// Where the clock stood, once a rest has ended.
    public static let ready = "Ready"
    public static let lastSet = "Last set"
    /// The alert when a rest ends on a locked screen.
    public static let restIsOver = "Rest is over"

    /// The Lock Screen's panel, beside `allSetsDone`, `finish` and `xpWaiting`.
    public static let restHead = "Rest", logSet = "Log set", open = "Open", fifteenMore = "+15 s", oneRepFewer = "−1", oneRepMore = "+1"
    /// Its row in Settings.
    public static let lockScreenPanel = "Lock Screen panel", whileLocked = "Your workout, without unlocking"
    public static let liveActivitiesOff = "Live Activities are off for Ironroad in the Settings app."
    public static let bluetoothOff = "Bluetooth is off for Ironroad in the Settings app."

    /// At the head of the line on the rest road.
    public static func heading(_ kind: RestLine.Kind) -> String { kind == .note ? "Your note" : "Did you know?" }
    /// The player's own past of the exercise that comes next. Never its name. In
    /// 70 characters, which is what two lines hold, and only what the record can
    /// show: it knows when a lift was first logged, not first done, and a set
    /// logged a minute ago may have passed a best or a total. Nil for a fact this
    /// app does not know.
    public static func history(_ fact: LiftHistoryFact, now: Date) -> String? {
        let set = fact.weightKilograms.flatMap { kilograms in
            fact.repetitions.map { "\(KilogramCopy.liftedKilograms(kilograms)) × \(number($0))" }
        }
        let day = fact.date.map { RaceWords.day($0, now: now, calendar: FadingNoticeCopy.london) }
        switch fact.knownKind {
        case .timesDone: return fact.count.map { "Today is the \($0)th day you have logged this." }
        case .yearAgo: return set.map { "A year ago \(fact.count == 0 ? "today" : "this week") your best here was \($0)." }
        case .longGap: return fact.count.map { "It is \($0) days since you last logged this." }
        case .risingRun: return fact.count.map { "Before today, your best here had gone up \($0) times running." }
        case .fallingRun: return fact.count.map { "Before today, your best here had gone down \($0) times running." }
        case .lastTime: return set.map { "Last time your best here was \($0)." }
        case .bestSet:
            guard let set, let day else { return nil }
            return "Before today, your best here was \(set), on \(day)."
        case .addedSinceFirst:
            return fact.weightKilograms.map { "Before today, you had added \(KilogramCopy.liftedKilograms($0)) since you first logged this." }
        case .lostSinceFirst:
            return fact.weightKilograms.map { "Last time you lifted \(KilogramCopy.liftedKilograms($0)) less than when you first logged this." }
        case .firstTime:
            guard let set, let day else { return nil }
            return "You first logged this on \(day), with \(set)."
        case .lifetimeWeight:
            // Never more than was lifted.
            return fact.weightKilograms.map { "Before today, you had lifted \(KilogramCopy.trimmedDecimal(($0 / 1_000).rounded(.down))) tonnes here." }
        case nil: return nil
        }
    }
    /// Beside the weight on the rest road: what to do before the next set.
    public static func advice(_ advice: PlateRule.Advice) -> String {
        switch advice {
        case .eachSide(let plates): "\(plates.map(number).joined(separator: " + ")) each side"
        case .add(let kilograms): "Add \(number(kilograms)) each side"
        case .takeOff(let kilograms): "Take off \(number(kilograms)) each side"
        case .justTheBar: "Just the bar"
        case .inEachHand(let kilograms): "\(number(kilograms)) in each hand"
        }
    }

    /// On the pill as a record falls: which it is, and by itself at the right its figure.
    public static func recordName(_ line: RecordLine) -> String {
        switch line {
        case .record(.oneRepMax, _, _): "Best one-rep max"
        case .record(.heaviestWeight, _, let load): LiftRecordCopy.heaviest(load)
        case .record(.mostReps, _, _): "Most reps"
        case .record(.biggestSet, _, _): "Biggest set"
        case .moreThanYouWeigh: "More than you weigh"
        }
    }
    public static func recordFigure(_ line: RecordLine) -> String {
        switch line {
        case .record(.mostReps, let count, _): number(count)
        case .record(.heaviestWeight, let kilograms, let load): KilogramCopy.liftedKilograms(kilograms, load: load)
        case .record(_, let kilograms, let load): KilogramCopy.kilograms(kilograms, load: load)
        case .moreThanYouWeigh(let kilograms): KilogramCopy.liftedKilograms(kilograms)
        }
    }

    /// Both at once, on the Lock Screen: "Best one-rep max, 104 kg".
    static func record(_ line: RecordLine) -> String { "\(recordName(line)), \(recordFigure(line))" }

    /// Under the weight of a barbell: the whole of what goes on it.
    static func onTheBar(_ load: PlateRule.Load) -> String {
        if load.isLighterThanBar { return "Lighter than the bar" }
        if load.leftOver > 0 { return "\(number(load.leftOver)) kg more than these plates make" }
        return advice(load.eachSide.isEmpty ? .justTheBar : .eachSide(load.eachSide))
    }

    public static func rest(_ clock: String) -> String { "Rest \(clock)" }
    public static func last(_ figure: String) -> String { "Last \(figure)" }
    /// Beside a workout's own XP, which says the unit.
    public static func lastTotal(_ xp: String) -> String { "Last time \(xp)" }
    public static func alertsOff(on device: String) -> String {
        "Notifications are off, so a locked \(device) stays quiet when rest ends."
    }

    /// What is wrong with the workout kept on `device` ("iPhone").
    public static func updateToFinish(on device: String) -> String { "Update Ironroad to finish the workout already on this \(device)." }
    public static func damagedAndKept(on device: String) -> String {
        "The last workout on this \(device) could not be read. Its file has been kept."
    }
    public static func couldNotOpen(on device: String) -> String { "This \(device) could not open your last workout. Try again." }
    /// Nearly always a full disk. The change is tried again with the next one,
    /// and each time the player comes back to the app.
    public static func couldNotKeep(on device: String) -> String {
        "This \(device) could not keep your last change. Keep Ironroad open. If this stays, free some storage in Settings."
    }
    /// The same of finished ones that have not been sent.
    public static func updateToSend(on device: String) -> String { "Update Ironroad to send a finished workout kept on this \(device)." }
    public static func unsentCouldNotBeRead(on device: String) -> String {
        "A finished workout on this \(device) could not be read, so it was not sent. Its file has been kept."
    }

    // A routine's own page.
    public static let deleteRoutine = "Delete routine", routines = "Routines", newRoutine = "NEW ROUTINE", anotherRoutine = "New routine"
    public static let makeYourOwn = "MAKE YOUR OWN", threeToStart = "Three to start you off.", changeAnything = "Change anything you like."
    public static let undo = "Undo", restLabel = "rest", addWeight = "Add kg"
    public static let noExercisesYet = "No exercises yet"
    public static func noWeightYet(sets count: Int) -> String { "\(sets(count)), no weight yet" }
    static func routineNotice(_ kind: RoutineNotice) -> String {
        switch kind {
        case .ownVersion: "Your own version now. The one in Hevy stays as it was."
        case .exerciseRemoved: "Exercise removed"
        case .routineDeleted: "Routine deleted"
        case .moved(let folder): folder.map { "Moved to \($0)" } ?? "Moved out of its folder"
        case .yoursStays: "Yours stays."
        case .hevysNow: "Hevy's version now."
        case .notSavedYet: "Not saved yet. It goes when there is signal."
        case .changedElsewhere: "Changed on another device. This is the newest copy."
        case .deletedElsewhere: "Deleted on another device."
        case .notDeleted: "Not deleted. That needs a signal."
        case .notMoved: "Not moved. That needs a signal."
        case .notChanged: "Not changed. That needs a signal."
        case .notOpened: "That needs a signal."
        case .refused: "Ironroad could not keep that change."
        }
    }

    // Hevy's routines, which Ironroad keeps.
    public static let newerInHevy = "Newer in Hevy", look = "LOOK", newRow = "New"
    public static let hevysVersion = "HEVY'S VERSION", keepMine = "Keep mine", useHevys = "Use Hevy's"
    public static let moveToFolder = "Move to a folder", noFolder = "No folder", newFolder = "New folder"
    public static let nameTheFolder = "Name the folder", moveIn = "Move"
    /// What a refresh brought. Nil from a server that does not say.
    static func update(_ update: RoutineUpdate?, problem: Bool) -> String? {
        if problem { return "Hevy did not answer. Your routines are as they were." }
        guard let update else { return nil }
        let parts = [(update.added.count, "added"), (update.updated, "updated"), (update.newer, "newer in Hevy")].filter { $0.0 > 0 }
        return parts.isEmpty ? "Nothing new in Hevy" : parts.map { "\($0.0) \($0.1)" }.joined(separator: ", ")
    }
    /// The same of a refreshed list. A player whose Hevy was never read is not
    /// told that it did not answer.
    static func update(_ library: XPForecastRoutineLibraryPayload) -> String? {
        update(library.update, problem: library.problem != nil && library.fetchedAt != nil)
    }
    /// Hevy's exercises in order, then those only the player has. The first of
    /// an exercise is held against the first. `mark` says how the player's own
    /// differs, and is nil where it does not: a weight alone is no difference.
    static func hevysVersion(_ hevys: RoutineDocument, mine: RoutineDocument) -> [(exercise: RoutineDocument.Exercise, mark: String?)] {
        var left = mine.exercises
        func working(_ exercise: RoutineDocument.Exercise) -> Int { exercise.sets.count { !$0.set.isWarmUp } }
        func contents(_ exercise: RoutineDocument.Exercise) -> [LoggedSet] {
            exercise.sets.map { LoggedSet(kind: $0.set.kind, repetitions: $0.set.repetitions, durationSeconds: $0.set.durationSeconds, distanceMetres: $0.set.distanceMetres) }
        }
        let theirs = hevys.exercises.map { exercise -> (exercise: RoutineDocument.Exercise, mark: String?) in
            guard let index = left.firstIndex(where: { $0.templateID == exercise.templateID }) else { return (exercise, "not in yours") }
            let own = left.remove(at: index)
            if working(own) != working(exercise) { return (exercise, "yours has \(working(own))") }
            let isSame = contents(own) == contents(exercise) && own.restSeconds == exercise.restSeconds && (own.notes ?? "") == (exercise.notes ?? "")
            return (exercise, isSame ? nil : "changed")
        }
        return theirs + left.map { ($0, "Only in yours") }
    }

    // The finish.
    public static let saveWorkout = "SAVE WORKOUT", keepGoing = "Keep going", keepGoingAlone = "KEEP GOING", discard = "Discard"
    public static let noSetsYet = "No sets yet"
    public static let xpOnItsWay = "XP on its way"
    public static let saved = "Saved"
    public static func saved(on device: String) -> String { "Saved on this \(device)" }
    public static let sendsWithSignal = "Sends when there is signal"
    /// Nothing is paid until the player has said what they weigh, which a Watch cannot be told.
    public static let waitingForWeight = "Waiting for your weight", giveYourWeight = "GIVE YOUR WEIGHT"
    public static let giveWeightOnPhone = "Give your weight on the iPhone"
    /// Said in Settings and at the finish, because deleting the app would lose them.
    public static func notSentYet(_ count: Int) -> String { count == 1 ? "1 workout not sent yet" : "\(count) workouts not sent yet" }
    private static func goWithSignal(_ count: Int) -> String { "\(count == 1 ? "It goes" : "They go") when there is signal." }
    public static func notSentYetNote(_ count: Int) -> String { "\(notSentYet(count)). \(goWithSignal(count))" }
    public static func keepIronroad(_ count: Int) -> String {
        "\(goWithSignal(count)) Deleting Ironroad before then would lose \(count == 1 ? "it" : "them")."
    }
    /// Under the total once it is being paid.
    public static let xp = "XP"
    public static func xpOnLastTime(_ gain: Int) -> String { "\(xp), \(onLastTime(gain))" }
    /// "879 more than last time", "571 less than last time".
    public static func onLastTime(_ gain: Int) -> String {
        gain == 0 ? "the same as last time" : "\(XPFormat.whole(gain)) \(gain > 0 ? "more" : "less") than last time"
    }
    /// The same where a run stood in the workout. Its XP is in the total above, and last time's figure is of the lifts alone.
    public static func liftsOnLastTime(_ gain: Int) -> String { "\(xp), lifts \(onLastTime(gain))" }
    /// The prizes beneath the skills: what each is, and a word on it.
    public static let struck = "struck", beatLastTime = "beat last time"
    /// Under the sets that beat last time's, how many did not reach them.
    public static func setsShort(_ count: Int) -> String { "\(count) fell short" }
    /// In the Log, which has no figure above it: "571 XP less than last time", and on the workout's own page the day of it.
    static func xpInLog(_ gain: Int, day: String? = nil) -> String {
        let ending = day.map { ", \($0)" } ?? ""
        return gain == 0 ? "As much XP as last time\(ending)"
            : "\(XPFormat.whole(gain)) \(xp) \(gain > 0 ? "more" : "less") than last time\(ending)"
    }
    /// "4 sets beat last time", with the nought where none did.
    static func setsBeat(_ count: Int) -> String { "\(sets(count)) \(beatLastTime)" }
    /// "11 of 16 sets done".
    static func setsDone(_ count: Int, of planned: Int) -> String { "\(sets(count, of: planned)) done" }
    /// Over the sets below last time's, and over what was planned and not done.
    public static let fellShortHead = "Fell short", leftOutHead = "Left out"
    /// Beside the figures of one that fell short: its place in the table.
    public static func setName(_ number: Int?) -> String { number.map { "\(setHead) \($0)" } ?? dropSet }
    /// "80 kg × 6, was 82.5 kg × 8".
    public static func was(_ set: WorkoutComparison.WorseSet) -> String {
        let now = target(set.now, kind: set.kind) ?? "", last = target(set.last, kind: set.kind) ?? ""
        return "\(now), was \(last)"
    }
    /// "2 of 4 sets", or "All 3 sets" of one never begun.
    public static func leftOut(_ lift: LeftOutLift) -> String {
        lift.done > 0 ? sets(lift.sets, of: lift.planned) : lift.planned == 1 ? sets(1) : "All \(sets(lift.planned))"
    }
    /// Of one exercise in the Log's page: "2 sets fell short, 1 set left out".
    static func shortfall(short: Int, left: Int) -> String {
        [short > 0 ? "\(sets(short)) fell short" : nil, left > 0 ? "\(sets(left)) left out" : nil].compactMap { $0 }.joined(separator: ", ")
    }
    public static func newBests(_ count: Int) -> String { "\(count) new bests" }
    public static func records(_ count: Int) -> String { count == 1 ? "1 record" : "\(count) records" }
    /// A record at the finish, in the list by its lift: "Most reps at 82.5 kg".
    /// The weight is as it was typed.
    public static func finishRecord(_ kind: LiftRecordKind, weightKilograms: Double, load: LiftLoadKind = .load) -> String {
        LiftRecordCopy.recordKind(kind, kilograms: KilogramCopy.liftedKilograms(load.signed(weightKilograms), load: load), load: load)
    }
    /// The same under a figure on a prize, where every note is lower case.
    public static func finishRecordNote(_ kind: LiftRecordKind, weightKilograms: Double, load: LiftLoadKind = .load) -> String {
        let words = finishRecord(kind, weightKilograms: weightKilograms, load: load)
        return words.prefix(1).lowercased() + words.dropFirst()
    }
    public static func finishRecordFigure(_ kind: LiftRecordKind, _ figure: Double, load: LiftLoadKind = .load) -> String {
        let words = recordFigure(.record(kind, figure: figure, load: load))
        return kind == .mostReps ? LiftRecordCopy.reps(words) : words
    }
    /// The set that would be a record today: "80 × 9", or "+12.5 × 7" beside the body.
    public static func recordInReach(_ record: TrainRecordInReach) -> String {
        let sign = record.loadKind == .added ? "+" : record.loadKind == .assisted ? "\u{2212}" : ""
        return "\(sign)\(number(record.weightKilograms)) × \(record.repetitions)"
    }
    public static func kinetics(_ count: Int64) -> String { "\(CountFormat.whole(count)) Kinetics" }
    public static let openTheChest = "OPEN THE CHEST"
    public static let alreadyInLog = "Already in your Log", keepOne = "KEEP ONE", keepBoth = "Keep both"

    // In the Log until the server has it.
    public static let waitingToBeSent = "Waiting to be sent"
    public static let remove = "Remove", understood = "OK"
    /// Why the server will never take it.
    public static let refusedAsInvalid = "Ironroad could not take this workout, so it has no XP."
    public static let refusedAsTooLarge = "This workout is too big to send, so it has no XP."
    public static let refusedAsConflict = "Ironroad already has this workout with other sets in it."

    // Settings, where the player chooses whose workouts count.
    public static let appleHealth = "Apple Health"
    public static let healthBrings = "Swims, rides, all your Watch sees"
    public static let healthIsOff = "Off. What you have stays."
    public static let hevyCameBackOn = "Workouts you finished while it was off stay out."
    /// Ends "To choose which workouts count, reconnect with a full setup code".
    static let chooseWhatCounts = "choose which workouts count"
    public static let notChangedWithoutSignal = "Not changed. Try again when you have signal."
    public static let notChanged = "Not changed. Ironroad isn't answering."
    /// `since` is nil until the server has said.
    static func hevyIsOff(since: Date?, now: Date, calendar: Calendar = .current) -> String {
        guard let since else { return "Off. What you have stays, and so do your routines." }
        let day = calendar.isDate(since, inSameDayAs: now) ? "today" : shortDate(since, now: now, calendar)
        return "Off since \(day). What you have stays, and so do your routines."
    }

    /// The day a workout was done: "Today", "Friday" within the week, and "3 Jan" before it.
    static func dayDone(_ instant: Date, now: Date, calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: instant), to: calendar.startOfDay(for: now)).day ?? 0
        if days <= 0 { return "Today" }
        guard days < 7 else { return shortDate(instant, now: now, calendar) }
        var weekday = Date.FormatStyle.dateTime.weekday(.wide)
        weekday.timeZone = calendar.timeZone
        return weekday.format(instant)
    }

    static func shortDate(_ instant: Date, now: Date, _ calendar: Calendar) -> String {
        var day = Date.FormatStyle.dateTime.day().month(.abbreviated)
        if !calendar.isDate(instant, equalTo: now, toGranularity: .year) { day = day.year() }
        day.timeZone = calendar.timeZone
        return day.format(instant)
    }

    public static func discard(sets count: Int) -> String { "Discard \(sets(count))?" }
    /// Of the sets, and of a workout that is to be removed.
    public static func cannotBeBroughtBack(_ count: Int) -> String {
        count == 1 ? "It can't be brought back." : "They can't be brought back."
    }
    /// The same where their XP is known: "12,450 XP goes with them."
    public static func goes(_ count: Int, xp: String?) -> String {
        xp.map { "\($0) XP goes with \(count == 1 ? "it" : "them")." } ?? cannotBeBroughtBack(count)
    }
    public static func keep(_ count: Int) -> String { count == 1 ? "Keep it" : "Keep them" }

    // On the Watch, whose pages have room for a word where the iPhone has a line.
    public static let newOnWatch = "New", saveOnWatch = "Save workout", startOnWatch = "Start"
    /// While it helps with a workout on the iPhone.
    public static let nextOnWatch = "Next", newRecord = "New record", waitingForPhone = "Waiting for iPhone", waitingForPad = "Waiting for iPad"
    public static let noHeartRate = "No heart rate. Allow it in the Health app."
    public static let discardThis = "Discard this workout?", doneOnWatch = "Done", keepOneOnWatch = "Keep one"
    public static func exercises(_ count: Int) -> String { count == 1 ? "1 exercise" : "\(count) exercises" }
    /// What Discard takes: "16 sets and 12,450 XP will go".
    public static func willGo(sets count: Int, xp: String?) -> String { sets(count) + (xp.map { " and \($0) XP" } ?? "") + " will go" }

    /// "52 min", to the nearest, because the seconds are not shown.
    public static func minutes(_ seconds: TimeInterval) -> String { "\(max(1, Int((seconds / 60).rounded()))) min" }

    /// When one in the Log ended: "Today, 18:31".
    static func ended(_ instant: Date, now: Date, calendar: Calendar = .current) -> String {
        var clock = Date.FormatStyle.dateTime.hour().minute()
        clock.timeZone = calendar.timeZone
        let time = instant.formatted(clock)
        if calendar.isDate(instant, inSameDayAs: now) { return "Today, \(time)" }
        if let before = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(instant, inSameDayAs: before) {
            return "Yesterday, \(time)"
        }
        var day = Date.FormatStyle.dateTime.day().month(.abbreviated).year()
        day.timeZone = calendar.timeZone
        return "\(day.format(instant)), \(time)"
    }

    public static func sets(_ count: Int) -> String { count == 1 ? "1 set" : "\(count) sets" }
    /// "16 of 20 sets" where some were left out, and "16 sets" where none was.
    public static func sets(_ count: Int, of planned: Int) -> String { count < planned ? "\(count) of \(sets(planned))" : sets(count) }

    /// "16 sets, about 52 min", or the sets alone when it has never been done.
    public static func size(sets count: Int, minutes: Int?) -> String {
        sets(count) + (minutes.map { ", about \($0) min" } ?? "")
    }

    public static func lastTime(_ xp: String) -> String { "Last time \(xp) XP" }
    public static func setNumber(_ number: Int, of count: Int) -> String { "Set \(number) of \(count)" }
    /// A run, a row or a ride is a round, and nobody calls it a set.
    public static func round(_ number: Int, of count: Int) -> String { "\(number) of \(count)" }

    /// "24:10", and "1:04:10" past the hour. A clock never goes below nought.
    public static func clock(_ seconds: TimeInterval) -> String {
        let whole = max(0, Int(seconds.rounded(.down)))
        let parts = (whole / 3_600, whole % 3_600 / 60, whole % 60)
        let tail = parts.2 < 10 ? "0\(parts.2)" : "\(parts.2)"
        guard parts.0 > 0 else { return "\(parts.1):\(tail)" }
        return "\(parts.0):\(parts.1 < 10 ? "0" : "")\(parts.1):\(tail)"
    }

    /// "4 sets, 80 kg × 8": how many working sets an exercise has, and what the
    /// first of them asks for.
    public static func plan(_ targets: [LoggedSet], kind: LiftEntryKind?) -> String {
        let working = targets.filter { $0.kind != "warmup" }
        let counted = working.isEmpty ? targets : working
        let first = counted.first.flatMap { target($0, kind: kind) }
        return sets(counted.count) + (first.map { ", \($0)" } ?? "")
    }

    /// What one set asks for, or was, or nil when nothing is said of it.
    static func target(_ set: LoggedSet, kind: LiftEntryKind?) -> String? {
        guard let load = load(set, kind: kind) else { return set.repetitions.map(reps) }
        switch kind {
        case .distance, .timed, .bodyweight: return load
        case .weighted, .weightedBodyweight, .assisted, nil: return load + (set.repetitions.map { " × \($0)" } ?? "")
        }
    }

    /// The one figure that says what a set is of: its weight, or its distance,
    /// its time or its repetitions where it has no weight.
    static func load(_ set: LoggedSet, kind: LiftEntryKind?) -> String? {
        switch kind {
        case .distance: return set.distanceMetres.map(metres) ?? set.durationSeconds.map { "\(number($0)) s" }
        case .timed: return set.durationSeconds.map { "\(number($0)) s" }
        case .bodyweight: return set.repetitions.map(reps)
        case .weighted, .weightedBodyweight, .assisted, nil: return weight(set.weightKilograms, kind: kind).map { "\($0) kg" }
        }
    }

    /// The set to come, on the iPad's road: "82.5 kg × 8", "400 m", "45 s".
    static func next(_ set: LoggedSet, aim: Int, kind: LiftEntryKind) -> String? {
        target(LoggedSet(kind: set.kind, weightKilograms: set.weightKilograms, repetitions: aim,
                         durationSeconds: kind == .timed ? Double(aim * LiveWorkoutScorer.holdStep) : set.durationSeconds,
                         distanceMetres: set.distanceMetres), kind: kind)
    }

    /// The Lock Screen's: "80 kg × 8", or whichever of the two there is.
    static func aim(load: String?, repetitions: Int?) -> String? {
        guard let load else { return repetitions.map(reps) }
        return load + (repetitions.map { " × \($0)" } ?? "")
    }

    /// Of the last set done: "+1,747 XP".
    static func earned(_ xp: Int?) -> String { xp.map { "\(XPFormat.signed(Double($0))) XP" } ?? xpWaiting }

    /// The same set in the Dynamic Island: "1/4".
    static func count(_ number: Int, of count: Int) -> String { "\(number)/\(count)" }

    static func reps(_ count: Int) -> String { count == 1 ? "1 rep" : "\(count) reps" }

    /// As the set table writes them: weight added has a plus, help a minus, and
    /// nothing added or taken off is a plain body-weight set.
    static func weight(_ kilograms: Double?, kind: LiftEntryKind?) -> String? {
        guard let kilograms else { return nil }
        let sign = kilograms == 0 ? "" : kind == .weightedBodyweight ? "+" : kind == .assisted ? "−" : ""
        return sign + number(kilograms)
    }

    /// "1,000 m", as a run's pages write it.
    static func metres(_ value: Double) -> String {
        "\(value == value.rounded() ? XPFormat.whole(value) : number(value)) \(metresHead)"
    }

    static func rookSet(_ lift: RookLift, compact: Bool = false) -> String {
        "\(number(lift.kilograms))\(compact ? "" : " kg") × \(lift.reps)"
    }

    static let matchRook = "Match \(RowRivalInstant.name)"
    static let trainSolo = "Train solo"
    static let matchXP = "Match XP"

    static func rookChallenge(_ invitation: RookInvitation) -> String {
        "\(rookSet(invitation.last)) last time. Fancy a match?"
    }

    static func rookMargin(_ score: RookScore, name: String = RowRivalInstant.name) -> String {
        let gap = score.you - score.rook
        if gap == 0 { return "Level" }
        return (gap > 0 ? "You lead by " : "\(name) leads by ") + XPFormat.whole(abs(gap))
    }

    /// Beside Rook’s name on Watch and iPad the gap is from his perspective.
    static func rookRestMargin(_ score: RookScore) -> String {
        let gap = score.rook - score.you
        if gap == 0 { return "Level" }
        return XPFormat.whole(abs(gap)) + (gap > 0 ? " XP ahead" : " XP behind")
    }

    static func repsForLead(_ count: Int) -> String {
        count == 1 ? "1 rep for the lead" : "\(count) reps for the lead"
    }

    /// Only compare like for like. Don't call a different exercise "the next set".
    static func rookReply(_ workout: LiveWorkout, after previous: LiveWorkout.RowReference) -> String? {
        guard let next = workout.current, next.block == previous.block,
              let lift = workout.rookLift(next), workout.rookLift(previous) != nil else { return nil }
        let challenge = rookSet(lift)
        guard let lead = workout.repsAheadOfRook(previous) else { return "My turn. \(challenge)." }
        switch lead {
        case 1: return "By one. I counted twice. My next set was \(challenge)."
        case 2...: return "You got me by \(lead). Try this one. \(challenge)."
        case 0: return "A draw. How about \(challenge)?"
        case -1: return "One up on you. I've just done \(challenge)."
        default: return "That one was mine. Your turn. \(challenge)."
        }
    }

    /// 80, 27.5: no figure after the point that says nothing.
    static func number(_ value: Double) -> String {
        let kept = (value * 100).rounded() / 100
        return kept == kept.rounded() ? String(Int(kept)) : String(kept)
    }

    static var all: [String] {
        ([trainPage, setPage, savePage, planPage, xpPage, planLine, everyRecord, besideLastTime, RoutineNotice.all.map(routineNotice),
          exerciseList, besideTheBody, ownPast, besideHevy] as [[String]]).flatMap { $0 }
    }

    // `all` in short lists: the Linux compiler gives up on one long one.
    private static var trainPage: [String] {
        [
            nextOnWatch, newRecord, waitingForPhone, waitingForPad, noHeartRate, title, compactTitle, start, trainNow, plannedForToday, longestSince, inReach, noRoutines, noSignal, serverBusy, tryAgain, warmUp,
            finish, finishAll, allSetsDone, change, finished, nextExercise, addSet, startNow, done, typeIt, getIntoPlace, stop, holdLonger, then, topLevel, toGo("893"), levelAtSave(42),
            firstTime, xpWaiting, setHead, lastHead, xpHead,
            kilogramsHead, repsHead, secondsHead, metresHead, timeHead, setType, normalSet, failureSet, dropSet, removeSet, setRemoved
        ]
    }

    private static var setPage: [String] {
        [
            matchRook, trainSolo, matchXP, repsForLead(1), repsForLead(5),
            eachHand, added, ofHelp, ready, lastSet, restIsOver,
            restHead, logSet, open, fifteenMore, oneRepFewer, oneRepMore, aim(load: "80 kg", repetitions: 8) ?? "", count(1, of: 4), earned(1_747), lockScreenPanel, whileLocked, liveActivitiesOff, bluetoothOff, rest("2:30"), last("1:32"), lastTotal("11,571"), alertsOff(on: "iPhone"),
            size(sets: 1, minutes: nil), size(sets: 16, minutes: 52), lastTime("11,571"), setNumber(4, of: 4), round(4, of: 6),
            updateToFinish(on: "iPhone"), damagedAndKept(on: "iPhone"), couldNotOpen(on: "iPhone"), couldNotKeep(on: "iPhone")
        ]
    }

    private static var savePage: [String] {
        [
            updateToSend(on: "iPhone"), unsentCouldNotBeRead(on: "iPhone"), saveWorkout, keepGoing, keepGoingAlone, discard, noSetsYet, xpOnItsWay,
            saved, saved(on: "iPhone"), sendsWithSignal, waitingForWeight, giveYourWeight, giveWeightOnPhone, notSentYetNote(1), notSentYetNote(2), keepIronroad(1), keepIronroad(2),
            alreadyInLog, keepOne, keepBoth, waitingToBeSent, remove, understood, refusedAsInvalid,
            refusedAsTooLarge, refusedAsConflict, discard(sets: 1), discard(sets: 16), cannotBeBroughtBack(1), cannotBeBroughtBack(16)
        ]
    }

    private static var planPage: [String] {
        [
            keep(1), keep(16), minutes(3_100), heading(.note), heading(.fact), advice(.eachSide([20, 10, 1.25])), advice(.add(1.25)),
            advice(.takeOff(10)), advice(.justTheBar), advice(.inEachHand(28)),
            deleteRoutine, routines, newRoutine, anotherRoutine, makeYourOwn, threeToStart, changeAnything, undo, restLabel, addWeight, noExercisesYet, noWeightYet(sets: 3),
            onTheBar(PlateRule.load(15)), onTheBar(PlateRule.load(80.5))
        ]
    }

    private static var xpPage: [String] {
        [
            xp, xpOnLastTime(879), xpOnLastTime(-571), xpOnLastTime(0), onLastTime(-571), struck, beatLastTime, setsShort(3), newBests(2),
            sets(16, of: 20), goes(16, xp: "12,450"), goes(1, xp: "840"),
            kinetics(3), openTheChest, newOnWatch, saveOnWatch, startOnWatch, discardThis, doneOnWatch, keepOneOnWatch, exercises(1), exercises(5),
            willGo(sets: 16, xp: "12,450"), willGo(sets: 1, xp: nil)
        ]
    }

    private static var planLine: [String] {
        [
            plan([.init(kind: "normal", weightKilograms: 80, repetitions: 8)], kind: .weighted)
        ]
    }

    private static var everyRecord: [String] {
        let lines = LiftRecordKind.allCases.map { RecordLine.record($0, figure: 82.5) } + [.moreThanYouWeigh(kilograms: 82.5)]
        return lines.flatMap { [recordName($0), recordFigure($0), record($0)] }
            + LiftRecordKind.allCases.flatMap { [finishRecord($0, weightKilograms: 82.5), finishRecordNote($0, weightKilograms: 82.5)] }
            + [records(1), records(4), recordInReach(.init(templateID: "", title: "", weightKilograms: 82.5, repetitions: 9))]
    }

    private static var besideHevy: [String] {
        [newerInHevy, look, newRow, hevysVersion, keepMine, useHevys, moveToFolder, noFolder, newFolder, nameTheFolder, moveIn, "yours has 3", "not in yours", "changed",
               "Only in yours", update(.init(added: ["a"], updated: 1, newer: 1), problem: false) ?? "",
               update(.init(added: [], updated: 0, newer: 0), problem: false) ?? "", update(nil, problem: true) ?? ""]
    }

    /// What was better and what was worse, among `all`.
    private static var besideLastTime: [String] {
        let now = LoggedSet(kind: "normal", weightKilograms: 80, repetitions: 6), last = LoggedSet(kind: "normal", weightKilograms: 82.5, repetitions: 8)
        return [liftsOnLastTime(-571), xpInLog(-571), xpInLog(879, day: "8 Dec"), xpInLog(0), setsBeat(0), setsBeat(4), setsDone(11, of: 16),
                fellShortHead, leftOutHead, shortfall(short: 2, left: 1), setName(3), was(.init(exerciseIndex: 0, title: "", number: 3, kind: .weighted, now: now, last: last)),
                leftOut(.init(templateID: "", title: "", done: 0, planned: 3)), leftOut(.init(templateID: "", title: "", done: 2, planned: 4))]
    }

    /// The records of a lift done with the body and a weight, among `all`.
    private static var besideTheBody: [String] {
        [LiftLoadKind.added, LiftLoadKind.assisted].flatMap { (load: LiftLoadKind) -> [String] in
            let line = RecordLine.record(.heaviestWeight, figure: load.signed(12.5), load: load)
            return [recordName(line), recordFigure(line), finishRecord(.mostReps, weightKilograms: 12.5, load: load)]
        }
    }

    /// Each at about its longest.
    private static var ownPast: [String] {
        let now = Date(timeIntervalSince1970: 1_798_394_400), day = now.addingTimeInterval(-460 * 86_400)
        return LiftHistoryFact.Kind.allCases.flatMap { kind in
            (kind == .yearAgo ? [0, 3] : [150]).compactMap { count in
                history(LiftHistoryFact(kind, date: day, weightKilograms: kind == .lifetimeWeight ? 1_204_000 : 102.25, repetitions: 12, count: count), now: now)
            }
        }
    }

    /// Registers this table under `workoutLog`, the same way
    /// `FightCopy.registerDisplayStrings()` registers the fight's lines.
    public static func registerDisplayStrings() {
        DisplayCopyRegistry.register(context: "workoutLog") { all }
    }
}
