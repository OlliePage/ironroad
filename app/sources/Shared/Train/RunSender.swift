import Foundation
import IronroadCore

/// What a finished run needs from outside, and no more, so that the Watch can
/// send one with no inbox and no screen.
@MainActor
struct RunSending {
    /// Nil while no server is connected.
    var client: () -> SkillsAPIClient?
    /// Whose run it is.
    var scope: () -> String
    var now: () -> Date
    var files: LiveWorkoutFiles
    var recorder: any WorkoutRecorder
    var defaults = UserDefaults.standard
    /// How long Apple Health is given.
    var healthWait: Duration = .seconds(10)
    /// Before each sending: the ID the run's result will have.
    var willSend: (_ runID: UUID, _ activityID: String) -> Void = { _, _ in }
    var received: (_ runID: UUID, _ receipt: HealthActivityReceiptPayload) -> Void = { _, _ in }
    /// Something on the disk has changed.
    var changed: () -> Void = {}
    var trial: TrialRecordFile?
}

/// Takes each finished run to Apple Health and then to the server, one at a
/// time and the oldest first. Every step is on the disk before the next begins,
/// so an app that closed half-way goes on from there with the same bytes.
@MainActor
final class RunSender {
    /// A phone's clock that runs fast names an end the server's has not come
    /// to, which it refuses. After a day it is refused for something else.
    private static let longestWait: TimeInterval = 86_400
    static let invalid = "invalid", conflict = "conflict"

    private let services: RunSending
    private var sending: Task<Void, Never>?
    private var isAskedAgain = false
    private var savingToHealth: [UUID: Task<Void, Never>] = [:]

    init(_ services: RunSending) { self.services = services }

    /// Asked again while it is at it, there is still only one sending, and it
    /// takes what has been added since.
    func send() async {
        // Health needs no signal, and does not wait behind a run the server is slow to answer.
        await allToHealth()
        if let sending {
            isAskedAgain = true
            return await sending.value
        }
        let sending = Task {
            repeat {
                isAskedAgain = false
                await sendAll()
            } while isAskedAgain
            self.sending = nil
        }
        self.sending = sending
        await sending.value
    }

    private func sendAll() async {
        let scope = services.scope()
        for run in (try? services.files.unsentRuns(scope: scope)) ?? [] where run.body.setAsideReason == nil {
            guard await send(run, scope: scope) else { return }
        }
    }

    private func allToHealth() async {
        let scope = services.scope()
        for run in (try? services.files.unsentRuns(scope: scope)) ?? [] where run.body.save == .saving {
            let id = run.body.runID
            let task = savingToHealth[id] ?? Task { await toHealth(run, scope: scope) }
            savingToHealth[id] = task
            await task.value
            savingToHealth[id] = nil
        }
    }

    private func toHealth(_ run: RunDraft, scope: String) async {
        let body = run.body, end = body.end(at: services.now()), route = services.files.routeFile(body.runID, scope: scope)
        let figures = RecordedFigures(
            workoutID: body.runID.uuidString.lowercased(), kind: body.kind, clock: body.clock, metres: body.distance, track: body.track,
            routeFile: FileManager.default.fileExists(atPath: route.path) ? route : nil, power: body.power?.samples(to: end) ?? [])
        let recorder = services.recorder
        let answer = await Self.first(within: services.healthWait) { await recorder.finish(figures, at: end) } ?? .noAnswer
        note(.health, { switch answer { case .saved: .ok; case .refused: .refused; case .noAnswer: .noAnswer } }(), of: body)
        _ = write(run, .healthAnswered(answer), scope)
    }

