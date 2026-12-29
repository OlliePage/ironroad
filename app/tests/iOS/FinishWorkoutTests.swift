import Foundation
import IronroadCore
import Testing

@testable import Ironroad

/// What the finish says before Save, and after each thing that can become of it.
@Suite("The finish of a workout")
@MainActor
struct FinishWorkoutTests {
    private static let there = AlreadyInLogPayload(
        error: .init(code: "already_in_log", message: "There."), workoutID: "hevy", title: "Push A", startedAt: TrainFixture.instant,
        endedAt: TrainFixture.instant)

    /// Push A with every set done, or none, finished so long after START.
    private static func finish(_ seconds: TimeInterval = 3_100, isEmpty: Bool = false) throws -> LiveWorkoutStore.Finish {
        var workout = LiveWorkout(TrainBoards.pushA, id: UUID(), at: TrainFixture.instant)
        while !isEmpty, let current = workout.current {
            try workout.log(.repetitions(try #require(workout.row(current)?.set.repetitions)), at: TrainFixture.instant.addingTimeInterval(seconds - 60))
        }
        workout.finishedAt = TrainFixture.instant.addingTimeInterval(seconds)
        workout.shownXP = 99_999
        let reading = try LiveWorkoutScorer(workout.figures)?.read(workout, at: TrainFixture.instant.addingTimeInterval(seconds), isFinishing: true)
        return .init(workout: workout, figures: workout.figures, reading: reading)
    }

    private static func page(_ finish: LiveWorkoutStore.Finish, _ saved: WorkoutOutbox.Saved? = nil, isSaved: Bool? = nil,
                             hasWaited: Bool = false, device: String = "Slate") -> FinishPresentation {
        FinishPresentation(finish: finish, saved: saved, isSaved: isSaved ?? (saved != nil), hasWaited: hasWaited, device: device)
    }

    @Test("Before Save it says how long and how many sets, and what it is worth")
    func beforeSave() throws {
        // 51 minutes and 40 seconds.
        let finish = try Self.finish(), page = Self.page(finish)
        #expect(page.title == "Push A")
        #expect(page.size == "52 min, 16 sets")
        #expect(page.caption == "XP waiting")
        #expect(page.foot == .ask)
        // The true total, which is not the figure the count has reached.
        #expect(page.total == XPFormat.whole(try #require(finish.reading).total))
        #expect(page.total != "99,999")
    }

    @Test("Sets left out are told beside those that were done")
    func setsLeftOut() throws {
        var workout = LiveWorkout(TrainBoards.pushA, id: UUID(), at: TrainFixture.instant)
        for _ in 0..<4 { try workout.log(.repetitions(8), at: TrainFixture.instant.addingTimeInterval(600)) }
        workout.finishedAt = TrainFixture.instant.addingTimeInterval(660)
        let page = Self.page(.init(workout: workout, figures: workout.figures, reading: nil))
        #expect(workout.setsDone < 16 && page.size == "11 min, \(workout.setsDone) of 16 sets")
    }

    @Test("Each skill has its level from before, and what is still to be paid")
    func skills() throws {
        let finish = try Self.finish(), rows = Self.page(finish).skills
        #expect(rows.map(\.skill) == [.chest, .triceps, .shoulders])
        #expect(rows.map(\.level) == [55, 50, 52])
        let reading = try #require(finish.reading)
        #expect(rows.map(\.toPay) == [Skill.chest, .triceps, .shoulders].map { XPFormat.signed(reading.xpBySkill[$0] ?? 0) })
        #expect(rows.allSatisfy { $0.toPay.hasPrefix("+") && (0..<1).contains($0.progress) && $0.progress > 0 })
    }

    @Test("With nothing logged there is nothing to save")
    func nothingLogged() throws {
        let page = Self.page(try Self.finish(180, isEmpty: true))
        #expect(page.size == "3 min")
        #expect(page.foot == .empty)
        #expect(page.skills.isEmpty)
    }

    @Test("Each thing that can become of it has its own words")
    func afterSave() throws {
        let finish = try Self.finish()
        func ending(_ saved: WorkoutOutbox.Saved?, waited: Bool = false) -> (String, FinishPresentation.Foot) {
            let page = Self.page(finish, saved, isSaved: true, hasWaited: waited)
            return (page.caption, page.foot)
        }
        // While it is on its way, and while its result is read.
        for saved in [nil, .pending(workoutID: "w"), .scored(workoutID: "w", resultID: "r")] as [WorkoutOutbox.Saved?] {
            #expect(ending(saved) == ("XP waiting", .waiting))
        }
        for saved in [.pending(workoutID: "w"), .scored(workoutID: "w", resultID: nil)] as [WorkoutOutbox.Saved] {
            #expect(ending(saved, waited: true) == ("XP on its way", .saved(words: "Saved", note: nil)))
        }
        // Nothing is on its way until the player has said what they weigh, and that is said at once.
        for waited in [false, true] { #expect(ending(.needsWeight(workoutID: "w"), waited: waited) == ("XP waiting", .needsWeight)) }
        #expect([WorkoutLogCopy.waitingForWeight, WorkoutLogCopy.giveYourWeight, WorkoutLogCopy.giveWeightOnPhone]
            == ["Waiting for your weight", "GIVE YOUR WEIGHT", "Give your weight on the iPhone"])
        let noSignal = ("XP waiting", FinishPresentation.Foot.saved(words: "Saved on this Slate", note: "1 workout not sent yet. It goes when there is signal."))
        #expect(ending(.waitingForSignal) == noSignal)
        // The server has not said that it has it.
        #expect(ending(nil, waited: true) == noSignal)
        // The page is as it was, for the question to stand over.
        #expect(ending(.alreadyInLog(Self.there)) == ("XP waiting", .ask))
        var notes: Set<String> = []
        for reason in [UnsentWorkout.invalid, UnsentWorkout.tooLarge, UnsentWorkout.conflict] {
            let (caption, foot) = ending(.setAside(reason))
            guard case .saved(words: "Saved on this Slate", note: let note?) = foot else { Issue.record("\(foot)"); continue }
            #expect(caption == "" && !note.isEmpty)
            notes.insert(note)
        }
        #expect(notes.count == 3)
    }

    @Test("No words name a device that this is not")
    func namesNoOtherDevice() throws {
        let finish = try Self.finish()
        for saved in [.waitingForSignal, .setAside(UnsentWorkout.invalid), .setAside(UnsentWorkout.tooLarge),
                      .setAside(UnsentWorkout.conflict), .pending(workoutID: "w")] as [WorkoutOutbox.Saved] {
            guard case .saved(let words, let note) = Self.page(finish, saved, hasWaited: true).foot else { Issue.record("No words"); continue }
            let all = words + (note ?? "")
            #expect(!all.contains("iPhone") && !all.contains("iPad") && !all.contains("Watch"))
        }
    }

    @Test("A workout whose XP cannot be known says so where the total stands")
    func noReading() throws {
        let finish = try Self.finish(), page = Self.page(.init(workout: finish.workout, figures: finish.figures, reading: nil))
        #expect(page.total == nil && page.skills.isEmpty && page.foot == .ask)
    }

    @Test("Discard says what goes")
    func discard() throws {
        #expect(WorkoutLogCopy.discard(sets: try Self.finish().workout.setsDone) == "Discard 16 sets?")
        #expect(WorkoutLogCopy.discard(sets: 1) == "Discard 1 set?")
        #expect(WorkoutLogCopy.cannotBeBroughtBack(1) == "It can't be brought back.")
        #expect(WorkoutLogCopy.cannotBeBroughtBack(16) == "They can't be brought back.")
        #expect(WorkoutLogCopy.goes(16, xp: "12,450") == "12,450 XP goes with them." && WorkoutLogCopy.goes(1, xp: "840") == "840 XP goes with it.")
        #expect(WorkoutLogCopy.goes(16, xp: nil) == "They can't be brought back.")
        // Only the two warm-ups done, which are two sets that would go.
        var workout = LiveWorkout(TrainBoards.pushA, id: UUID(), at: TrainFixture.instant)
        for count in [10, 5] { try workout.log(.repetitions(count), at: TrainFixture.instant) }
        #expect(workout.setsDone == 2)
    }

    @Test("When the one in the Log ended")
    func whenItEnded() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/London"))
        let now = Date(timeIntervalSince1970: 1_797_100_320)
        // The clock's own look is the player's, so only the day is told here.
        #expect(WorkoutLogCopy.ended(now.addingTimeInterval(-60), now: now, calendar: calendar).hasPrefix("Today, "))
        #expect(WorkoutLogCopy.ended(now.addingTimeInterval(-86_400), now: now, calendar: calendar).hasPrefix("Yesterday, "))
        #expect(WorkoutLogCopy.ended(now.addingTimeInterval(-86_400 * 9), now: now, calendar: calendar).contains("2026"))
    }
}
