import Foundation
import Testing

@testable import IronroadCore

/// When a run's panel is drawn again and lights the screen, and what it still says once the app has gone.
@Suite("A run's panel")
struct RunPanelPacingTests {
    private static let six = Date(timeIntervalSince1970: 1_798_394_400)

    private static func run(distance: String? = "4.18", pausedAt: Date? = nil, beats: String? = "159", ghost: TrainPanelState.Run.Ghost? = ahead,
                            marks: Int = 2) -> TrainPanelState.Run {
        .init(distance: distance, countsFrom: six - 1_238, pausedAt: pausedAt, beats: beats, pace: distance == nil ? nil : "4:55", ghost: ghost,
              strip: distance == nil ? nil : .init(xp: "25,377 XP", next: "62 in 820 m", progress: 0.6967, ghost: ghost == nil ? nil : 0.6943,
                                                   marks: (0..<marks).map { .init(skill: Skill.allCases[$0], at: 0.1234, isReached: true) }, hasFlag: true),
              writtenAt: six)
    }
    private static let ahead = TrainPanelState.Run.Ghost(name: "Last time", gap: "+1 m", isInFront: true)

    @Test("Once every five seconds, and at once when something turns")
    func updates() {
        var pacing = RunPanelPacing()
        func isDrawn(_ moment: RunPanelPacing.Moment, _ second: Double) -> Bool {
            pacing.next(moment, run: Self.run(), now: Self.six + second, appIsActive: false).update
        }
        #expect([0, 3, 5, 9].map { isDrawn(.tick, $0) } == [true, false, true, false])
        #expect(isDrawn(.turned, 9.5) && !isDrawn(.tick, 10) && isDrawn(.tick, 14.5))
        // The phone's clock put back an hour.
        #expect(isDrawn(.tick, -3_600))
    }

    @Test("While paused nothing is written again, because nothing on it goes out of date")
    func paused() {
        var pacing = RunPanelPacing()
        let paused = Self.run(pausedAt: Self.six, ghost: nil)
        #expect(pacing.next(.turned, run: paused, now: Self.six, appIsActive: false).update)
        #expect(!pacing.next(.tick, run: paused, now: Self.six + 600, appIsActive: false).update)
        #expect(TrainPanelState(revision: 1, body: .run(paused)).staleAt == nil)
    }

    @Test("Going past your ghost lights the locked screen, and so does being passed, once in twenty seconds at most")
    func overtakes() {
        var pacing = RunPanelPacing()
        func alert(_ second: Double, _ moment: RunPanelPacing.Moment = .tookTheLead, inFront: Bool = false,
                   ghost: TrainPanelState.Run.Ghost? = RunPanelPacingTests.ahead) -> TrainPanelAlert? {
            let next = pacing.next(moment, run: Self.run(ghost: ghost), now: Self.six + second, appIsActive: inFront)
            #expect(next.update)
            return next.alert
        }
        #expect(alert(0, inFront: true) == nil && alert(1, ghost: nil) == nil)
        let first = alert(2)
        #expect(first == .init(title: "You are past it", body: "Last time +1 m", obeysSoundSwitch: true))
        #expect(alert(15) == nil && alert(23) == first)
        #expect(alert(50, .lostTheLead) == .init(title: "Your ghost is past you", body: "Last time +1 m", obeysSoundSwitch: true))
    }

    @Test("With the app gone, what passes is hidden and what holds is kept")
    func stale() {
        let run = Self.run(), state = TrainPanelState(revision: 1, body: .run(run)), old = run.shown(isStale: true)
        #expect(state.staleAt == Self.six + 120)
        #expect(run.shown(isStale: false) == run && !run.asksToOpen(isStale: false))
        #expect(old.distance == "4.18" && old.figures == [.time] && old.strip?.xp == "25,377 XP" && old.strip?.next == nil && old.strip?.ghost == nil)
        #expect(run.asksToOpen(isStale: true))
    }

    @Test("A clock alone stays true, and asks for nobody")
    func clockAlone() {
        let alone = Self.run(distance: nil, beats: nil, ghost: nil), heart = Self.run(distance: nil, ghost: nil)
        #expect(TrainPanelState(revision: 1, body: .run(alone)).staleAt == nil && alone.figures.isEmpty)
        #expect(heart.figures == [.heart("159")] && TrainPanelState(revision: 1, body: .run(heart)).staleAt == Self.six + 120)
        #expect(heart.shown(isStale: true).figures.isEmpty && !heart.asksToOpen(isStale: true) && !alone.asksToOpen(isStale: true))
    }

    @Test("Heart, pace and gap in that order, with the time in the place of one that is not known")
    func figures() {
        #expect(Self.run().figures == [.heart("159"), .pace("4:55"), .gap(Self.ahead)])
        #expect(Self.run(ghost: nil).figures == [.heart("159"), .pace("4:55"), .time])
        #expect(Self.run(beats: nil).figures == [.pace("4:55"), .gap(Self.ahead), .time])
    }

    @Test("The most there can be is within the system's limit, and comes back the same")
    func fits() throws {
        let long = TrainPanelState.Run.Ghost(name: String(repeating: "🏃", count: 60), gap: "+42,195 m", isInFront: true)
        let state = TrainPanelState(revision: 99_999, body: .run(Self.run(ghost: long, marks: 10)))
        let data = try JSONEncoder().encode(state)
        #expect(data.count <= 2_048, "\(data.count)")
        #expect(try JSONDecoder().decode(TrainPanelState.self, from: data) == state)
    }
}
