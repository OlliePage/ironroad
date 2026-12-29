import Foundation
import IronroadCore
import Testing

@testable import IronroadAppOrchestration

/// What the Lock Screen says of a workout. Nothing may be there to update it
/// again, so what matters is that each state stays true.
@Suite("Lock Screen panel")
struct TrainPanelStateTests {
    private static let six = Date(timeIntervalSince1970: 1_798_394_400)

    private struct Lift {
        let id: String, kind: LiftEntryKind, sets: [LoggedSet]
        /// None on a lift never done before.
        var best: Double? = 100
        /// Its best one-rep max, by the server, which has eight at 80 kg as well.
        var record: Double?
    }

    private static func sets(_ count: Int, _ kilograms: Double? = 80, _ repetitions: Int? = 8, _ kind: String = "normal") -> [LoggedSet] {
        Array(repeating: LoggedSet(kind: kind, weightKilograms: kilograms, repetitions: repetitions), count: count)
    }

    private static let press = Lift(id: "press", kind: .weighted, sets: sets(1, 40, 8, "warmup") + sets(4))
    private static let hold = Lift(id: "hold", kind: .timed, sets: [LoggedSet(kind: "normal", durationSeconds: 60)])

    /// 150 s of rest after every set.
    private static func workout(_ lifts: [Lift] = [press, hold]) -> LiveWorkout {
        LiveWorkout(TrainStartPayload(
            schemaVersion: 1, routineID: "r", title: "Push A",
            exercises: lifts.map { .init(templateID: $0.id, title: $0.id, notes: nil, supersetID: nil, restSeconds: 150, targets: $0.sets) },
            figures: .init(player: TrainPlayerFigures(schemaVersion: 1, scoringVersion: 9, instant: six, bodyMassKilograms: 82, energyMultiplier: 1,
                                                      trainingMultiplier: nil, comebackMultiplier: nil, drinkMultiplier: nil, totalsBefore: []),
                           exercises: lifts.map { lift in
                .init(templateID: lift.id, title: lift.id, entryKind: lift.kind, shares: [.init(skill: "chest", share: 1)],
                      rollingBest: lift.best.map {
                          .init(exerciseID: lift.id, peak: $0, referenceValue: $0, lastObservation: six.addingTimeInterval(-86_400))
                      }, marks: lift.record.map {
                          TrainRecordMarks(standing: LiftRecordMarks(group: lift.id, sets: [.init(type: "normal", weightKilograms: $0, repetitions: 1),
                                                                                                   .init(type: "normal", weightKilograms: 80, repetitions: 8)]))
                      })
            }), lastXP: nil), id: UUID(), at: six)
    }

    private static func state(_ workout: LiveWorkout, at now: Date = six, hasScorer: Bool = true) -> TrainPanelState {
        let reading = hasScorer ? try? LiveWorkoutScorer(workout.figures)?.read(workout, at: now) : nil
        return .lift(workout, reading: reading, revision: 3, now: now) { "Picture-\($0)" }
    }

    private static func lift(_ state: TrainPanelState) -> TrainPanelState.Lift {
        guard case .lift(let lift) = state.body else { fatalError("It is a run's") }
        return lift
    }

    private static func lift(_ workout: LiveWorkout, at now: Date = six, hasScorer: Bool = true) -> TrainPanelState.Lift {
        lift(state(workout, at: now, hasScorer: hasScorer))
    }

    @Test("Before the first set there is a set and no clock")
    func beforeTheFirstSet() throws {
        let state = Self.state(Self.workout()), lift = Self.lift(state), next = try #require(lift.next)
        #expect(lift.rest == nil && lift.answer == nil && state.staleAt == nil && state.revision == 3)
        #expect(TrainPanelState.clock(lift.rest, isStale: false) == .none)
        #expect(next.name == "press" && next.setLabel == "Warm-up set" && next.count == nil && next.load == "40 kg" && next.repetitions == 8)
        #expect(next.action == .log && lift.picture == "Picture-press" && next.mostRepetitions == 30)
    }