    /// False when the next one would fare no better.
    private func send(_ run: RunDraft, scope: String) async -> Bool {
        var run = run
        while true {
            // The key can be another player's a moment before this app has heard of it.
            guard services.scope() == scope else { return false }
            switch run.body.save {
            case .running, .finished, .saving:
                return true
            case .healthAnswered(let answer):
                guard let client = services.client() else { return false }
                // The rules it is paid by. They were asked for at START and at Finish, perhaps with no signal.
                if run.body.figures == nil {
                    guard let figures = try? await client.trainPlayerFigures(startedAt: run.body.clock.startedAt, at: run.body.end(at: services.now()))
                    else { return false }
                    run = run.with { $0.figures = figures }
                }
                guard let bytes = try? APIJSONCoding.encode(Self.submission(run.body, answer)), let next = write(run, .submissionWritten(bytes), scope)
                else { return true }
                run = next
            case .submissionWritten(let bytes):
                guard let client = services.client(),
                      let sent = try? APIJSONCoding.decode(HealthActivitySubmission.self, from: bytes) else { return false }
                let activityID = ActivityAwards.activityID(foundingRecordID: sent.submissionID)
                services.willSend(run.body.runID, activityID)
                do {
                    let receipt = try await client.submitHealthActivity(body: bytes, planID: run.body.planID, target: run.body.target, isRecordedHere: true)
                    // Another copy of this run came first, and the result is under its name.
                    if receipt.activityID != activityID, receipt.linkState != .pending { services.willSend(run.body.runID, receipt.activityID) }
                    note(.submission, receipt.linkState == .pending ? .asked : receipt.duplicate ? .duplicate : .ok, of: run.body)
                    guard let next = write(run, .accepted(recordID: sent.submissionID), scope) else { return true }
                    run = next
                    // This cosmetic belongs to the sender of the accepted row, even if a new
                    // player has taken over the screen while the server was answering.
                    RunsToRace.awardPennant(for: run.body, receipt: receipt, scope: scope, defaults: services.defaults)
                    if services.scope() == scope { services.received(run.body.runID, receipt) }
                } catch SkillsAPIError.conflict {
                    // The server has this record as somebody else's, or as another outing.
                    note(.submission, .refused, of: run.body)
                    return setAside(run, Self.conflict, scope)
                } catch SkillsAPIError.invalidRequest where services.now().timeIntervalSince(run.body.end(at: services.now())) > Self.longestWait {
                    note(.submission, .refused, of: run.body)
                    return setAside(run, Self.invalid, scope)
                } catch SkillsAPIError.transport {
                    note(.submission, .noSignal, of: run.body)
                    return false
                } catch {
                    note(.submission, .serverError, of: run.body)
                    // It may be this one that the server falls over on, and the others would wait behind it for ever.
                    return true
                }
            case .accepted(let recordID):
                if run.body.stretches != nil {
                    // It went nowhere, so there is no track to send.
                    guard let next = write(run, .trackSent, scope) else { return true }
                    run = next
                    continue
                }
                guard let client = services.client() else { return false }
                guard mayAsk(run, client) else { return true }
                do {
                    try await client.saveActivityTrack(Self.track(run.body, recordID: recordID))
                    note(.track, .ok, of: run.body)
                } catch {
                    if let goesOn = waits(run, after: error, at: .track, client, scope) { return goesOn }
                }
                guard let next = write(run, .trackSent, scope) else { return true }
                run = next
            case .trackSent:
                // Health's own copy brings it as well where the player lets
                // Ironroad read workouts, so a refusal is not asked about again.
                if let outing = Self.outing(run.body) {
                    guard let client = services.client() else { return false }
                    guard mayAsk(run, client) else { return true }
                    do {
                        _ = try await client.diarySubmitOutings([outing])
                        note(.diary, .ok, of: run.body)
                    } catch {
                        if let goesOn = waits(run, after: error, at: .diary, client, scope) { return goesOn }
                    }
                }
                guard let next = write(run, .done, scope) else { return true }
                run = next
            case .done:
                try? FileManager.default.removeItem(at: services.files.routeFile(run.body.runID, scope: scope))
                try? services.files.removeUnsentRun(run.body.runID, scope: scope)
                services.changed()
                return true
            }
        }
    }

    // MARK: - After the run is paid

    private func mayAsk(_ run: RunDraft, _ client: SkillsAPIClient) -> Bool {
        run.body.turnedAway?.mayAsk(with: client.signInMark, at: services.now()) != false
    }

    /// Whether the next run may go while this one waits for its track or its
    /// place in the diary. Nil where the server will never take that, and then
    /// the run goes on without it.
    private func waits(_ run: RunDraft, after error: any Error, at step: TrialEvent.Step, _ client: SkillsAPIClient, _ scope: String) -> Bool? {
        var turned = run.body.turnedAway ?? TurnedAway()
        switch error {
        case SkillsAPIError.transport:
            note(step, .noSignal, of: run.body)
            return false
        case SkillsAPIError.unauthorised, SkillsAPIError.writeNotConfigured:
            turned.keyWasRefused(client.signInMark, at: services.now())
        case SkillsAPIError.server(let status) where status == 408 || status == 429 || status >= 500:
            turned.serverWasAway(at: services.now())
            if turned.isLetGo(ranAt: run.body.end(at: services.now()), now: services.now()) { fallthrough }
        default:
            note(step, .dropped, of: run.body)
            return nil
        }
        note(step, .serverError, of: run.body)
        try? services.files.writeUnsent(run.with { $0.turnedAway = turned }, scope: scope)
        return true
    }

    private func setAside(_ run: RunDraft, _ reason: String, _ scope: String) -> Bool {
        try? services.files.writeUnsent(run.with { $0.setAsideReason = reason }, scope: scope)
        services.changed()
        return true
    }

    /// Nil when it is not on the disk, and then the next step may not begin.
    private func write(_ run: RunDraft, _ step: RunSaveStep, _ scope: String) -> RunDraft? {
        let next = run.with {
            $0.save = step
            $0.turnedAway = nil
        }
        do { try services.files.writeUnsent(next, scope: scope) } catch { return nil }
        services.changed()
        return next
    }

