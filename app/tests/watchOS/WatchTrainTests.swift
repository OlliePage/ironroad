import Foundation
import IronroadCore
import Testing
import UIKit
@testable import Ironroad

@MainActor
@Suite("Lifting from the Watch")
struct WatchTrainTests {
    @Test("The wrist can draw the valley, outfit and races without a network or phone")
    func localPaintings() throws {
        for name in ["RestRoadTallValley", "RestSeated", "RestFitted", "KineticCoin", "Item_plate_cuirass",
                     "TrainRunFar", "TrainRunGround", "TrainRowRiver"] {
            #expect(UIImage(named: name)?.cgImage != nil, "Missing on Watch: \(name)")
        }
        let wearer = OwnBody(levels: [.chest: 55], worn: [.body: "plate_cuirass", .legs: "leather_leggings"])
        for pose in ["RestRoadTallSitting", "TrainRideTurn", "TrainWalkStride", "TrainRunStride", "TrainRowStroke",
                     "TrainRunPaused", "TrainGhostBeaten", "TrainGhostCheer"] {
            let image = OwnBodyArt.shipped.sheet(pose, of: wearer)
            #expect(image != nil, "Incomplete drawing on Watch: \(pose)")
        }
    }

    private func begun(_ practice: WatchTrainPractice, _ routine: String = "push-a") async throws -> WatchTrain {
        let train = practice.make()
        await train.becameActive()
        await train.start(routine)
        try #require(train.workout != nil)
        return train
    }

    /// The practice server answers in its own time, two seconds at most.
    private func eventually(_ isSo: () -> Bool) async {
        for _ in 0..<400 where !isSo() { try? await Task.sleep(for: .milliseconds(5)) }
    }

    /// Logs the set shown and lets its XP and its rest go by.
    private func set(_ train: WatchTrain, _ practice: WatchTrainPractice) async {
        train.tick()
        await practice.pass(WatchTrain.strikeSeconds + 0.1)
        train.leaveRest()
        await practice.pass(5)
    }

    @Test("A whole workout: a routine, the crown, every set, the finish, saved once and seen here")
    func wholeWorkout() async throws {
        let practice = WatchTrainPractice(), train = try await begun(practice)
        #expect(train.page == .overview)
        let first = try #require(train.workout?.blocks.first)
        train.open(first)
        await set(train, practice)
        // One step on the bar, and one more repetition.
        train.lit = .first
        train.turn(by: 1)
        train.lit = .second
        train.turn(by: 1)
        await set(train, practice)
        #expect(train.workout?.blocks[0].rows[1].set.weightKilograms == 82.5)
        #expect(train.workout?.blocks[0].rows[1].set.repetitions == 9)
        while train.workout?.current != nil { await set(train, practice) }
        await eventually { train.page == .finish }
        #expect(train.page == .finish)

        let sentID = try #require(train.workout.map(LiveWorkoutStore.sentID))
        let id = LoggedWorkouts.workoutID(for: sentID)
        practice.result = try WatchTrainPractice.outcome(workoutID: id, at: practice.now)
        await train.save()
        #expect(practice.sent.map(\.id) == [sentID])
        #expect(practice.sent.first?.exercises.flatMap(\.sets).count == 16)
        #expect(practice.claims == [id] && practice.seen == [WatchTrainPractice.resultID])
        #expect(practice.session.started == [sentID] && practice.session.finished == 1 && practice.session.discarded == 0)
        train.leave()
        #expect(practice.claims.isEmpty && train.page == .routines && train.result == nil)
    }

