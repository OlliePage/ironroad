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
    private var before: (runID: UUID, item: RunHistoryItem)?
    private var question: ActivityQuestionPayload?
    /// The result has had the time it is given.
    private var hasWaited = false

    init(_ run: LiveRun, client: @escaping () -> SkillsAPIClient?, inbox: PhoneOutcomeInbox, refresh: @escaping () async -> Void) {
        self.run = run
        self.client = client
        self.inbox = inbox
        self.refresh = refresh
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
        case .waitingForSignal: .kept(words: here, note: WorkoutLogCopy.sendsWithSignal)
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
        guard let body = run.ending ?? run.body else { return nil }
        // Saved, the run in hand is gone and its preview with it.
        let answer = body.finishPressedAt == nil ? run.preview : RunPreview.read(body, at: now)
        var worth: RunWorth?
        if case .figures(let figures) = answer {
            worth = RunWorth(total: figures.total, bySkill: figures.bySkill,
                             next: figures.nextLevel.map { .init(level: $0.level, metres: $0.metresAway) })
        }
        return RunReading(body: body, now: now, signal: run.signal, heart: run.heart, heartZone: run.heartZone, worth: worth,
                          before: before?.runID == body.runID ? before?.item : nil, isTooFast: answer == .checkDistance)
    }

    func refusals(for kind: WorkoutRecordingKind) -> [String] {
        var lines: [String] = []
        if !kind.isIndoor, RunRecording.measures, GPSDistanceSource.isRefused {
            lines.append(RunCopy.locationIsOff(on: DeviceWords.kind))
        }
        if HKHealthStore.isHealthDataAvailable(), HKHealthStore().authorizationStatus(for: .workoutType()) == .sharingDenied {
            lines.append(RunCopy.healthIsOff)
        }
        return lines
    }

    var actions: RunActions {
        RunActions(pause: run.pause, resume: run.resume, finish: { [run] in Task { await run.finish() } }, keepGoing: run.keepGoing,
                   type: { [run] in run.type(metres: $0) }, save: { [run] in Task { await run.save() } },
                   discard: { [run] in Task { await run.discard() } }, leave: run.leaveFinish)
    }

    var race: RaceActions { RaceActions(step: run.stepGhost, choose: { [run] in run.race($0) }, medals: { [run] in run.race(medals: $0) }) }

    /// Past runs are only of use where a run is measured.
    func runsToRace(_ activity: ActivityType) -> RunsToRace? {
        guard RunRecording.measures else { return nil }
        return RunsToRace(activity: activity, plannedMetres: nil, services: .init(client: client, scope: { [run] in run.player }, health: { await HealthRunTrack.read($0) }))
    }

    func start(_ aim: RunAim, against ghost: Ghost?, medals: [MedalGhost]) async {
        _ = await run.start(aim.kind, plannedMetres: aim.plannedMetres, against: ghost, medals: medals)
    }

    /// What the finish sets this run beside. With no answer, or no earlier one, it has nothing.
    func readBefore() async {
        guard let body = run.body ?? run.ending, before?.runID != body.runID,
              let page = try? await client()?.activityHistory(kind: body.activity, limit: 5),
              let item = page.items.first(where: { $0.startedAt < body.clock.startedAt }) else { return }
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
            let detail = try? await client()?.workout(id: receipt.activityID)
            question = detail?.activities?.compactMap(\.question).first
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