    @Test("At zero it reads 0:00 whether or not anything has drawn it again")
    func restAtZeroStillReads() throws {
        var workout = Self.workout()
        try workout.log(.repetitions(8), at: Self.six)
        let end = Self.six + 150
        let begun = Self.state(workout), rest = Self.lift(begun).rest
        #expect(TrainPanelState.clock(rest, isStale: false) == .counting(Self.six...end))
        #expect(TrainPanelState.clock(rest, isStale: true) == .over && begun.staleAt == end)

        let ended = Self.state(workout, at: end), over = Self.lift(ended).rest
        #expect(TrainPanelState.clock(over, isStale: false) == .over && TrainPanelState.clock(over, isStale: true) == .over)
        #expect(ended.staleAt == nil && Self.lift(ended).next?.action == .log)
        // What the panel says of itself at that moment is what the app would.
        #expect(begun.restOver == ended && Self.state(Self.workout()).restOver == nil)
    }

    @Test("With the phone's clock put back the range still runs forwards")
    func clockPutBack() {
        let rest = TrainPanelState.Rest(startedAt: Self.six + 60, endsAt: Self.six, phase: .running)
        #expect(TrainPanelState.clock(rest, isStale: false) == .counting(Self.six...Self.six))
    }

    @Test("The last set, the hold after it, and then nothing more")
    func toTheEnd() throws {
        var workout = Self.workout()
        for index in 0..<4 { try workout.log(.repetitions(8), at: Self.six + Double(index) * 60) }
        let last = try #require(Self.lift(workout).next)
        #expect(last.setLabel == "Set 4 of 4" && last.count == "4/4" && last.load == "80 kg" && last.repetitions == 8)

        try workout.log(.repetitions(8), at: Self.six + 240)
        let hold = try #require(Self.lift(workout).next)
        #expect(hold.name == "hold" && hold.action == .open && hold.repetitions == nil && hold.load == "1:00" && hold.count == "1/1")

        try workout.log(.hold(seconds: 60), at: Self.six + 400)
        let done = Self.lift(workout)
        #expect(done.next == nil && done.rest == nil && (done.answer?.xp ?? 0) > 0 && done.picture == "Picture-hold")
    }

    @Test("During a hold it shows what comes after, with a rest that starts by itself")
    func aHoldGoingOn() throws {
        var workout = Self.workout([Self.hold, Self.press])
        workout.startHold(targetSeconds: 60, at: Self.six)
        let end = try #require(workout.hold?.endsAt), state = Self.state(workout, at: Self.six + 20), lift = Self.lift(state)
        #expect(lift.next?.name == "press" && lift.next?.rowID == workout.blocks[1].rows[0].id && lift.answer == nil)
        // It has its range before that begins: the system is late to draw a panel again, and sets a clock going by itself.
        #expect(TrainPanelState.clock(lift.rest, isStale: false) == .counting(end...end + 150) && state.staleAt == end + 150)
        // It is what the app says once the hold has logged itself.
        workout.settleHold(now: end + 40)
        let after = Self.lift(workout, at: end + 40)
        #expect(after.next == lift.next && TrainPanelState.clock(after.rest, isStale: false) == .counting(end...end + 150))
    }

    @Test("The workout's last hold stays itself: nothing is done until it is")
    func theLastHoldGoingOn() throws {
        var workout = Self.workout([Self.hold])
        workout.startHold(targetSeconds: 60, at: Self.six)
        let lift = Self.lift(workout, at: Self.six + 20)
        #expect(lift.next?.name == "hold" && lift.next?.action == .open && lift.rest == nil && lift.answer == nil)
    }

