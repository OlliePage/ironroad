import Foundation
import IronroadCore
import Observation
import Testing

@testable import Ironroad

/// A workout on this device: every change is on disk before it is on screen,
/// and nothing but the player ends one. No screen is involved.
@Suite("Live workout store")
@MainActor
struct LiveWorkoutStoreTests {
    nonisolated private static let six = Date(timeIntervalSince1970: 1_798_394_400)

    /// One player's device: a folder, its settings, a clock and a server that answers or does not.
    @MainActor private final class Device {
        enum Server { case answers, noSignal, gone, broken, switchedOff }

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lift-\(UUID().uuidString)", isDirectory: true)
        let defaults = UserDefaults(suiteName: "lift-\(UUID().uuidString)")!
        var scope = "one", now = six, server = Server.answers, version = 9
        /// How long the last question was given.
        var waited: TimeInterval?
        var files: LiveWorkoutFiles { LiveWorkoutFiles(directory: folder) }

        func store(canLog: Bool = true, undoWait: Duration = .seconds(6)) -> LiveWorkoutStore {
            LiveWorkoutStore(.init(client: { self.client }, scope: { self.scope }, energy: { nil }, now: { self.now }, isReady: true,
                                   canLog: canLog, defaults: defaults, files: files,
                                   restFacts: [.init(id: "one", muscle: nil, text: "One."), .init(id: "chest", muscle: .chest, text: "Chest.")],
                                   undoWait: undoWait))
        }

