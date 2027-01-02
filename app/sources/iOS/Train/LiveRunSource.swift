import HealthKit
import IronroadCore
import Observation

/// The recorder (`LiveRun`) as the pages of a run know it.
@MainActor @Observable
final class LiveRunSource: RunSource {
    @ObservationIgnored private let run: LiveRun
    @ObservationIgnored private let client: () -> SkillsAPIClient?
    @ObservationIgnored private let inbox: PhoneOutcomeInbox
    /// Everything a paid workout changes, read again.
    @ObservationIgnored private let refresh: () async -> Void
    @ObservationIgnored private let lifts: LiveWorkoutStore?
    private var before: (runID: UUID, item: RunHistoryItem)?
    private var question: ActivityQuestionPayload?
    /// What stood before the race by heart rate that has ended, so that its files are read once.
    @ObservationIgnored private var heartScore: (runID: UUID, before: GhostScore)?
    /// The result has had the time it is given.
    private var hasWaited = false

    init(_ run: LiveRun, client: @escaping () -> SkillsAPIClient?, inbox: PhoneOutcomeInbox, refresh: @escaping () async -> Void,
         lifts: LiveWorkoutStore?) {
        self.run = run
        self.client = client
        self.inbox = inbox
        self.refresh = refresh
        self.lifts = lifts
    }

    var stage: RunStage? {
        // One saved shows its end until the player leaves it, whatever else begins.
        if run.ending != nil { return .finish(saved) }
        guard let body = run.body else { return nil }
        return run.isFinishing ? .finish(.no) : body.clock.isPaused ? .paused : .going
    }

    private var saved: RunSaved {
        let here = WorkoutLogCopy.saved(on: DeviceWords.kind)
        return switch run.saved {
        case .sending, nil: .waiting
        case .waitingForSignal: .kept(words: here, note: WorkoutLogCopy.notSentYetNote(max(1, NotSentYetNotice.count(lifts, run))))
        case .accepted: hasWaited ? .kept(words: WorkoutLogCopy.saved, note: WorkoutLogCopy.xpOnItsWay) : .waiting
        // It is asked in the Log as well, so with no signal nothing is lost.
        case .asked: question.map(RunSaved.asks) ?? (hasWaited ? .kept(words: WorkoutLogCopy.saved, note: nil) : .waiting)
        case .setAside(let reason):
            .kept(words: here, note: reason == RunSender.conflict ? WorkoutLogCopy.refusedAsConflict : WorkoutLogCopy.refusedAsInvalid)
        }
    }

    var result: PhoneClaimedResult? { nil }
    var win: MedalWin? { run.win }
    var owesClimb: Bool { run.owesClimb }
    func climbStarted() { run.climbStarted() }

    var problem: String? {
        switch run.problem {
        case .couldNotWrite: WorkoutLogCopy.couldNotKeep(on: DeviceWords.kind)
        case .couldNotOpen: WorkoutLogCopy.couldNotOpen(on: DeviceWords.kind)
        case nil: nil
        }
    }

    func reading(at now: Date) -> RunReading? {
        run.reading(at: now, before: before?.runID == (run.ending ?? run.body)?.runID ? before?.item : nil)
    }

    func refusals(for kind: WorkoutRecordingKind) -> [String] {
        var lines: [String] = []
        if kind.isMeasured, RunRecording.measures, GPSDistanceSource.isRefused {
            lines.append(RunCopy.locationIsOff(on: DeviceWords.kind))
        }
        if kind.countsSteps, RunRecording.measures, StepDistanceSource.isRefused {
            lines.append(RunCopy.motionIsOff(on: DeviceWords.kind))
        }
        if HKHealthStore.isHealthDataAvailable(), HKHealthStore().authorizationStatus(for: .workoutType()) == .sharingDenied {
            lines.append(RunCopy.healthIsOff)
        }
        return lines
    }

    var actions: RunActions {
        RunActions(pause: run.pause, resume: run.resume, finish: { [run] in Task { await run.finish() } }, keepGoing: run.keepGoing,
                   type: { [run] in run.type(metres: $0) }, typeWatts: { [run] in run.type(watts: $0) }, typeSeconds: { [run] in run.type(seconds: $0) },
                   save: { [run] in Task { await run.save() } }, discard: { [run] in Task { await run.discard() } }, leave: run.leaveFinish,
                   skipHold: run.skipHold, holdLonger: run.holdLonger, inviteSwimRival: run.inviteSwimRival)
    }