    @Test("A lift with no weight yet opens the app, and one that needs none does not")
    func loads() throws {
        let empty = try #require(Self.lift(Self.workout([Lift(id: "press", kind: .weighted, sets: Self.sets(1, nil))])).next)
        #expect(empty.action == .open && empty.load == nil && empty.repetitions == 8)
        for kind in [LiftEntryKind.bodyweight, .weightedBodyweight, .assisted] {
            let next = try #require(Self.lift(Self.workout([Lift(id: "dip", kind: kind, sets: Self.sets(1, nil))])).next)
            #expect(next.action == .log && next.load == nil && next.repetitions == 8, "\(kind)")
        }
        let body = try #require(Self.lift(Self.workout([Lift(id: "dip", kind: .bodyweight, sets: Self.sets(1, nil))])).next)
        #expect(body.mostRepetitions == 100)
        let added = try #require(Self.lift(Self.workout([Lift(id: "dip", kind: .weightedBodyweight, sets: Self.sets(1, 10))])).next)
        #expect(added.load == "+10 kg" && added.mostRepetitions == 30)
    }

    @Test("A lift done for the first time answers with its sum, once it is done")
    func firstTimeLift() throws {
        var workout = Self.workout([Lift(id: "fly", kind: .weighted, sets: Self.sets(2), best: nil), Self.press])
        try workout.log(.repetitions(8), at: Self.six)
        #expect(Self.lift(workout).answer == .init(xp: nil))
        try workout.log(.repetitions(8), at: Self.six + 60)
        #expect((Self.lift(workout, at: Self.six + 60).answer?.xp ?? 0) > 0)
    }

    @Test("A record names the lift where the app has its rosette")
    func aRecordNamesTheLift() throws {
        var workout = Self.workout([Lift(id: "press", kind: .weighted, sets: Self.sets(2), record: 101.34)])
        try workout.log(.repetitions(8), at: Self.six)
        #expect(Self.lift(workout).answer?.record == nil)
        try workout.log(.repetitions(9), at: Self.six + 200)
        let answer = try #require(Self.lift(workout, at: Self.six + 200).answer)
        #expect(answer.record == .init(name: "press", text: "Best one-rep max, 104 kg") && (answer.xp ?? 0) > 0)
        // It is there without the figures' scorer too, and at the end of the rest.
        #expect(Self.lift(workout, hasScorer: false).answer?.record == answer.record)
    }

    @Test("A panel begun by the build before still opens")
    func olderState() throws {
        let old = #"{"revision":4,"body":{"lift":{"_0":{"answer":{"xp":1747}}}}}"#
        #expect(try Self.lift(JSONDecoder().decode(TrainPanelState.self, from: Data(old.utf8))).answer == .init(xp: 1_747))
    }

    @Test("With figures this app cannot use the XP is waiting, and never nought")
    func noScorer() throws {
        var workout = Self.workout()
        try workout.log(.repetitions(8), at: Self.six)
        #expect(Self.lift(workout, hasScorer: false).answer == .init(xp: nil))
        #expect((Self.lift(workout).answer?.xp ?? 0) > 0)
    }

    @Test("The longest there can be is within the system's limit, and comes back the same")
    func fits() throws {
        let state = TrainPanelState(revision: 9_999, body: .lift(.init(
            next: .init(rowID: UUID(), name: String(repeating: "🏋", count: 100), setLabel: "Set 50 of 50", count: "50/50", load: "+1000 kg", repetitions: 1_000,
                        mostRepetitions: 100, action: .log),
            rest: .init(startedAt: Self.six + 0.123, endsAt: Self.six + 150.456, phase: .running), answer: .init(
                xp: 1_000_000, record: .init(name: String(repeating: "🏋", count: 100), text: "More than you weigh, 1,000.25 kg")),
            picture: String(repeating: "P", count: 60))))
        let data = try JSONEncoder().encode(state)
        #expect(data.count <= 2_048)
        #expect(try JSONDecoder().decode(TrainPanelState.self, from: data) == state)
    }
}