    @Test("Health that never answers holds up no lift: it is sent once, and a late answer leaves the next one alone")
    func healthIsSilent() async throws {
        let practice = WatchTrainPractice(), train = try await begun(practice)
        train.open(try #require(train.workout?.blocks.first))
        await set(train, practice)
        await train.beginFinish()
        let sentID = try #require(train.workout.map(LiveWorkoutStore.sentID))
        practice.result = try WatchTrainPractice.outcome(workoutID: LoggedWorkouts.workoutID(for: sentID), at: practice.now)
        practice.session.hangs = true
        defer { practice.session.hangs = false }
        let saving = Task { await train.save() }
        await eventually { train.result != nil && practice.session.finished == 1 }
        #expect(practice.sent.map(\.id) == [sentID] && train.result != nil && !train.isSaving)
        train.leave()
        await train.start("push-a")
        let next = try #require(train.workout.map(LiveWorkoutStore.sentID))
        practice.session.hangs = false
        await saving.value
        #expect(practice.session.state == .running && practice.session.workoutID == next && next != sentID)
        #expect(practice.sent.count == 1 && practice.session.finished == 1 && practice.session.discarded == 0)
    }

    @Test("Health that never answers START holds up neither this lift nor the next, and a late answer is the next one's", .timeLimit(.minutes(1)))
    func startIsSilent() async throws {
        let practice = WatchTrainPractice()
        practice.healthWait = .milliseconds(20)
        practice.session.hangsAtStart = true
        defer { practice.session.hangsAtStart = false }
        let train = try await begun(practice)
        #expect(!train.isStarting && practice.session.state == .idle)
        train.open(try #require(train.workout?.blocks.first))
        train.tick()
        #expect(train.workout?.setsDone == 1)
        await train.discard()
        await train.start("push-a")
        let next = try #require(train.workout.map(LiveWorkoutStore.sentID))
        practice.session.hangsAtStart = false
        await eventually { practice.session.state == .running }
        #expect(practice.session.state == .running && practice.session.workoutID == next)
        #expect(practice.session.started.count == 2 && practice.session.discarded == 1)
    }

    @Test("A lift thrown away while Health is silent makes room for the next at once", .timeLimit(.minutes(1)))
    func thrownAwayAtOnce() async throws {
        let practice = WatchTrainPractice()
        practice.healthWait = .seconds(30)
        practice.session.hangsAtStart = true
        defer { practice.session.hangsAtStart = false }
        let train = practice.make()
        await train.becameActive()
        let first = Task { await train.start("push-a") }
        while practice.session.started.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        let pressed = ContinuousClock.now
        #expect(train.isStarting)
        await train.discard()
        await first.value
        #expect(!train.isStarting && ContinuousClock.now - pressed < .seconds(10))
        practice.session.hangsAtStart = false
        await train.start("push-a")
        #expect(train.workout != nil && practice.session.state == .running && practice.session.started.count == 2)
    }

    @Test("Opened again, a lift goes on though Apple is silent about its session, and thrown away it takes none up", .timeLimit(.minutes(1)))
    func recoveryIsSilent() async throws {
        let practice = WatchTrainPractice(), train = try await begun(practice)
        train.open(try #require(train.workout?.blocks.first))
        train.tick()
        practice.healthWait = .milliseconds(20)
        practice.session.appClosed()
        (practice.session.canRecover, practice.session.hangsAtStart) = (true, true)
        defer { practice.session.hangsAtStart = false }
        let again = practice.make()
        await again.becameActive()
        #expect(again.workout?.setsDone == 1)
        await again.discard()
        practice.session.hangsAtStart = false
        try await Task.sleep(for: .milliseconds(100))
        #expect(practice.session.state == .idle && practice.session.workoutID == nil && practice.session.started.count == 1)
    }

    @Test("The wait for Health is over in its time, with no answer at all")
    func healthHasItsTime() async {
        let session = ScriptedWatchSession()
        await session.start(workoutID: "one", at: WatchTrainPractice.instant)
        session.hangs = true
        defer { session.hangs = false }
        let answer = await session.finish(at: WatchTrainPractice.instant + 60, within: .milliseconds(20))
        #expect(answer == .noAnswer && session.state == .idle && session.workoutID == nil)
    }

    @Test("Closed in the middle, it comes back at the same set with its rest still running")
    func closedAndOpened() async throws {
        let practice = WatchTrainPractice(), train = try await begun(practice)
        train.open(try #require(train.workout?.blocks.first))
        train.tick()
        let rest = try #require(train.workout?.rest)
        let again = practice.make()
        practice.session.state = .idle
        await again.becameActive()
        #expect(again.workout?.setsDone == 1 && again.workout?.rest == rest)
        #expect(again.page == .overview && again.isBusy)
    }

    @Test("A second touch of the same finger logs no second set")
    func doubleTouch() async throws {
        let practice = WatchTrainPractice(), train = try await begun(practice)
        train.open(try #require(train.workout?.blocks.first))
        train.tick()
        train.tick()
        #expect(train.workout?.setsDone == 1)
    }

    @Test("The XP shows for two seconds, then the road, and the wrist is tapped once as the rest ends")
    func restTaps() async throws {
        let practice = WatchTrainPractice(), train = try await begun(practice)
        train.open(try #require(train.workout?.blocks.first))
        train.tick()
        guard case .strike(let strike) = train.page else { Issue.record("no strike"); return }
        #expect(strike.xp > 0 && strike.shares.map(\.skill) == [.chest, .triceps, .shoulders])
        #expect(strike.shares.reduce(0) { $0 + $1.xp } == Int(strike.xp.rounded(.toNearestOrEven)))
        await practice.pass(2.1)
        guard case .rest = train.page else { Issue.record("no road"); return }
        await practice.pass(148)
        #expect(practice.haptics == [.restOver])
        await practice.pass(2)
        #expect(train.page == .set(try #require(train.shown)))
        await practice.pass(30)
        train.settle()
        #expect(practice.haptics == [.restOver])
    }

    @Test("A set that beats a record has its page after its XP: one tap, three seconds, once, and then the road")
    func record() async throws {
        let practice = WatchTrainPractice(), train = try await begun(practice)
        train.open(try #require(train.workout?.blocks.first))
        train.turn(by: 1)
        train.tick()
        guard case .strike = train.page else { Issue.record("no strike"); return }
        #expect(practice.haptics.isEmpty)
        await practice.pass(2.1)
        guard case .record(let record) = train.page else { Issue.record("no record"); return }
        #expect(record.line == .record(.oneRepMax, figure: 104) && practice.haptics == [.record])
        await practice.pass(3.1)
        guard case .rest = train.page else { Issue.record("no road after it"); return }
        train.leaveRest()
        await practice.pass(5)
        // The same again beats nothing.
        train.turn(by: 1)
        train.tick()
        await practice.pass(2.1)
        guard case .rest = train.page else { Issue.record("said twice"); return }
        #expect(practice.haptics == [.record])
    }

    @Test("The rosette stands by the repetitions that would be a record, and goes with the weight")
    func rosette() async throws {
        let practice = WatchTrainPractice(), train = try await begun(practice)
        train.open(try #require(train.workout?.blocks.first))
        let row = try #require(train.shown)
        #expect(train.recordRepetitions(row) == 9)
        train.lit = .first
        train.turn(by: -1)
        #expect(train.recordRepetitions(row) == 10)
        train.turn(by: 2)
        #expect(train.recordRepetitions(row) == 7)
        train.turn(by: 1)
        #expect(train.recordRepetitions(row) == 6)
        train.choose(kind: "warmup")
        #expect(train.recordRepetitions(row) == nil)
    }

    @Test("A rest's heart is green once it is back where the last set began, not where it ended")
    func heart() async throws {
        let practice = WatchTrainPractice()
        func beat(_ beats: Int) { practice.session.latest = .init(beatsPerMinute: beats, at: practice.now) }
        let train = try await begun(practice)
        beat(104)
        train.open(try #require(train.workout?.blocks.first))
        beat(141)
        train.tick()
        await practice.pass(2.1)
        #expect(train.pulseAtSet == 104)
        beat(110)
        train.leaveRest()
        #expect(train.pulseAtSet == 110)
    }

    @Test("Keep going opens the set the player was on, with the figures as they had turned them")
    func keepGoing() async throws {
        let practice = WatchTrainPractice(), train = try await begun(practice)
        train.open(try #require(train.workout?.blocks.first))
        await set(train, practice)
        train.turn(by: 2)
        let row = try #require(train.shown)
        train.showOverview()
        await train.beginFinish()
        #expect(train.page == .finish)
        train.keepGoing()
        #expect(train.page == .set(row) && train.figures(row).count == 10)
    }

    @Test("Another exercise in place of one opens; one more waits at the end; both are priced")
    func swapAndAdd() async throws {
        let practice = WatchTrainPractice(), train = try await begun(practice)
        await train.store.exerciseList.refresh()
        let bench = try #require(train.swappable)
        train.openList(.swap(bench))
        #expect(train.page == .list(.swap(bench)) && train.list?.alike.first?.title == "Chest Press Machine")
        train.choose(try #require(train.list?.alike.first))
        guard case .set(let row) = train.page else { Issue.record("it did not open"); return }
        #expect(train.workout?.block(row.block)?.templateID == "7EB3F7C3" && train.workout?.block(bench) == nil)
        train.showOverview()
        train.openList(.add)
        train.choose(try #require(train.list?.exercises.first { $0.title == "Lat Pulldown" }))
        #expect(train.page == .overview && train.workout?.blocks.last?.title == "Lat Pulldown" && train.added == train.workout?.blocks.last?.id)
        await eventually { train.workout?.unpriced == nil }
        #expect(train.workout?.unpriced == nil)
    }

    @Test("A rest left early taps nobody")
    func restLeftEarly() async throws {
        let practice = WatchTrainPractice(), train = try await begun(practice)
        train.open(try #require(train.workout?.blocks.first))
        await set(train, practice)
        await practice.pass(200)
        #expect(practice.haptics.isEmpty)
        guard case .set = train.page else { Issue.record("not at the set"); return }
    }

    @Test("The sets can be looked at while the rest runs on, and the road is there to go back to")
    func looksAtASetInARest() async throws {
        let practice = WatchTrainPractice()
        func beat(_ beats: Int) { practice.session.latest = .init(beatsPerMinute: beats, at: practice.now) }
        let train = try await begun(practice)
        beat(104)
        train.open(try #require(train.workout?.blocks.first))
        train.tick()
        await practice.pass(2.1)
        let rest = try #require(train.workout?.rest), next = try #require(train.shown)
        #expect(train.page == .rest(rest) && train.restBehind(at: practice.now) == nil)
        beat(140)
        train.lookAtSet()
        #expect(train.page == .set(next) && train.workout?.rest == rest && train.restBehind(at: practice.now) == rest)
        // From the set just done, which the road does not cover, back to the road and the set that is next.
        train.move(-1)
        #expect(train.canUndo && train.restBehind(at: practice.now) == rest)
        train.backToRest()
        #expect(train.page == .rest(rest) && train.shown == next && train.pulseAtSet == 104)
        // Left open as the rest ends, the wrist is tapped all the same, once, and the set's heart is read then.
        train.lookAtSet()
        await practice.pass(rest.endsAt.timeIntervalSince(practice.now) - 3)
        beat(96)
        await practice.pass(3.1)
        #expect(practice.haptics == [.restOver])
        #expect(train.page == .set(next) && train.pulseAtSet == 96)
        await practice.pass(RestRoad.secondsReady + 0.1)
        train.backToRest()
        #expect(train.restBehind(at: practice.now) == nil && train.page == .set(next) && practice.haptics == [.restOver])
        #expect(train.workout?.setsDone == 1)
    }

    @Test("A set begun while the rest runs on ends that rest, and its own takes the page")
    func logsInARest() async throws {
        let practice = WatchTrainPractice(), train = try await begun(practice)
        train.open(try #require(train.workout?.blocks.first))
        train.tick()
        await practice.pass(2.1)
        let first = try #require(train.workout?.rest)
        train.lookAtSet()
        await practice.pass(30)
        train.tick()
        await practice.pass(2.1)
        let second = try #require(train.workout?.rest)
        #expect(second.startedAt > first.startedAt && train.page == .rest(second) && train.workout?.setsDone == 2 && practice.haptics.isEmpty)
    }

    @Test("Health refused: every set is logged and saved the same, and the alert does the tapping")
    func withoutHealth() async throws {
        let practice = WatchTrainPractice()
        practice.session.isRefused = true
        let train = try await begun(practice)
        train.open(try #require(train.workout?.blocks.first))
        train.tick()
        await practice.pass(1)
        train.wentAway()
        #expect(practice.alert.endsAt == train.workout?.rest?.endsAt)
        await train.becameActive()
        #expect(practice.alert.endsAt == nil)
        await train.beginFinish()
        practice.result = try WatchTrainPractice.outcome(workoutID: "ironroad-lift", at: practice.now)
        await train.save()
        #expect(practice.sent.count == 1 && practice.session.finished == 0)
    }

    @Test("With the session running no alert is set, and losing it with the wrist down sets one")
    func alertFollowsTheSession() async throws {
        let practice = WatchTrainPractice(), train = try await begun(practice)
        train.open(try #require(train.workout?.blocks.first))
        train.tick()
        await practice.pass(1)
        train.wentAway()
        #expect(practice.alert.endsAt == nil)
        practice.session.state = .takenByAnotherApp
        #expect(practice.alert.endsAt == train.workout?.rest?.endsAt)
    }

    @Test("No signal at Save: it is kept on the Watch, and goes by itself once there is some")
    func savedWithoutSignal() async throws {
        let practice = WatchTrainPractice(), train = try await begun(practice)
        train.open(try #require(train.workout?.blocks.first))
        train.tick()
        await train.beginFinish()
        practice.answer = .noSignal
        let saving = Task { await train.save() }
        await eventually { train.store.saved == .waitingForSignal }
        #expect(train.store.unsent.count == 1 && train.isOffered)
        train.leave()
        await practice.pass(5)
        await saving.value
        practice.answer = .pending
        // The minute begins once the try before it has failed. On a busy Mac that can be after the
        // clock has moved here, and then it ends with the second minute.
        for _ in 0..<2 where !train.store.unsent.isEmpty {
            await practice.pass(60)
            await eventually { train.store.unsent.isEmpty }
        }
        #expect(practice.sent.count == 1 && train.store.unsent.isEmpty)
    }

    @Test("A lift that waits for the player's weight is saved once, and the Watch says where to give it")
    func needsWeight() async throws {
        let practice = WatchTrainPractice(), train = try await begun(practice)
        train.open(try #require(train.workout?.blocks.first))
        train.tick()
        await train.beginFinish()
        practice.answer = .needsWeight
        let saving = Task { await train.save() }
        await eventually { train.store.isSaved && train.store.saved != nil }
        let page = FinishPresentation(finish: try #require(train.store.finish), saved: train.store.saved, isSaved: true, hasWaited: false, device: "Watch")
        #expect(page.foot == .needsWeight && page.caption == WorkoutLogCopy.xpWaiting)
        #expect(WorkoutLogCopy.giveWeightOnPhone == "Give your weight on the iPhone")
        train.leave()
        await practice.pass(5)
        await saving.value
        #expect(practice.sent.count == 1 && train.store.unsent.isEmpty)
    }

    @Test("One like it is in the Log: Keep one sends nothing and leaves Health alone, Keep both sends it once")
    func alreadyInLog() async throws {
        for saveBoth in [false, true] {
            let practice = WatchTrainPractice(), train = try await begun(practice)
            train.open(try #require(train.workout?.blocks.first))
            train.tick()
            await train.beginFinish()
            practice.answer = .alreadyInLog
            await train.save()
            #expect(practice.session.finished == 0 && practice.session.discarded == 0)
            practice.result = try WatchTrainPractice.outcome(workoutID: try #require(practice.claims.first), at: practice.now)
            await train.answer(saveBoth: saveBoth)
            #expect(practice.sent.count == (saveBoth ? 1 : 0) && train.store.unsent.isEmpty)
            #expect(practice.session.finished == (saveBoth ? 1 : 0) && practice.session.discarded == (saveBoth ? 0 : 1))
        }
    }

    @Test("What it wrote down goes to the iPhone once it is over and never during it, and holds no weight")
    func trialRecord() async throws {
        let practice = WatchTrainPractice(), train = try await begun(practice)
        train.open(try #require(train.workout?.blocks.first))
        train.tick()
        await practice.pass(2.1)
        await practice.pass(148)
        train.wentAway()
        await train.becameActive()
        await train.beginFinish()
        #expect(practice.records.isEmpty)
        practice.answer = .alreadyInLog
        await train.save()
        let lines = try #require(practice.records.last).split(separator: "\n").map(String.init)
        #expect(TrialRecord.header(try #require(lines.first))?.kind == "lift")
        #expect(lines.dropFirst() == ["0.0, session started", "0.0, set logged watch", "0.0, rest started", "150.1, rest over tap 0",
                                      "150.1, session finished", "150.1, save submission asked"])
    }

    @Test("Undo takes back the exercise's last set alone, and the same figures can be logged again")
    func undo() async throws {
        let practice = WatchTrainPractice(), train = try await begun(practice)
        train.open(try #require(train.workout?.blocks.first))
        await set(train, practice)
        await set(train, practice)
        train.move(-1)
        #expect(train.canUndo)
        train.move(-1)
        #expect(!train.canUndo)
        train.move(1)
        train.undo()
        // The same finger again, on the tick that has come in its place.
        train.tick()
        #expect(train.workout?.setsDone == 1 && train.workout?.blocks[0].rows[1].loggedAt == nil)
        await practice.pass(2)
        train.tick()
        #expect(train.workout?.setsDone == 2)
    }

    @Test("The set logged last of all can be taken back though it was its exercise's last, and the workout's: the player is at it again")
    func undoLastOfAll() async throws {
        let practice = WatchTrainPractice(), train = try await begun(practice, "every")
        train.open(try #require(train.workout?.blocks.last))
        await set(train, practice)
        let last = try #require(train.shown)
        train.tick()
        await practice.pass(3)
        // The Watch has turned to the first exercise by itself, and its rest goes on.
        #expect(train.workout?.rest?.after == last && train.shown?.block == train.workout?.blocks[0].id)
        train.open(try #require(train.workout?.blocks.last))
        #expect(train.page == .set(last) && train.canUndo && !train.canChange)
        train.move(-1)
        #expect(train.canChange && !train.canUndo)
        train.move(1)
        await practice.pass(2)
        train.undo()
        #expect(train.page == .set(last) && train.isOpen(last) && train.workout?.current == last && train.workout?.rest == nil)

        // With nothing left to do it is the way back from the finish, too.
        train.store.change { workout in
            for block in workout.blocks.dropLast() {
                for row in block.rows { workout.removeSet(.init(block: block.id, row: row.id)) }
            }
        }
        await practice.pass(2)
        train.tick()
        await practice.pass(3)
        await eventually { train.page == .finish }
        train.keepGoing()
        #expect(train.page == .set(last) && train.canUndo)
        train.undo()
        #expect(train.workout?.current == last && train.workout?.setsDone == 1)
    }

    @Test("A logged set taken out has a page with Undo: it is there again with its time, nothing begins, and the page goes by itself")
    func removed() async throws {
        let practice = WatchTrainPractice(), train = try await begun(practice)
        train.open(try #require(train.workout?.blocks.first))
        train.turn(by: 1)
        for _ in 0..<2 { await set(train, practice) }
        train.move(-1)
        train.move(-1)
        let first = try #require(train.shown), before = try #require(train.workout), told = practice.haptics
        train.removeSet()
        guard case .removed(let taken) = train.page else { Issue.record("no way back"); return }
        #expect(taken.reference == first && train.workout?.setsDone == 1)
        // The same finger again, wherever it lands.
        train.putBack()
        train.leaveRemoved()
        #expect(train.workout?.setsDone == 1 && train.store.removed != nil)
        await practice.pass(2)
        train.putBack()
        let after = try #require(train.workout)
        #expect(after.blocks == before.blocks && after.rest == before.rest && after.current == before.current)
        #expect(abs(after.shownXP - before.shownXP) < 0.5 && train.page == .set(first))
        #expect(train.strike == nil && train.record == nil && practice.haptics == told)

        // Left alone, it goes on to the next set.
        await practice.pass(2)
        train.removeSet()
        await practice.pass(6.1)
        let next = try #require(train.shown)
        #expect(train.page == .set(next) && next != first)
        train.putBack()
        #expect(train.workout?.setsDone == 1)

        // One still to do goes as before.
        train.move(1)
        train.removeSet()
        guard case .set = train.page else { Issue.record("it was never done"); return }
    }

    @Test("A set of a finished exercise is changed where it stands: its time, the rest and the next set stay, and nothing is said of it")
    func changed() async throws {
        let practice = WatchTrainPractice(), train = try await begun(practice)
        train.open(try #require(train.workout?.blocks.first))
        for _ in 0..<3 { await set(train, practice) }
        // The last of its four, with the rest after it going on.
        train.tick()
        await practice.pass(3)
        let before = try #require(train.workout), bench = before.blocks[0]
        try #require(bench.isFinished && before.rest != nil)
        train.showOverview()
        train.open(bench)
        train.move(-1)
        #expect(train.canChange && !train.canUndo)
        // Turned and left alone.
        train.change()
        train.turn(by: -2)
        #expect(train.shown.map { train.figures($0).count } == 6)
        train.move(-1)
        #expect(train.workout == before)

        await practice.pass(2)
        train.move(1)
        let third = try #require(train.shown)
        train.change()
        // The same finger again, on the button that has come in its place.
        train.tick()
        #expect(train.workout?.correcting == third)
        await practice.pass(2)
        train.turn(by: -2)
        train.lit = .first
        train.turn(by: 1)
        train.tick()
        var after = try #require(train.workout)
        #expect(after.blocks[0].rows.map(\.set.repetitions) == [8, 8, 6, 8])
        #expect(after.blocks[0].rows.map(\.set.weightKilograms) == [80, 80, 82.5, 80])
        #expect(after.blocks[0].rows.map(\.loggedAt) == bench.rows.map(\.loggedAt))
        #expect(after.rest == before.rest && after.current == before.current && after.reopened == nil && train.page == .set(third))

        // One that is better now is in the total, and has no page of its own.
        let total = after.shownXP
        await practice.pass(2)
        train.move(-1)
        train.change()
        train.turn(by: 4)
        await practice.pass(2)
        train.tick()
        after = try #require(train.workout)
        #expect(after.shownXP > total && train.strike == nil && train.record == nil)
    }

    @Test("A finished hold and a finished run are changed by their seconds, and one left open as the app closes is as it was")
    func changedSeconds() async throws {
        let practice = WatchTrainPractice(), train = try await begun(practice, "every")
        func seconds(_ block: Int) -> [Double?] { train.workout?.blocks[block].rows.map(\.set.durationSeconds) ?? [] }
        train.open(try #require(train.workout?.blocks.first))
        for _ in 0..<2 {
            train.tick()
            let hold = try #require(train.workout?.hold)
            await practice.pass(hold.endsAt.timeIntervalSince(practice.now) + 0.1)
            await practice.pass(3)
            train.leaveRest()
            await practice.pass(2)
        }
        for _ in 0..<2 {
            train.tick()
            await practice.pass(90)
            train.tick()
            await practice.pass(3)
            train.leaveRest()
            await practice.pass(2)
        }
        // The newest of all is a push-up.
        await set(train, practice)
        try #require(train.workout?.blocks.prefix(2).allSatisfy(\.isFinished) == true)
        for (block, notches) in [(0, 1), (1, -5)] {
            train.open(try #require(train.workout?.blocks[block]))
            train.change()
            train.turn(by: notches)
            await practice.pass(2)
            train.tick()
            await practice.pass(2)
        }
        #expect(seconds(0) == [45, 50] && seconds(1) == [90, 85] && train.workout?.blocks[1].rows[1].set.distanceMetres == 400)
        #expect(train.workout?.hold == nil && train.workout?.distanceClock == nil)

        let kept = train.workout
        train.change()
        train.turn(by: 3)
        #expect(train.workout?.correcting != nil)
        let again = practice.make()
        await again.becameActive()
        #expect(again.page == .overview && again.workout == kept)
    }

    @Test("A hold logs what was held, and a distance the time its clock ran")
    func holdAndDistance() async throws {
        let practice = WatchTrainPractice(), train = try await begun(practice, "every")
        let blocks = try #require(train.workout?.blocks)
        train.open(blocks[0])
        train.tick()
        guard case .hold(let hold) = train.page else { Issue.record("no hold"); return }
        await practice.pass(hold.endsAt.timeIntervalSince(practice.now) + 0.1)
        #expect(train.workout?.blocks[0].rows[0].set.durationSeconds == 45)
        await practice.pass(3)
        train.open(blocks[1])
        train.tick()
        #expect(train.isTiming)
        await practice.pass(90)
        train.tick()
        let run = try #require(train.workout?.blocks.first { $0.id == blocks[1].id }?.rows[0])
        #expect(run.set.durationSeconds.map { abs($0 - 90) < 1 } == true && run.set.distanceMetres == 400 && run.loggedAt != nil)
    }

    @Test("Without its own part on, TRAIN is not there; a kept lift brings it back")
    func offered() async throws {
        let practice = WatchTrainPractice()
        practice.parts = .init([.lift])
        let train = practice.make()
        await train.becameActive()
        #expect(!train.isOffered)
        practice.parts = .init([.lift, .watch])
        await train.openedList()
        #expect(train.isOffered)
    }

    @Test("Health is asked once, as the app opens and before any workout, and never where there is no TRAIN")
    func healthFirst() async {
        let practice = WatchTrainPractice(), train = practice.make()
        await train.becameActive()
        #expect(practice.session.asked == 1 && practice.session.started.isEmpty)
        train.wentAway()
        await train.becameActive()
        #expect(practice.session.asked == 1)

        let without = WatchTrainPractice()
        without.parts = .init([])
        let other = without.make()
        await other.becameActive()
        #expect(without.session.asked == 0)
    }

    @Test("A routine new in Hevy says so and stands by itself among the old ones")
    func newRoutine() async throws {
        let practice = WatchTrainPractice()
        let train = practice.make()
        await train.becameActive()
        await train.openedList()
        #expect(train.newRoutines.isEmpty)
        practice.order.append("pull-c")
        practice.titles["pull-c"] = "Pull C"
        await train.refreshFromHevy()
        #expect(train.newRoutines == ["pull-c"] && train.refresh == .still)
        #expect(train.listed.map(\.routineID) == ["push-a", "pull-c", "pull-a", "day-1", "shoulders"])
        // One that finds nothing more leaves nothing new.
        await train.refreshFromHevy()
        #expect(train.newRoutines.isEmpty && train.listed.last?.routineID == "pull-c")
        practice.hasSignal = false
        await train.refreshFromHevy()
        #expect(train.refresh == .failed(WorkoutLogCopy.noSignal) && train.listed.count == 5)
    }

    @Test("Discard ends the session and leaves nothing to send")
    func discard() async throws {
        let practice = WatchTrainPractice(), train = try await begun(practice)
        train.open(try #require(train.workout?.blocks.first))
        train.tick()
        await train.discard()
        #expect(train.page == .routines && train.store.unsent.isEmpty && practice.session.discarded == 1)
        let again = practice.make()
        await again.becameActive()
        #expect(again.workout == nil)
    }

    @Test("The launcher keeps its nine cells, and with TRAIN has ten in ten places")
    func launcher() {
        typealias Cell = WatchWorkoutDashboardDestination
        #expect(Cell.allCases.map { $0.position(withTrain: false) } == Cell.allCases.map(\.position))
        let ten = Cell.allCases + [.tab(.train)]
        #expect(Set(ten.map { $0.position(withTrain: true) }).count == 10)
        #expect(Cell.tab(.train).position(withTrain: true) == .centre)
    }

    @Test("The words for a Watch that may not send are about the key, not the signal")
    func waitingWords() async throws {
        let practice = WatchTrainPractice(), train = try await begun(practice)
        train.open(try #require(train.workout?.blocks.first))
        train.tick()
        await train.beginFinish()
        practice.answer = .refusedKey
        practice.obstacle = .changesOff
        let saving = Task { await train.save() }
        await eventually { train.store.saved == .waitingForSignal }
        let unsent = try #require(train.store.unsent.first)
        #expect(train.waitingWords(unsent) == WatchActionCopy.message(for: .changesOff, isRetry: false))
        train.leave()
        await practice.pass(5)
        await saving.value
    }

    @Test("Apple's session may keep the app awake")
    func backgroundMode() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "WKBackgroundModes") as? [String] == ["workout-processing"])
    }
}

extension WatchNotificationCoordinatorTests {
    @Test("A claimed lift's result opens nowhere by itself, one tapped does, and a workout on screen is left alone")
    func claimedResults() async throws {
        let item = try WatchTrainPractice.outcome(workoutID: "ironroad-lift", at: Date())
        let coordinator = WatchNotificationCoordinator(center: WatchNotificationCenterFake(state: .denied), application: WatchRemoteApplicationFake(),
            haptics: WatchHapticFake(), installation: .init(platform: .watchos, storage: WatchMemoryInstallationStorage()),
            environmentProvider: { nil }, appVersion: "test", receiptStorage: .memory())
        coordinator.claimResult(workoutID: "ironroad-lift")
        coordinator.openArrived(item)
        #expect(coordinator.presentedOutcome == nil)
        coordinator.releaseClaim(workoutID: "ironroad-lift")
        coordinator.isWorkoutOnScreen = { true }
        coordinator.openArrived(item)
        #expect(coordinator.presentedOutcome == nil)
        coordinator.isWorkoutOnScreen = { false }
        coordinator.openArrived(item)
        #expect(coordinator.presentedOutcome != nil)
    }
}
