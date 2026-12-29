import Foundation
import IronroadCore
import Testing

@testable import Ironroad

/// A run joined to its panel on the Lock Screen.
@Suite("A run's panel and its keeper")
@MainActor
struct TrainPanelRunHostTests {
    /// Ahead of a ghost by `gap` metres after ten minutes.
    @MainActor private final class Run: PanelledRun {
        var body: RunBody?, metres = 2_000.0, revision = 1, isKnown = true
        var moved: ((RunPanelPacing.Moment) -> Void)?

        init(isGoing: Bool = true) {
            guard isGoing else { return }
            body = RunBody(runID: UUID(), activity: .running, isIndoor: false, plannedMetres: nil, startedAt: PanelBench.six - 600, distanceSource: .gps)
            body?.race = RaceState(
                activity: .running, plannedMetres: nil,
                ghost: Ghost(kind: .lastTime, name: "Last time", raceSeconds: 1_800, distanceMetres: 6_000, headStartMetres: 0), levels: [.endurance: 61])
        }

        func reading(at now: Date) -> RunReading? {
            guard var body else { return nil }
            body.reach(metres, at: now)
            body.reachRace(at: now, ahead: [], reached: [(.endurance, 61)])
            return RunReading(body: body, now: now, signal: .good, heart: HeartRateReading(beats: 159, at: now), worth: nil)
        }
    }

    private func shown(_ bench: PanelBench) -> TrainPanelState.Run? {
        guard case .run(let run)? = bench.panels.all.first?.state.body else { return nil }
        return run
    }

    @Test("It begins with the run, is written every five seconds with the app away, and goes at Finish")
    func follows() async throws {
        let bench = try PanelBench(), run = Run(isGoing: false), app = bench.open(run: run)
        app.store.isAway = false
        await bench.rest()
        #expect(bench.panels.all.isEmpty)
        run.body = Run().body
        run.moved?(.turned)
        await bench.until { bench.panels.all.count == 1 }
        #expect(shown(bench)?.distance == "2.00" && bench.panels.all.first?.workoutID == run.body?.runID)

        app.store.isAway = true
        await bench.rest()
        let before = bench.panels.updates
        for second in 1...10 {
            bench.now = PanelBench.six + Double(second)
            run.metres = 2_000 + Double(second) * 3
            run.moved?(.tick)
            await bench.rest()
        }
        #expect(bench.panels.updates == before + 2 && shown(bench)?.distance == "2.03" && bench.panels.alerts.isEmpty)

        run.body?.finishPressedAt = bench.now
        run.moved?(.turned)
        await bench.until { bench.panels.all.isEmpty }
        #expect(bench.panels.all.isEmpty)
    }

    @Test("Going past the ghost lights the screen with the app away, and not in front of the player")
    func overtakes() async throws {
        let bench = try PanelBench(), run = Run(), app = bench.open(run: run)
        app.store.isAway = false
        await bench.until { bench.panels.all.count == 1 }
        run.metres = 2_020
        run.moved?(.tookTheLead)
        await bench.rest()
        #expect(bench.panels.alerts.isEmpty)
        app.store.isAway = true
        await bench.rest()
        run.moved?(.tookTheLead)
        await bench.until { !bench.panels.alerts.isEmpty }
        #expect(bench.panels.alerts == [.init(title: "You are past it", body: "Last time +20 m", obeysSoundSwitch: true)])

        // A Watch that is heard taps for it, so the panel only changes.
        app.host.watchIsHeard = { _ in true }
        bench.now += RunPanelPacing.secondsBetweenAlerts + 1
        run.metres = 2_400
        run.moved?(.tookTheLead)
        await bench.until { shown(bench)?.distance == "2.40" }
        #expect(shown(bench)?.distance == "2.40" && bench.panels.alerts.count == 1)
    }

    @Test("A panel whose run has not been looked for yet is left alone")
    func notLookedYet() async throws {
        let bench = try PanelBench(), run = Run(isGoing: false)
        run.isKnown = false
        let left = Run()
        bench.panels.add(try #require(left.body?.runID), .run(try #require(left.reading(at: bench.now)), revision: 1))
        let app = bench.open(run: run)
        app.store.isAway = false
        await bench.rest()
        #expect(bench.panels.all.count == 1)
        // It is there after all, and its panel goes on.
        (run.body, run.isKnown, run.metres) = (left.body, true, 2_500)
        run.moved?(.turned)
        await bench.until { shown(bench)?.distance == "2.50" }
        #expect(bench.panels.all.count == 1 && bench.panels.starts == 0 && shown(bench)?.distance == "2.50")
        run.body = nil
        run.moved?(.turned)
        await bench.until { bench.panels.all.isEmpty }
        #expect(bench.panels.all.isEmpty)
    }
}
