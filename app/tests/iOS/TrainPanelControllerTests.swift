import Foundation
import IronroadCore
import Testing

@testable import Ironroad

/// One panel for one workout. The Lock Screen is scripted: what the system does
/// with a real one is for a real iPhone to show.
@Suite("Lock Screen panel's keeper")
@MainActor
struct TrainPanelControllerTests {
    @MainActor private final class Phone {
        let panels = ScriptedPanels(), defaults = UserDefaults(suiteName: "keeper-\(UUID().uuidString)")!
        var now = PanelBench.six
        lazy var keeper = make()

        /// The app closed and opened again.
        func reopen() { keeper = make() }
        private func make() -> TrainPanelController { .init(panels: panels, defaults: defaults, now: { self.now }) }

        func show(_ workout: UUID?, revision: Int = 1, xp: Int? = nil, part: Bool = true, inFront: Bool = true) async {
            await keeper.synchronise(workout.map { ($0, PanelBench.six, TrainPanelControllerTests.state(revision, xp: xp)) },
                                     partIsOn: part, appIsActive: inFront)
        }
    }

    nonisolated private static func state(_ revision: Int, xp: Int? = nil, rest: TrainPanelState.Rest? = nil) -> TrainPanelState {
        .init(revision: revision, body: .lift(.init(next: nil, rest: rest, answer: .init(xp: xp), picture: nil)))
    }

    private let mine = UUID(), another = UUID()

    @Test("START begins one, and only what has changed is drawn again")
    func startsOne() async {
        let phone = Phone()
        await phone.show(mine)
        #expect(phone.panels.all.map(\.workoutID) == [mine] && phone.keeper.isShown)
        await phone.show(mine, revision: 2)
        await phone.show(mine, revision: 2)
        #expect(phone.panels.starts == 1 && phone.panels.updates == 1)
        // The figures may come in with nothing written.
        await phone.show(mine, revision: 2, xp: 500)
        #expect(phone.panels.updates == 2)
    }

    @Test("One that comes late does not take a newer one's place")
    func late() async {
        let phone = Phone()
        await phone.show(mine)
        await phone.show(mine, revision: 7)
        await phone.show(mine, revision: 6)
        #expect(phone.panels.all.first?.state.revision == 7)
    }

    @Test("Asked for many times at once, there is still one")
    func atOnce() async {
        let phone = Phone(), mine = mine
        await withTaskGroup(of: Void.self) { group in
            for revision in 1...5 { group.addTask { await phone.show(mine, revision: revision) } }
        }
        #expect(phone.panels.starts == 1 && phone.panels.all.first?.state.revision == 5)
    }

    @Test("With the app away none is begun, and one that is there is kept up to date")
    func away() async {
        let phone = Phone()
        await phone.show(mine, inFront: false)
        #expect(phone.panels.starts == 0)
        await phone.show(mine)
        await phone.show(mine, revision: 2, inFront: false)
        #expect(phone.panels.all.first?.state.revision == 2)
    }

    @Test("Its workout gone, or another begun, it goes too")
    func ends() async {
        let phone = Phone()
        await phone.show(mine)
        await phone.show(nil)
        #expect(phone.panels.all.isEmpty && !phone.keeper.isShown)
        // Kept going after Finish: it was not the player who took it away.
        await phone.show(mine, revision: 2)
        #expect(phone.panels.all.count == 1)
        await phone.show(another)
        #expect(phone.panels.all.map(\.workoutID) == [another])
        await phone.show(mine, inFront: false)
        #expect(phone.panels.all.isEmpty)
    }

    @Test("What a closed app left behind is put right as it opens")
    func leftBehind() async {
        let phone = Phone()
        phone.panels.add(another, Self.state(4))
        await phone.show(nil)
        #expect(phone.panels.all.isEmpty)
        for _ in 0..<2 { phone.panels.add(mine, Self.state(4)) }
        phone.panels.add(another, Self.state(4))
        await phone.show(mine, revision: 5, inFront: false)
        #expect(phone.panels.all.map(\.workoutID) == [mine] && phone.panels.all.first?.state.revision == 5 && phone.panels.starts == 0)
    }

    @Test("Swiped away it stays away for that workout, and the next has one")
    func swipedAway() async {
        let phone = Phone()
        await phone.show(mine)
        phone.panels.swipeAway()
        phone.now += 8 * 3_600 - 60
        phone.reopen()
        await phone.show(mine, revision: 2)
        #expect(phone.panels.all.isEmpty && !phone.keeper.isShown)
        await phone.show(another)
        #expect(phone.panels.all.map(\.workoutID) == [another])
    }

    @Test("Closed by the system after eight hours, it is begun again when the app comes forward")
    func closedBySystem() async {
        let phone = Phone()
        await phone.show(mine)
        phone.panels.closedBySystem()
        phone.now += 8 * 3_600
        await phone.show(mine, inFront: false)
        #expect(phone.panels.starts == 1)
        await phone.show(mine)
        #expect(phone.panels.starts == 2 && phone.panels.all.count == 1)
    }

    @Test("Switched off in Settings, on the server or by the system, it goes and none is begun", arguments: ["switch", "part", "system"])
    func switchedOff(by way: String) async {
        let phone = Phone()
        await phone.show(mine)
        func set(_ isOn: Bool) {
            if way == "switch" { phone.defaults.set(isOn, forKey: TrainPanelController.preferenceKey) }
            if way == "system" { phone.panels.isAllowed = isOn }
        }
        set(false)
        for _ in 0..<2 { await phone.show(mine, part: way != "part") }
        #expect(phone.panels.all.isEmpty && phone.panels.starts == 1)
        set(true)
        await phone.show(mine)
        #expect(phone.panels.all.count == 1)
    }

    @Test("Switched off and on, one that was swiped away is back")
    func backByTheSwitch() async {
        let phone = Phone()
        await phone.show(mine)
        phone.panels.swipeAway()
        phone.defaults.set(false, forKey: TrainPanelController.preferenceKey)
        await phone.show(mine)
        phone.defaults.set(true, forKey: TrainPanelController.preferenceKey)
        await phone.show(mine)
        #expect(phone.panels.all.count == 1)
    }

    @Test("Refused by the system, it is not tried again until the player has been away and back")
    func refused() async {
        let phone = Phone()
        phone.panels.refuses = true
        for revision in 1...3 { await phone.show(mine, revision: revision) }
        #expect(phone.panels.starts == 1 && !phone.keeper.isShown)
        phone.panels.refuses = false
        await phone.show(mine, revision: 3, inFront: false)
        await phone.show(mine, revision: 3)
        #expect(phone.panels.starts == 2 && phone.panels.all.count == 1)
    }

    @Test("The end of rest is said on the panel that is there, and by somebody else when it is not")
    func restIsOver() async {
        let phone = Phone(), alert = TrainPanelAlert(title: "Rest is over", body: "Press\nSet 2 of 4")
        let rest = TrainPanelState.Rest(startedAt: PanelBench.six, endsAt: PanelBench.six + 150, phase: .running)
        #expect(await !phone.keeper.restIsOver(alert))
        let resting = Self.state(1, rest: rest)
        await phone.keeper.synchronise((mine, PanelBench.six, resting), partIsOn: true, appIsActive: true)
        #expect(await phone.keeper.restIsOver(alert))
        #expect(phone.panels.alerts == [alert] && phone.panels.lift?.rest?.phase == .over)
        phone.panels.swipeAway()
        #expect(await !phone.keeper.restIsOver(alert))
        #expect(phone.panels.alerts.count == 1)
    }
}