    /// Under its own run, for another can have begun since.
    private func note(_ step: TrialEvent.Step, _ answer: TrialEvent.Answer, of body: RunBody) {
        services.trial?.add(.save(step, answer), at: services.now(), of: body.clock.startedAt)
    }

    // MARK: - What is sent

    /// Health's ID and times where it has the run, else Ironroad's own. The
    /// distance and the time spent running are always ours.
    private static func window(_ body: RunBody, _ answer: WorkoutRecorderSave?) -> (id: String, start: Date, end: Date) {
        if case .saved(let saved)? = answer { return (saved.id, saved.start, saved.end) }
        return (body.runID.uuidString.lowercased(), body.clock.startedAt, body.finishPressedAt ?? body.clock.startedAt)
    }

    static func submission(_ body: RunBody, _ answer: WorkoutRecorderSave) -> HealthActivitySubmission {
        let (id, start, end) = window(body, answer), active = min(body.paidSeconds(at: end), end.timeIntervalSince(start))
        let version = body.figures.flatMap { ScoringVersion.supported(id: $0.scoringVersion) } ?? .current
        // A ride indoors is sent with its watts and no distance, for it is paid by nothing else.
        let evidence = body.evidence(metres: body.distance, activeSeconds: active)
        let score = try? ActivityScoring.score(evidence, version: version)
        return HealthActivitySubmission(
            submissionID: ActivityAwards.healthRecordID(workoutUUID: id), workoutUUID: id, sourceRevision: 1, activity: body.activity,
            startedAt: start, endedAt: end, activeSeconds: active, distanceMetres: evidence.distanceMetres, averageWatts: evidence.averageWatts,
            method: score?.method ?? .durationEstimate, heartRateBaseXP: nil, formulaVersion: body.figures?.scoringVersion ?? version.id)
    }

    /// Sent without a distance too: it is what tells a treadmill from the road.
    static func track(_ body: RunBody, recordID: String) -> ActivityTrackSubmission {
        let metres = body.distance ?? 0
        let end = body.finishPressedAt ?? body.clock.startedAt
        var track = ActivityTrackSubmission(
            recordID: recordID, runID: body.runID.uuidString.lowercased(), activity: body.activity, startedAt: body.clock.startedAt, endedAt: end,
            activeSeconds: min(body.clock.activeSeconds(at: end), end.timeIntervalSince(body.clock.startedAt)), distanceMetres: metres,
            isIndoor: body.isIndoor, distanceSource: body.typedMetres == nil ? body.distanceSource : .typed,
            // Where it had to be told, the part that was measured is not the whole of it.
            metres: body.typedMetres == nil && metres > 0 ? body.track : [])
        track.target = body.target
        track.wonBy = body.raceWinner(at: end)
        return track
    }

    /// Nil when Health did not answer: its copy may still come, under another
    /// ID, and the outing would be counted twice.
    static func outing(_ body: RunBody) -> DiaryOutingPayload? {
        guard case .some(let answer) = body.healthAnswer, answer != .noAnswer,
              let kind = outingKind(body.kind) else { return nil }
        let (id, start, end) = window(body, answer), active = min(body.paidSeconds(at: end), end.timeIntervalSince(start))
        guard active > 0 else { return nil }
        return DiaryOutingPayload(id: id, kind: kind, startedAt: start, endedAt: end, durationSeconds: active,
                                  distanceMetres: body.distance.flatMap { $0 > 0 ? $0 : nil }, ascentMetres: nil)
    }

    private static func outingKind(_ kind: WorkoutRecordingKind) -> DiaryOutingKind? {
        switch kind.activity {
        case .running: .running
        case .walking: .walking
        // The metres of a gym bike are none of the road's.
        case .cycling: kind.isIndoor ? .indoorCycling : .cycling
        case .swimming: .swimming
        case .rowing: .rowing
        case .stretching: .stretching
        default: nil
        }
    }

    /// Whichever comes first. What is still going then goes on unheard.
    static func first<Value: Sendable>(within wait: Duration, _ work: @escaping @MainActor () async -> Value) async -> Value? {
        let (stream, voice) = AsyncStream.makeStream(of: Value?.self)
        let worker = Task { voice.yield(await work()) }
        let timer = Task {
            try? await Task.sleep(for: wait)
            voice.yield(nil)
        }
        defer {
            timer.cancel()
            _ = worker
        }
        for await value in stream { return value }
        return nil
    }
}

private extension RunDraft {
    func with(_ change: (inout RunBody) -> Void) -> RunDraft {
        var body = body
        change(&body)
        return RunDraft(deviceID: deviceID, revision: revision + 1, updatedAt: updatedAt, body: body)
    }
}