        private var client: SkillsAPIClient {
            let server = server, version = version
            return SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: "read", transport: { request in
                let url = request.url!
                await MainActor.run { self.waited = request.timeoutInterval }
                func answer(_ status: Int, _ body: Data) -> (Data, URLResponse) {
                    (body, HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
                }
                switch server {
                case .noSignal: throw URLError(.notConnectedToInternet)
                case .broken: return answer(500, Data())
                case .switchedOff: return answer(403, Data())
                case .gone where url.path != "/train":
                    return answer(404, Data(#"{"error":{"code":"routine_not_found","message":"No."}}"#.utf8))
                case .answers, .gone: break
                }
                if url.path == "/train" { return answer(200, try APIJSONCoding.encode(LiveWorkoutStoreTests.home)) }
                let id = url.lastPathComponent, start = LiveWorkoutStoreTests.start("push-a", version: version, plan: url.path.contains("/plans/") ? id : nil)
                return answer(200, try APIJSONCoding.encode(start.planID == nil ? LiveWorkoutStoreTests.start(id, version: version) : start))
            })
        }

        func draft() throws -> LiveWorkoutDraft {
            guard case .draft(let draft)? = try files.readDraft(scope: scope) else { throw CocoaError(.fileNoSuchFile) }
            return draft
        }

        /// Where the draft is, found by looking and not by knowing the name of the folder.
        var kept: [URL] {
            (FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? [])
                .filter { !$0.hasDirectoryPath }
        }

        func plant(_ data: Data) throws -> URL {
            try files.write(LiveWorkoutDraft(deviceID: "other", revision: 7, updatedAt: now,
                                             body: LiveWorkout(LiveWorkoutStoreTests.start("push-a"), id: UUID(), at: now)), scope: scope)
            let url = try #require(kept.first { $0.lastPathComponent.hasPrefix("draft") })
            try data.write(to: url)
            return url
        }
    }

    nonisolated private static let home = TrainHomePayload(schemaVersion: 1, parts: .init([.lift]), suggested: nil, routines: [
        .init(routineID: "push-a", title: "Push A", folderTitle: nil, source: "hevy", exerciseCount: 4, setCount: 9, minutes: 40,
              lastXP: nil, lastDoneAt: nil, skills: ["chest"], templateIDs: ["press"], inReach: []),
    ])

    /// A lift with a best, one never done before, a hold and a run.
    /// A plan of it is 5 kg heavier for the day.
    nonisolated private static func start(_ routineID: String, version: Int = 9, plan: String? = nil) -> TrainStartPayload {
        let lift = LoggedSet(kind: "normal", weightKilograms: plan == nil ? 80 : 85, repetitions: 8)
        func figures(_ id: String, _ kind: LiftEntryKind, _ skill: Skill, best: Double?,
                     activity: TrainExerciseFigures.Activity? = nil) -> TrainExerciseFigures {
            TrainExerciseFigures(templateID: id, title: id, entryKind: kind, activity: activity,
                                 shares: activity == nil ? [.init(skill: skill.rawValue, share: 1)] : [],
                                 rollingBest: best.map { .init(exerciseID: id, peak: $0, referenceValue: $0, lastObservation: six.addingTimeInterval(-86_400)) })
        }
        return TrainStartPayload(
            schemaVersion: 1, routineID: routineID, title: "Push A",
            exercises: [
                .init(templateID: "press", title: "Press", notes: nil, supersetID: nil, restSeconds: 90, targets: Array(repeating: lift, count: 3)),
                .init(templateID: "fly", title: "Fly", notes: nil, supersetID: nil, restSeconds: nil, targets: Array(repeating: lift, count: 2)),
                .init(templateID: "hold", title: "Hold", notes: nil, supersetID: nil, restSeconds: nil,
                      targets: [LoggedSet(kind: "normal", durationSeconds: 45)]),
                .init(templateID: "run", title: "Run", notes: nil, supersetID: nil, restSeconds: nil,
                      targets: Array(repeating: LoggedSet(kind: "normal", distanceMetres: 400), count: 2)),
            ],
            figures: .init(player: TrainPlayerFigures(
                schemaVersion: 1, scoringVersion: version, instant: six, bodyMassKilograms: 80, energyMultiplier: 1,
                trainingMultiplier: nil, comebackMultiplier: nil, drinkMultiplier: nil, totalsBefore: []), exercises: [
                    figures("press", .weighted, .chest, best: 100), figures("fly", .weighted, .chest, best: nil),
                    figures("hold", .timed, .core, best: 80),
                    figures("run", .distance, .quads, best: nil, activity: .init(type: .running, countsDistance: true)),
                ]), lastXP: 4_000, planID: plan)
    }

    private func started(_ device: Device) async throws -> LiveWorkoutStore {
        let store = device.store()
        try await store.start(routineID: "push-a")
        _ = try #require(store.workout)
        return store
    }

    private func block(_ store: LiveWorkoutStore, _ index: Int) throws -> LiveWorkout.Block { try #require(store.workout?.blocks[index]) }

    private func row(_ store: LiveWorkoutStore, _ index: Int, _ row: Int) throws -> LiveWorkout.RowReference {
        let block = try block(store, index)
        return .init(block: block.id, row: block.rows[row].id)
    }

    #if os(iOS)
    /// The server records acceptance, but the connection drops before the phone hears it.
    @MainActor private final class RookEndpoint {
        let device: Device
        let workoutID: String
        let wagerID = UUID().uuidString.lowercased()
        var calls: [String] = []
        var acceptedAt: Date?
        var accepted: Bool { acceptedAt != nil }

        init(_ device: Device, workoutID: String) {
            self.device = device
            self.workoutID = workoutID
        }

        func open(secure: Bool = true) -> LiveWorkoutStore {
            let url = URL(string: secure ? "https://example.invalid" : "http://example.invalid")!
            let client = SkillsAPIClient(baseURL: url, readKey: "read", appWriteKey: "write",
                                         transport: { request in try await self.answer(request) })
            let device = self.device
            return LiveWorkoutStore(.init(client: { client }, scope: { device.scope }, energy: { nil }, now: { device.now },
                                          defaults: device.defaults, files: device.files))
        }

        func answer(_ request: URLRequest) throws -> (Data, URLResponse) {
            let url = try #require(request.url)
            let call = "\(request.httpMethod ?? "") \(url.path)"
            calls.append(call)
            try #require(url.host == "example.invalid" && url.scheme == "https" && device.scope == "one")
            let key = request.value(forHTTPHeaderField: "Authorization")
            switch call {
            case "POST /train/rook/offer":
                let offer = try APIJSONCoding.decode(RookOfferRequest.self, from: #require(request.httpBody))
                try #require(key == "write" && offer == RookOfferRequest(workoutID: workoutID, routineID: "push-a"))
            case "POST /train/rook/decision":
                let decision = try APIJSONCoding.decode(RookDecisionRequest.self, from: #require(request.httpBody))
                try #require(key == "write" && decision == RookDecisionRequest(id: wagerID, accept: true))
                let saved = try device.draft().body
                try #require(saved.pendingRookDecision == wagerID && !accepted)
                acceptedAt = device.now
                throw URLError(.networkConnectionLost)
            case "GET /train/rook/\(workoutID)":
                try #require(key == "read" && accepted)
            default:
                Issue.record("Unexpected request \(call)")
                throw URLError(.badURL)
            }
            let slots = (0..<3).map { index in
                RookWager.Set(templateID: "press", index: index, lift: nil)
            }
            let answer = RookWager(id: wagerID, workoutID: workoutID, routineID: "push-a",
                                   state: accepted ? .accepted : .offered, winChance: 40, yourStake: 4, rookStake: 9,
                                   expiresAt: acceptedAt.map { $0 + 86_400 } ?? (device.now + 300), sets: slots, receipt: nil,
                                   terms: .init(baseline: 201, chance: 40))
            return (try APIJSONCoding.encode(answer), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
    }

    private func rookStart() -> TrainStartPayload {
        let sample = Self.start("push-a")
        let press = sample.exercises[0], figures = sample.figures.exercises[0]
        return TrainStartPayload(schemaVersion: 1, routineID: "push-a", title: "Push A", exercises: [press],
            figures: .init(player: sample.figures.player, exercises: [
                .init(templateID: press.templateID, title: press.title, entryKind: .weighted, shares: figures.shares,
                      rollingBest: figures.rollingBest, lastSets: press.targets)
            ]), lastXP: sample.lastXP)
    }

    @Test("Only an accepted free lift names its plan, even with two identical sessions today")
    func plannedRivalDay() throws {
        let base = rookStart(), id = UUID(), now = Self.six
        var start = TrainStartPayload(schemaVersion: 1, routineID: base.routineID, title: base.title,
            exercises: base.exercises, figures: base.figures, lastXP: base.lastXP, planID: "first")
        let plan = try RivalLiftPlan(id: "first", version: "one", exercises: base.exercises)
        start.rivalLiftPlan = plan
        let settings = RivalSettings(revision: 7, state: .active, name: "Ash")
        let visit = RivalPlanVisit(plan: plan, workoutID: id, revision: 7)
        let match = try #require(RivalMatch(start, settings: settings, plannedVisit: visit))
        let career = RivalCareer(seed: 12, daysPerWeek: 7, weeklyXP: 0, levels: [], difficulty: .normal)
        let profile = RivalProfile(settings: settings, weekStart: now, trainingDays: [],
                                   meetingsThisWeek: 1, season: career.season)
        func session(_ key: String) -> XPForecastSessionPayload {
            .init(planID: key, routineID: base.routineID, title: base.title, plannedAt: now, day: "",
                  xp: 100, skills: [], muscleMemoryXP: 0, powerBefore: 1, powerAfter: 1,
                  totalLevelBefore: 15, totalLevelAfter: 15, levelUps: [], nextLevels: [], kineticsForged: 0,
                  topSkill: nil, coverage: .init(exerciseCount: 1, estimatedExerciseCount: 1, isComplete: true,
                                                notEstimated: []), assumptions: [], exercises: [],
                  activities: [], scoringContext: nil)
        }
        func day(_ live: LiveWorkout) -> RivalForecastDay? {
            RivalForecastDay(profile, date: now, today: now, calendar: .init(timeZone: .current), live: live)
        }
        var wrong = LiveWorkout(start, id: UUID(), at: now)
        wrong.join(match)
        #expect(wrong.rivalMatch == nil)
        var live = LiveWorkout(start, id: id, at: now)
        live.join(match, gearLocked: true)
        #expect(live.rivalMatch == nil)
        live.join(match)
        #expect(live.rookWagerInvitation == nil)
        #expect(day(live)?.suggestion(for: session("first")) == nil)
        live.acceptRookMatch()
        #expect(day(live)?.suggestion(for: session("first")) == "Training with Ash")
        #expect(day(live)?.suggestion(for: session("second")) == nil)
        #expect(day(live)?.joinedSession(in: [session("second"), session("first")]) == "first")
        #expect(day(live)?.joinedSession(in: [session("second")]) == nil)
        live.trainSolo()
        #expect(day(live)?.suggestion(for: session("first")) == nil)
    }

    @Test("Gear acceptance survives an empty profile and reopens only for the same workout", arguments: [false, true])
    func gearWagerRecovery(expired: Bool) async throws {
        let device = Device(), start = rookStart(), id = UUID()
        let settings = RivalSettings(revision: 7, state: .active, name: "Ash")
        let preview = try #require(RivalMatch(start, settings: settings))
        var workout = LiveWorkout(start, id: id, at: device.now)
        workout.join(preview)
        try device.files.write(LiveWorkoutDraft(deviceID: "phone", revision: 1, updatedAt: device.now, body: workout), scope: device.scope)
        let terms = RivalWagerRequest(revision: 7, season: 1, yourItem: "coat", rivalItem: "hat", workoutID: id)
        let held = preview.redrawn(difficulty: settings.difficulty)
        let client = SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: "read", appWriteKey: "write",
                                     transport: { request in
            try await MainActor.run {
                let url = try #require(request.url)
                try #require(device.scope == "one")
                var profile = RivalProfile(settings: settings, weekStart: Self.six, trainingDays: [], meetingsThisWeek: 1)
                if request.httpMethod == "POST" {
                    let sent = try APIJSONCoding.decode(RivalWagerRequest.self, from: #require(request.httpBody))
                    let saved = try device.draft().body
                    try #require(sent == terms && saved.pendingGearDecision == terms)
                    if device.now == Self.six { throw URLError(.networkConnectionLost) }
                    let stake = RivalStake(season: 1, yourItem: "coat", rivalItem: "hat", status: expired ? "draw" : "locked", workoutID: id)
                    let wager = RivalWager(available: [], locked: expired ? nil : stake, last: expired ? stake : nil)
                    profile = RivalProfile(settings: settings, weekStart: Self.six, trainingDays: [], meetingsThisWeek: 1, wager: wager)
                    if !expired { profile.match = held }
                }
                return (try APIJSONCoding.encode(profile), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
        })
        func open() -> LiveWorkoutStore {
            LiveWorkoutStore(.init(client: { client }, scope: { device.scope }, energy: { nil }, now: { device.now },
                                   defaults: device.defaults, files: device.files))
        }
        let confirmed = await open().lockGear(terms)
        #expect(!confirmed)
        let resumed = open()
        await resumed.requestRookQuote(for: id)
        #expect(resumed.rookQuote == nil && resumed.workout?.rookWagerInvitation == nil)
        resumed.change { $0.trainSolo() }
        resumed.log(.repetitions(8))
        #expect(resumed.rookUncertain && resumed.workout?.hasLoggedSets == false)
        device.now = Self.six + (expired ? 86_401 : 60)
        device.scope = "two"
        await resumed.retryRookDecision()
        #expect(resumed.rookUncertain)
        device.scope = "one"
        await resumed.retryRookDecision()
        let saved = try device.draft().body
        #expect(saved.id == id && saved.pendingGearDecision == nil)
        #expect(saved.rookGearLocked == !expired)
        #expect(saved.rivalMatch == (expired ? preview : held))
    }

    private func rookDraft() throws -> (Device, UUID, LiveWorkout.RowReference, RookEndpoint) {
        let device = Device(), start = rookStart()
        let id = try #require(UUID(uuidString: "8D060726-1111-4111-8111-000000000001"))
        var workout = LiveWorkout(start, id: id, at: device.now)
        workout.join(try #require(RivalMatch(start, settings: .init(state: .active))))
        let first = try #require(workout.current)
        try device.files.write(LiveWorkoutDraft(deviceID: "phone", revision: 1, updatedAt: device.now, body: workout), scope: device.scope)
        let server = RookEndpoint(device, workoutID: id.uuidString.lowercased())
        return (device, id, first, server)
    }

    @Test("A late offer cannot strand a workout that started before the wager window")
    func rookWagerWindow() async throws {
        let (device, id, _, server) = try rookDraft()
        let store = server.open()
        device.now = Self.six + 240
        await store.requestRookQuote(for: id)
        let quote = try #require(store.rookQuote)
        #expect(store.rookQuoteDeadline(quote) == Self.six + 300)
        device.now = Self.six + 421
        try #require(device.now < quote.expiresAt)
        await store.answerRookQuote(accept: true)
        #expect(store.rookQuote == nil && !store.rookUncertain)
        let resumed = server.open()
        await resumed.requestRookQuote(for: id)
        #expect(server.calls == ["POST /train/rook/offer"])
        resumed.log(.repetitions(8))
        let sent = try #require(try device.draft().body.submission(finishedAt: device.now + 60, keepBoth: false))
        #expect(sent.rookSlots == nil && sent.startedAt == Self.six)
    }

    @Test("Leaving an unreachable wager keeps a separate solo draft only on the original account")
    func rookWagerOffline() async throws {
        let (device, id, _, server) = try rookDraft()
        let store = server.open()
        await store.requestRookQuote(for: id)
        await store.answerRookQuote(accept: true)
        try #require(store.rookUncertain && server.accepted)
        let offline = server.open(secure: false)
        device.scope = "two"
        offline.continueWithoutWager()
        #expect(offline.rookUncertain)
        device.scope = "one"
        offline.continueWithoutWager()
        let solo = try device.draft().body
        #expect(solo.id != id && solo.pendingRookDecision == nil && solo.rookWagerID == nil)
        let resumed = server.open()
        resumed.log(.repetitions(8))
        let sent = try #require(try device.draft().body.submission(finishedAt: device.now + 60, keepBoth: false))
        #expect(sent.id == solo.id.uuidString.lowercased() && sent.rookSlots == nil)
        #expect(server.calls == ["POST /train/rook/offer", "POST /train/rook/decision"])
    }

    @Test("A lost Rook acceptance locks logging until the same account recovers it without a second stake")
    func rookWagerRecovery() async throws {
        let (device, id, first, server) = try rookDraft()
        await server.open(secure: false).requestRookQuote(for: id)
        #expect(server.calls.isEmpty)
        do {
            let store = server.open()
            await store.requestRookQuote(for: id)
            try #require(store.rookQuote?.id == server.wagerID)
            await store.answerRookQuote(accept: true)
            #expect(server.accepted && store.rookUncertain)
            store.log(.repetitions(8))
            let kept = try device.draft().body
            #expect(kept.pendingRookDecision == server.wagerID && kept.rookWagerID == nil && !kept.hasLoggedSets)
            device.scope = "two"
            await store.retryRookDecision()
            #expect(server.open().workout == nil)
        }
        device.scope = "one"
        device.now = Self.six + 421
        let recovered = server.open()
        try #require(recovered.rookUncertain)
        await recovered.requestRookQuote(for: id)
        #expect(server.calls == ["POST /train/rook/offer", "POST /train/rook/decision"])
        await recovered.retryRookDecision()
        await recovered.retryRookDecision()
        let bound = try device.draft().body
        #expect(!recovered.rookUncertain && bound.pendingRookDecision == nil)
        #expect(bound.rookWagerID == server.wagerID && bound.id == id && bound.current == first)
        #expect(bound.rookLift(first) == nil && bound.rookScore() == nil)
        recovered.log(.repetitions(8))
        let sent = try #require(try device.draft().body.submission(finishedAt: device.now + 60, keepBoth: false))
        #expect(sent.rookSlots == [0])
        #expect(server.calls == ["POST /train/rook/offer", "POST /train/rook/decision", "GET /train/rook/\(server.workoutID)"])
    }
    #endif

    // MARK: - A hold

    /// The hold of 45 seconds in hand, its START tapped at 18:00:00.
    private func holding(_ device: Device) async throws -> LiveWorkoutStore {
        let store = try await started(device), hold = try block(store, 2).id
        store.change { $0.bringForward(hold) }
        store.startHold()
        #expect(store.workout?.hold?.endsAt == Self.six + 50)
        return store
    }

    @Test("A hold that ends while the app is closed is logged as of the moment it ended, once")
    func holdEndsWhileClosed() async throws {
        let device = Device()
        _ = try await holding(device)
        #expect(try device.draft().body.hold != nil)
        device.now = Self.six + 180
        for _ in 0..<2 {
            let store = device.store(), rows = try block(store, 2).rows
            #expect(rows.map(\.set.durationSeconds) == [45] && rows[0].loggedAt == Self.six + 50)
            #expect(store.workout?.rest?.endsAt == Self.six + 170 && store.workout?.hold == nil)
            store.settleHold()
        }
    }

    @Test("Fifteen seconds more, and a Stop, are on disk as they are pressed")
    func holdLongerAndStop() async throws {
        let device = Device(), store = try await holding(device)
        device.now = Self.six + 40
        store.holdLonger()
        #expect(try device.draft().body.hold?.targetSeconds == 60)
        // Its first end is not one any more.
        device.now = Self.six + 52
        store.settleHold()
        #expect(store.workout?.hold != nil)
        store.stopHold()
        #expect(try device.draft().body.blocks[2].rows[0].set.durationSeconds == 47)
        #expect(store.workout?.rest?.startedAt == Self.six + 52)
    }

    @Test("What a hold pays so far never falls, and ends as what its row is paid")
    func holdXP() async throws {
        let device = Device(), store = try await holding(device)
        let soFar = (0...45).map { store.holdXP(seconds: $0) }
        #expect(soFar[0] == nil && soFar.dropFirst().allSatisfy { $0 != nil })
        #expect(zip(soFar.dropFirst(), soFar.dropFirst(2)).allSatisfy { ($0 ?? 0) <= ($1 ?? 0) })
        let row = try row(store, 2, 0)
        device.now = Self.six + 50
        store.settleHold()
        guard case .xp(let paid)? = store.reading?.rows[row.row] else { Issue.record("Not paid"); return }
        #expect(abs(paid - (soFar[45] ?? 0)) < 0.5 && paid > 0)
    }

    // MARK: - Closed and opened again

    @Test("Closed in the middle of a rest, or of a run, it comes back as it was")
    func closedAndOpened() async throws {
        let device = Device(), store = try await started(device)
        store.log(.repetitions(8))
        device.now += 60
        store.log(.repetitions(7))
        let resting = try #require(store.workout)
        #expect(resting.rest != nil && resting.shownXP > 0)
        #expect(device.store().workout == resting)
        #expect(device.store().reading == store.reading && device.store().road == store.road && device.store().strip == store.strip)

        let run = try block(store, 3).id
        store.change { $0.bringForward(run) }
        store.change { $0.startClock(at: device.now + 30) }
        let running = try #require(store.workout)
        #expect(running.distanceClock?.startedAt == device.now + 30 && running.rest == nil)
        #expect(device.store().workout == running)
    }

    @Test("The line of a rest is the same after the app was closed, and the next rest has another")
    func restLine() async throws {
        let device = Device(), store = try await started(device)
        store.log(.repetitions(8))
        let line = try #require(store.workout?.restLine)
        #expect(device.store().workout?.restLine == line)
        // More time is the same rest, with the same line.
        store.change { $0.moveRest(by: 15, now: device.now) }
        #expect(store.workout?.restLine == line)
        device.now += 60
        store.log(.repetitions(8))
        #expect(try #require(store.workout?.restLine).id != line.id)
    }

    @Test("Each change is one more on disk, and one that changes nothing is not written")
    func revisions() async throws {
        let device = Device(), store = try await started(device)
        #expect(try device.draft().revision == 1)
        let first = try row(store, 0, 0), second = try row(store, 0, 1), press = first.block, fly = try block(store, 1).id
        let changes: [(String, () -> Void)] = [
            ("log", { store.log(.repetitions(8)) }),
            ("rest", { store.change { $0.moveRest(by: 15, now: device.now) } }),
            ("undo", { store.undoLast(in: press) }),
            ("weight", { store.change { $0.setWeight(82.5, second) } }),
            ("kind", { store.change { $0.setKind("failure", second) } }),
            ("add", { store.change { $0.addSet(to: press, id: UUID()) } }),
            ("remove", { store.change { $0.removeSet(second) } }),
            ("bring forward", { store.change { $0.bringForward(fly) } }),
        ]
        for (index, change) in changes.enumerated() {
            change.1()
            let draft = try device.draft()
            #expect(draft.revision == index + 2 && draft.body == store.workout, "\(change.0)")
        }
        let last = try device.draft()
        store.change { $0.bringForward(fly) }
        #expect(try device.draft() == last)
        // The next opening counts on from there, and is still the same device.
        device.store().log(.repetitions(8))
        #expect(try device.draft().revision == changes.count + 2)
        #expect(try device.draft().deviceID == last.deviceID && UUID(uuidString: last.deviceID) != nil)
    }

    @Test("A set is on disk before it is on screen")
    func diskFirst() async throws {
        let device = Device(), store = try await started(device)
        var onDisk: Int?
        withObservationTracking { _ = store.workout } onChange: {
            // Called as the value is about to move.
            MainActor.assumeIsolated { onDisk = try? device.draft().body.blocks[0].loggedCount }
        }
        store.log(.repetitions(8))
        #expect(onDisk == 1)
    }

    @Test("A set that could not be written stays on screen, and goes to disk with the next one")
    func aFailedWrite() async throws {
        let device = Device(), store = try await started(device)
        let folder = try #require(device.kept.first).deletingLastPathComponent().path
        func lock(_ isLocked: Bool) throws {
            try FileManager.default.setAttributes([.posixPermissions: isLocked ? 0o500 : 0o700], ofItemAtPath: folder)
        }
        try lock(true)
        store.log(.repetitions(8))
        #expect(try block(store, 0).loggedCount == 1 && store.problem == .couldNotWrite)
        #expect(try device.draft().body.blocks[0].loggedCount == 0)
        // What cannot be taken off the disk would be back at the next opening, so it stays on screen too.
        store.discard()
        #expect(store.workout != nil)
        try lock(false)
        store.log(.repetitions(8))
        #expect(store.problem == nil)
        #expect(try device.draft().body == store.workout && device.draft().revision == 2)

        // With no next one, coming back to the app is enough.
        try lock(true)
        store.log(.repetitions(8))
        try lock(false)
        store.load()
        #expect(try store.problem == nil && device.draft().body == store.workout)
    }

    // MARK: - What it pays

    @Test("Figures the app cannot use never stop a set")
    func noFigures() async throws {
        let device = Device()
        device.version = 99
        let store = try await started(device)
        #expect(store.reading == nil && store.road == nil)
        // The strip is still there to log from.
        #expect(store.strip == Array(repeating: .waiting, count: 30))
        store.log(.repetitions(8))
        #expect(try device.draft().body.blocks[0].loggedCount == 1)
    }

    @Test("The strip is the set in hand's: repetitions, seconds in fives, and none for a run")
    func strips() async throws {
        let device = Device(), store = try await started(device)
        #expect(store.strip.count == 30 && !store.strip.contains(.waiting))
        let eighth = store.strip[7]
        store.log(.repetitions(8))
        let row = try row(store, 0, 0).row
        #expect(store.reading?.rows[row] == eighth && store.workout?.shownXP == store.reading?.total)
        #expect((store.road?.end ?? 0) >= (store.reading?.total ?? .infinity))
        let hold = try block(store, 2).id, run = try block(store, 3).id
        store.change { $0.bringForward(hold) }
        #expect(store.strip.count == 120)
        store.change { $0.bringForward(run) }
        #expect(store.strip == [])
    }

    @Test("A lap so slow that the run pays less brings the figure on screen down, and says by how much")
    func itFalls() async throws {
        let device = Device(), store = try await started(device), run = try block(store, 3).id
        store.log(.repetitions(8))
        store.change { $0.bringForward(run) }
        store.log(.distance(metres: 400, seconds: 90))
        let fast = try #require(store.workout?.shownXP)
        store.log(.distance(metres: 100, seconds: 200))
        let shown = try #require(store.workout?.shownXP), hit = try #require(store.hit), second = try row(store, 3, 1)
        #expect(shown == store.reading?.total && shown < fast)
        #expect(hit.row == second && hit.total == fast && abs(hit.gain - (shown - fast)) < 0.001)
    }

    @Test("A sum that is only done again is not lost, and what the player takes back is")
    func shownXP() async throws {
        let device = Device(), store = try await started(device)
        let press = try block(store, 0).id, fly = try block(store, 1).id
        func total() throws -> Double { try #require(store.reading?.total) }
        func shown() throws -> Double { try #require(store.workout?.shownXP) }

        store.log(.repetitions(8))
        store.change { $0.bringForward(fly) }
        store.log(.repetitions(8))
        // The first-time lift is left, so its sum arrives; gone back to, it waits again.
        store.change { $0.bringForward(press) }
        let withSum = try total()
        #expect(try shown() == withSum)
        store.change { $0.bringForward(fly) }
        #expect(try total() < withSum && shown() == withSum)
        store.undoLast(in: fly)
        #expect(try shown() == total() && total() < withSum)

        // A weight or a type changed on a set still to do takes nothing back; on a logged one it does.
        let logged = try row(store, 0, 0), toDo = try row(store, 0, 1), before = try shown()
        store.change { $0.setWeight(60, toDo) }
        #expect(try shown() == before)
        store.change { $0.setWeight(60, logged) }
        #expect(try shown() == total() && shown() < before)
        let lighter = try shown()
        store.change { $0.setKind("warmup", logged) }
        #expect(try shown() == total() && shown() < lighter)
        store.change { $0.removeSet(logged) }
        #expect(try shown() == 0)
    }

    @Test("A set of a finished exercise put right is paid once, as if it had been logged so, and the next set is still the next")
    func putRight() async throws {
        let device = Device(), store = try await started(device), other = Device(), plain = try await started(other)
        for (count, meant) in [(12, 6), (8, 8), (8, 8)] {
            store.log(.repetitions(count))
            plain.log(.repetitions(meant))
            device.now += 100
            other.now += 100
        }
        let first = try row(store, 0, 0), fly = try block(store, 1).id
        store.change { $0.bringForward(fly) }
        let next = store.workout?.current, strip = store.strip, rest = store.workout?.rest
        store.change { $0.bringForward(first.block) }
        // Only looked at: the strip and what is next are the workout's own.
        #expect(rest != nil && store.workout?.current == next && store.strip == strip)
        store.change { $0.correct(first) }
        #expect(store.strip.count == 30 && store.strip != strip)
        store.putRight(.repetitions(6))
        let paid = try #require(store.reading?.total), meant = try #require(plain.reading?.total)
        #expect(abs(paid - meant) < 0.001 && store.workout?.shownXP == paid)
        #expect(store.workout?.current == next && store.workout?.rest == rest && store.strip == strip && store.hit == nil)
        #expect(try block(store, 0).loggedCount == 3 && device.draft().body == store.workout)
    }

    @Test("A logged set taken out can be put back: paid once, with no hit and no rest, and never once the workout is over")
    func putBack() async throws {
        let device = Device(), store = try await started(device)
        for _ in 0..<2 {
            store.log(.repetitions(8))
            device.now += 200
        }
        let first = try row(store, 0, 0), before = try #require(store.workout), paid = before.shownXP
        store.removeSet(first)
        #expect(store.removed?.set.reference == first && store.removed?.until == device.now + 6)
        let without = try #require(store.workout)
        #expect(try without.shownXP < paid && without.setsDone == 1 && device.draft().body == without)
        store.putBackSet()
        store.putBackSet()
        let after = try #require(store.workout)
        #expect(after.blocks == before.blocks && after.rest == before.rest && abs(after.shownXP - paid) < 0.001)
        #expect(try store.removed == nil && store.hit == nil && store.announcements.isEmpty && device.draft().body == after)

        // One still to do is as easily added again.
        store.removeSet(try row(store, 0, 2))
        #expect(store.removed == nil)
        // What is finished is what was on the page.
        store.removeSet(first)
        await store.beginFinish()
        store.keepGoing()
        store.putBackSet()
        #expect(try store.removed == nil && block(store, 0).loggedCount == 1)
        // And an exercise that is no longer there takes the way back with it.
        let last = try row(store, 0, 0)
        store.removeSet(last)
        #expect(store.removed != nil)
        store.remove(block: last.block)
        #expect(store.removed == nil)
    }

    @Test("The way back from a set taken out goes by itself")
    func putBackInTime() async throws {
        let device = Device(), store = device.store(undoWait: .milliseconds(20))
        try await store.start(routineID: "push-a")
        let first = try #require(store.workout?.current)
        store.log(.repetitions(8))
        store.removeSet(first)
        #expect(store.removed != nil)
        for _ in 0..<400 where store.removed != nil { try await Task.sleep(for: .milliseconds(5)) }
        #expect(store.removed == nil)
    }

    @Test("DONE on a finished run's time put right changes that set, and neither logs another nor begins a rest")
    func distancePutRight() async throws {
        let device = Device(), store = try await started(device), first = try row(store, 3, 0)
        store.change { $0.bringForward(first.block) }
        for place in 0..<2 {
            let set = try row(store, 3, place)
            store.change { $0.setTime(95, set) }
            store.logDistance(set)
            device.now += 100
        }
        let done = try block(store, 3), next = store.workout?.current, rest = store.workout?.rest
        try #require(done.isFinished)
        store.change {
            $0.bringForward(first.block)
            $0.correct(first)
            $0.setTime(90, first)
        }
        store.logDistance(first)
        let now = try block(store, 3)
        #expect(now.rows.map(\.set.durationSeconds) == [90, 95] && now.rows.map(\.loggedAt) == done.rows.map(\.loggedAt))
        #expect(store.workout?.correcting == nil && store.workout?.current == next && store.workout?.rest == rest)
    }

    // MARK: - Whose it is

    @Test("Each player finds only their own, and again on coming back")
    func accounts() async throws {
        let device = Device(), store = try await started(device)
        store.log(.repetitions(8))
        let mine = try #require(store.workout), unsent = Self.unsent("u1")
        try device.files.write(unsent, scope: "one")
        store.load()
        #expect(store.unsent == [unsent])

        device.scope = "two"
        store.accountChanged()
        #expect(store.workout == nil && store.unsent == [] && store.reading == nil && store.strip == [] && !store.showsTrain)
        try await store.start(routineID: "push-a")
        #expect(store.workout != nil && store.workout?.id != mine.id)

        device.scope = "one"
        store.accountChanged()
        #expect(store.workout == mine && store.unsent == [unsent])
        store.log(.repetitions(8))
        device.scope = "two"
        #expect(try device.draft().body.blocks[0].loggedCount == 0)
    }

    // MARK: - Files this app must leave alone

    @Test("A draft of another sort, or of a newer app, is left as it is and START is refused", arguments: [
        #"{"schemaVersion":2,"kind":"run","body":{"metres":5}}"#, #"{"schemaVersion":2,"kind":"lift"}"#,
    ])
    func leftAlone(text: String) async throws {
        let device = Device(), url = try device.plant(Data(text.utf8)), store = device.store()
        #expect(store.workout == nil && store.problem == .fromANewerApp)
        await #expect(throws: LiveWorkoutStore.DraftProblem.fromANewerApp) { try await store.start(routineID: "push-a") }
        store.log(.repetitions(8))
        store.discard()
        #expect(store.workout == nil)
        #expect(try Data(contentsOf: url) == Data(text.utf8))
    }

    @Test("A damaged draft is put aside whole, and the next workout starts")
    func damaged() async throws {
        let device = Device(), half = Data(#"{"schemaVersion":1,"kind":"lift","revi"#.utf8)
        _ = try device.plant(half)
        let store = device.store()
        #expect(store.problem == .damagedAndKept && store.workout == nil)
        // Coming back to the app does not take the words away before they are read.
        store.load()
        #expect(store.problem == .damagedAndKept)
        try await store.start(routineID: "push-a")
        #expect(store.workout != nil && store.problem == nil)
        #expect(try device.draft().body == store.workout)
        #expect(try device.kept.contains { try Data(contentsOf: $0) == half })
    }

    @Test("A draft that cannot be read yet is not taken for none")
    func notReadableYet() async throws {
        let device = Device(), first = try await started(device)
        first.log(.repetitions(8))
        let url = try #require(device.kept.first { $0.lastPathComponent.hasPrefix("draft") }), bytes = try Data(contentsOf: url)
        // Before the first unlock the file is there and will not open.
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: url.path)
        #expect(throws: LiveWorkoutFiles.Problem.notReadableYet) { try device.files.readDraft(scope: "one") }
        let store = device.store()
        await #expect(throws: LiveWorkoutStore.DraftProblem.couldNotOpen) { try await store.start(routineID: "push-a") }
        #expect(store.workout == nil)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        #expect(try Data(contentsOf: url) == bytes)
        // START is what brings it back, and is not a second workout.
        try await store.start(routineID: "pull-b")
        #expect(store.workout == first.workout && store.problem == nil)
    }

    // MARK: - No signal

    @Test("With no signal the page and a routine opened before are still there", arguments: [Device.Server.noSignal, .broken])
    private func noSignal(server: Device.Server) async throws {
        let device = Device(), before = device.store()
        await before.refreshHome()
        await before.read(routineID: "push-a")
        device.server = server
        let store = device.store()
        #expect(store.home == Self.home)
        await store.refreshHome()
        #expect(store.home == Self.home && store.homeProblem != nil)
        try await store.start(routineID: "push-a")
        #expect(store.workout?.title == "Push A")
        #expect(try device.draft().body == store.workout)
        // One never opened here cannot be made up.
        store.discard()
        await #expect(throws: SkillsAPIError.self) { try await store.start(routineID: "legs") }
        #expect(store.workout == nil)
        device.scope = "two"
        store.accountChanged()
        #expect(store.home == nil)
        await #expect(throws: SkillsAPIError.self) { try await store.start(routineID: "push-a") }
    }

    @Test("Today's plan starts with no signal, with the day's own weights, and the finished workout names it")
    func aPlanStartsWithNoSignal() async throws {
        let device = Device(), before = device.store()
        await before.read(routineID: "push-a")
        let read = await before.read(.plan("plan-1"))
        #expect(read?.planID == "plan-1")
        device.server = .noSignal
        let store = device.store()
        try await store.start(.plan("plan-1"))
        #expect(store.workout?.planID == "plan-1")
        #expect(store.workout?.blocks.first?.rows.first?.set.weightKilograms == 85)
        #expect(try device.draft().body.planID == "plan-1")
        // The routine by itself is still as it is kept.
        store.discard()
        try await store.start(routineID: "push-a")
        #expect(store.workout?.planID == nil && store.workout?.blocks.first?.rows.first?.set.weightKilograms == 80)
    }

    @Test("On a weak signal START soon goes by what was kept, and waits longer only with nothing kept")
    func weakSignal() async throws {
        let device = Device(), store = device.store()
        await store.read(routineID: "push-a")
        let usual = try #require(device.waited)
        try await store.start(routineID: "push-a")
        #expect(device.waited == 5 && usual > 5)
        // With logging switched off nothing kept is gone by.
        await device.store(canLog: false).read(routineID: "push-a")
        #expect(device.waited == usual)
    }

    @Test("A routine deleted in Hevy, or lifting switched off, is not started from what was kept",
          arguments: [Device.Server.gone, .switchedOff])
    private func notStartedFromKept(server: Device.Server) async throws {
        let device = Device(), store = device.store()
        await store.read(routineID: "push-a")
        device.server = server
        await #expect(throws: (any Error).self) { try await store.start(routineID: "push-a") }
        #expect(store.workout == nil)
    }

    @Test("The ten routines opened last are kept, each once")
    func tenNewest() {
        let files = Device().files
        for index in 0..<11 { files.keep(start: Self.start("r\(index)"), scope: "one") }
        files.keep(start: Self.start("r1"), scope: "one")
        #expect(files.keptStart(routineID: "r0", scope: "one") == nil)
        #expect((1..<11).allSatisfy { files.keptStart(routineID: "r\($0)", scope: "one") != nil })
        files.keep(start: Self.start("r11"), scope: "one")
        #expect(files.keptStart(routineID: "r1", scope: "one") != nil && files.keptStart(routineID: "r2", scope: "one") == nil)
    }

    // MARK: - Ending

    @Test("Discard is the end of it")
    func discard() async throws {
        let device = Device(), store = try await started(device)
        store.log(.repetitions(8))
        store.discard()
        #expect(store.workout == nil && store.reading == nil && store.road == nil && store.strip == [])
        #expect(try device.files.readDraft(scope: "one") == nil)
        #expect(device.store().workout == nil)
    }

    @Test("A workout already going is never replaced, in this store or the next")
    func neverReplaced() async throws {
        let device = Device(), first = try await started(device)
        first.log(.repetitions(8))
        try await first.start(routineID: "pull-b")
        let next = device.store()
        try await next.start(routineID: "pull-b")
        #expect(next.workout == first.workout)
        #expect(try device.draft().body == first.workout)
    }

    // MARK: - Finished and not sent yet

    private static func unsent(_ id: String, at start: Date = six) -> UnsentWorkout {
        UnsentWorkout(id: id, body: Data(#"{ "id" : "as it was \#(id)" }"#.utf8), title: "Push A", startedAt: start,
                      endedAt: start.addingTimeInterval(3_000), setCount: 12, previewXP: 4_321.5)
    }

    @Test("Unsent workouts are a file each, byte for byte, the oldest first, and keep TRAIN's tab")
    func unsentFiles() throws {
        let device = Device(), files = device.files
        #expect(try files.unsent(scope: "one").workouts == [])
        var asked = Self.unsent("a", at: Self.six + 60)
        let older = Self.unsent("b")
        try files.write(asked, scope: "one")
        try files.write(older, scope: "one")
        #expect(try files.unsent(scope: "one").workouts == [older, asked])
        #expect(device.store().showsTrain)
        asked.question = AlreadyInLogPayload(error: .init(code: "already_in_log", message: "There."), workoutID: "w", title: "Push", startedAt: Self.six)
        try files.write(asked, scope: "one")
        try files.removeUnsent(id: "b", scope: "one")
        #expect(try files.unsent(scope: "one").workouts == [asked])
        #expect(try files.unsent(scope: "two").workouts == [])
        // One of a newer app is told of (`SaveWorkoutTests.unreadable`) and not touched.
        let newer = try #require(device.kept.first { $0.lastPathComponent.hasPrefix("unsent-") }).deletingLastPathComponent()
            .appendingPathComponent("unsent-new.json")
        try Data(#"{"schemaVersion":2}"#.utf8).write(to: newer)
        #expect(try files.unsent(scope: "one").workouts == [asked])
        #expect(FileManager.default.fileExists(atPath: newer.path))
    }

    @Test("None of it goes into a backup while it is in hand")
    func noBackup() async throws {
        let device = Device()
        _ = try await started(device)
        let folder = try #require(device.kept.first).deletingLastPathComponent()
        #expect(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        // The account's name is not the folder's.
        #expect(folder.lastPathComponent.count == 64)
        let other = device.folder.appendingPathExtension("other")
        try FileManager.default.restoreBackup(of: device.folder, to: other)
        #expect(try FileManager.default.subpathsOfDirectory(atPath: other.path).isEmpty)
    }

    // MARK: - Switched off

    @Test("With logging switched off nothing is read, written or changed, whatever is on the device")
    func switchedOff() async throws {
        let device = Device()
        _ = try await started(device)
        try device.files.write(Self.unsent("a"), scope: "one")
        func contents() throws -> [String: Data] {
            try Dictionary(uniqueKeysWithValues: device.kept.map { ($0.lastPathComponent, try Data(contentsOf: $0)) })
        }
        let before = try contents(), store = device.store(canLog: false)
        #expect(store.workout == nil && store.unsent == [] && store.home == nil && !store.showsTrain)
        await store.refreshHome()
        await #expect(throws: (any Error).self) { try await store.start(routineID: "push-a") }
        // One that is there all the same cannot be changed, finished or thrown away.
        let going = LiveWorkout(Self.start("push-a"), id: UUID(), at: device.now)
        store.adopt(home: Self.home, routine: nil, workout: going, problem: nil)
        store.log(.repetitions(8))
        store.change { $0.endRest(); $0.bringForward($0.blocks[1].id) }
        await store.beginFinish()
        #expect(await store.save() == nil)
        store.discard()
        store.load()
        #expect(store.workout == going && store.reading == nil && store.strip == [])
        #expect(try contents() == before)
    }
}

extension FileManager {
    /// What an iPhone filled from a backup of `folder` has: all that iOS was not told to leave out.
    func restoreBackup(of folder: URL, to other: URL) throws {
        try createDirectory(at: other, withIntermediateDirectories: true)
        for item in try contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isExcludedFromBackupKey, .isDirectoryKey]) {
            let values = try item.resourceValues(forKeys: [.isExcludedFromBackupKey, .isDirectoryKey])
            guard values.isExcludedFromBackup != true else { continue }
            let copy = other.appendingPathComponent(item.lastPathComponent)
            if values.isDirectory == true { try restoreBackup(of: item, to: copy) } else { try copyItem(at: item, to: copy) }
        }
    }
}
