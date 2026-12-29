import Foundation
import IronroadCore
import Testing

@testable import Ironroad

/// Rest ends once and in one voice, through the app's own store and panel. Only
/// the Lock Screen, the notice and the time the system gives are scripted.
@Suite("The end of rest")
@MainActor
struct RestEndAnnouncerTests {
    private static let six = PanelBench.six

    /// The first of `sets` logged at 18:00:00, so that rest ends at 18:02:30. The app is in front, its panel drawn.
    private func resting(sets: Int = 4, link: ScriptedBesideLink? = nil) async throws -> (PanelBench, PanelBench.App) {
        let bench = try PanelBench()
        try bench.plant(sets: sets) { try $0.log(.repetitions(8), at: Self.six) }
        return (bench, await bench.openInFront(link: link))
    }

    private func row(_ app: PanelBench.App) throws -> UUID { try #require(app.store.workout?.current?.row) }

    @Test("A press moves the notice to the new rest's end, more rest moves it on, and the last set leaves none")
    func presses() async throws {
        let (bench, app) = try await resting(sets: 3)
        app.store.isAway = true
        #expect(bench.notice.shown?.endsAt == Self.six + 150)
        bench.now += 60
        await app.host.press(.logSet(rowID: try row(app), repetitions: 8))
        #expect(bench.notice.shown == .init(endsAt: Self.six + 210, title: "Rest is over", body: "Press\nSet 3 of 3"))
        await app.host.press(.addRest(seconds: 15))
        #expect(bench.notice.shown?.endsAt == Self.six + 225)
        bench.now += 60
        await app.host.press(.logSet(rowID: try row(app), repetitions: 8))
        #expect(bench.notice.shown == nil && !bench.awake.isHeld && bench.panels.alerts.isEmpty)
    }

    @Test("With twenty seconds left the panel says it, and the notice does not")
    func byThePanel() async throws {
        let (bench, app) = try await resting()
        bench.now += 130
        app.store.isAway = true
        #expect(bench.notice.shown == nil && bench.awake.isHeld)
        bench.restEnds(at: Self.six + 150)
        await bench.until { !bench.awake.isHeld }
        #expect(bench.panels.alerts == [.init(title: "Rest is over", body: "Press\nSet 2 of 4")])
        #expect(bench.notice.sets == 0 && !bench.awake.isHeld && bench.panels.lift?.rest?.phase == .over)
    }

    @Test("Called back early by the system, the app hands it to the notice before it sleeps")
    func calledBack() async throws {
        let (bench, app) = try await resting()
        bench.now += 130
        app.store.isAway = true
        bench.now += 10
        bench.awake.expire()
        #expect(bench.notice.shown?.endsAt == Self.six + 150 && bench.notice.sets == 1)
        bench.restEnds(at: Self.six + 150)
        await bench.rest()
        #expect(bench.panels.alerts.isEmpty && bench.notice.sets == 1)
    }

    @Test("Come back to, undone, saved or discarded, nothing is said at all", arguments: ["back", "undo", "save", "discard"], [60.0, 130])
    func takenBack(by way: String, after seconds: Double) async throws {
        let (bench, app) = try await resting(), block = try #require(app.store.workout?.blocks[0].id)
        bench.mayCall = true
        bench.now += seconds
        app.store.isAway = true
        #expect((bench.notice.shown != nil) == (seconds == 60) && bench.awake.isHeld == (seconds == 130))
        switch way {
        case "back": app.store.isAway = false
        case "undo": app.store.undoLast(in: block)
        case "save":
            await app.store.beginFinish()
            _ = await app.store.save()
        default: app.store.discard()
        }
        bench.restEnds(at: Self.six + 150)
        await bench.rest()
        #expect(bench.notice.shown == nil && bench.panels.alerts.isEmpty && !bench.awake.isHeld)
        #expect(bench.panels.all.isEmpty == (way == "save" || way == "discard"))
    }

    @Test("A Watch heard just before the end taps alone. Lost after that, or never heard, it leaves the end to the iPhone", arguments: ["heard", "lost", "silent"])
    func besideAWatch(_ way: String) async throws {
        let link = ScriptedBesideLink(.helping), (bench, app) = try await resting(link: link)
        link.say(140, at: bench.now)
        app.store.isAway = true
        await bench.rest()
        // That it helps now does not say that it will at the end, and by then the app may be asleep.
        #expect(bench.notice.shown?.endsAt == Self.six + 150)
        bench.now += 141
        if way != "silent" {
            link.say(118, at: bench.now)
            await bench.until { bench.notice.shown == nil }
            #expect(bench.notice.shown == nil && !bench.awake.isHeld)
        }
        if way == "lost" {
            link.state = .lost
            await bench.until { bench.awake.isHeld }
        }
        bench.restEnds(at: Self.six + 150)
        await bench.until { !bench.awake.isHeld }
        await bench.rest()
        #expect(bench.panels.alerts.count == (way == "lost" ? 1 : 0))
        #expect((bench.notice.shown != nil) == (way == "silent"))
    }

    @Test("A panel swiped away while the app waited leaves it to the notice")
    func swipedAwayMeanwhile() async throws {
        let (bench, app) = try await resting()
        bench.now += 130
        app.store.isAway = true
        bench.panels.swipeAway()
        bench.restEnds(at: Self.six + 150)
        await bench.until { bench.notice.shown != nil }
        #expect(bench.notice.sets == 1 && bench.panels.alerts.isEmpty)
    }
}