    var race: RaceActions { RaceActions(step: run.stepGhost, choose: { [run] in run.race($0) }, medals: { [run] in run.race(medals: $0) }) }

    var unclaimed: Double? { run.unclaimed }
    func say(isOurs: Bool) { run.say(isOurs: isOurs) }

    var measures: Bool { RunRecording.measures }
    var countsSteps: Bool { RunRecording.countsSteps }
    var machine: MachineSession? { RunRecording.machine }

    func runsToRace(_ activity: ActivityType) -> RunsToRace? {
        RunsToRace(activity: activity, target: .none, services: .init(
            client: client, scope: { [run] in run.player }, health: { await HealthRunTrack.read($0, activity) },
            switched: { RunRecording.medalsSwitched() }, stillToSend: { [run] in run.stillToSend }))
    }

    func start(_ aim: RunAim, against ghost: Ghost?, medals: [MedalGhost], planID: String?) async {
        _ = await run.start(aim.kind, target: aim.target, against: ghost, medals: medals, planID: planID)
    }

    var movesByHeart: Bool { run.movesByHeart }
    func heartsToRace(_ kind: WorkoutRecordingKind) -> HeartsToRace? { HeartsToRace(run, kind) }

    func start(_ aim: RunAim, against ghost: Ghost?, medals: [MedalGhost], racing heart: HeartRival, planID: String?) async {
        _ = await run.start(aim.kind, target: aim.target, against: ghost, medals: medals, heart: heart, planID: planID)
    }

    var heartEnd: RaceEnd? {
        guard let result = run.heartResult, let body = run.ending ?? run.body, let files = run.heartRides else { return nil }
        if heartScore?.runID != body.runID { heartScore = (body.runID, files.score(body.kind, before: body.clock.startedAt, scope: run.player)) }
        return RaceEnd([result], before: heartScore?.before ?? GhostScore())
    }

    func startFromWatch(_ id: UUID, aim: RunAim, against ghost: Ghost?, medals: [MedalGhost], planID: String?) async {
        _ = await run.start(aim.kind, target: aim.target, against: ghost, medals: medals, planID: planID, watchOffer: id)
    }

    func startStretches() async {
        _ = await run.start(.stretching, target: .none, stretches: StretchSession())
    }

    var routeFile: URL? { run.routeFile }

    /// What the finish sets this run beside. With no answer, or no earlier one, it has nothing.
    func readBefore() async {
        guard let body = run.body ?? run.ending, body.stretches == nil, before?.runID != body.runID,
              let page = try? await client()?.activityHistory(kind: body.activity, limit: 20),
              let item = ExercisePageCopy.own(body.kind, in: page.items).first(where: { $0.startedAt < body.clock.startedAt }) else { return }
        before = (body.runID, item)
    }

    /// Finds what the server made of the run just saved.
    func settle() async {
        (hasWaited, question) = (false, nil)
        switch run.saved {
        case .accepted:
            // It is asked for a few times. After that the app's own round is enough:
            // whatever brings the result gives it to the claim.
            for turn in 0..<8 where inbox.claimedResult == nil {
                await refresh()
                if Task.isCancelled || inbox.claimedResult != nil { return }
                if turn == 3 { hasWaited = true }
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
            }
        case .asked(let receipt):
            question = await client()?.question(about: receipt)
            hasWaited = true
        default: break
        }
    }

    func answer(_ answer: ActivityAnswer) {
        guard let question else { return }
        // Its XP comes as any other does, and the Log asks again if this is not heard.
        run.leaveFinish()
        Task {
            _ = try? await client()?.answerActivityQuestion(recordID: question.recordID, answer: answer)
            await refresh()
        }
    }

    /// Changes when there is something new to settle.
    var settles: String {
        switch run.saved {
        case .accepted(let id): "accepted \(id)"
        case .asked(let receipt): "asked \(receipt.activityID)"
        default: ""
        }
    }
}
