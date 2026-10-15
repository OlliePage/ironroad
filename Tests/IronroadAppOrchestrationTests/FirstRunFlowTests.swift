import Testing
@testable import IronroadAppOrchestration

@Suite("First-run flow")
struct FirstRunFlowTests {
    @Test("Connected with undecided alerts walks every step")
    func fullPath() {
        var flow = FirstRunFlow()
        var seen: [FirstRunStep] = [flow.step]
        for _ in 0..<4 { flow.advance(connected: true, alertsUndecided: true); seen.append(flow.step) }
        #expect(seen == [.welcome, .connect, .alerts, .health, .ready])
    }

    @Test("Leaving Connect unconnected skips Alerts and Health")
    func noCode() {
        var flow = FirstRunFlow(startingAt: .connect)
        flow.advance(connected: false, alertsUndecided: true)
        #expect(flow.step == .ready)
    }

    @Test("Alerts already decided are skipped")
    func alertsDecided() {
        var flow = FirstRunFlow(startingAt: .connect)
        flow.advance(connected: true, alertsUndecided: false)
        #expect(flow.step == .health)
    }

    @Test("Ready is the last step and stays put")
    func readyIsTerminal() {
        var flow = FirstRunFlow(startingAt: .ready)
        flow.advance(connected: true, alertsUndecided: true)
        #expect(flow.step == .ready)
        #expect(flow.pipIndex == 4)
    }

    @Test("A fresh, unconnected install sees the welcome")
    func freshInstall() {
        #expect(FirstRunLaunchPolicy.shouldPresent(completedVersion: 0, isConnected: false, arguments: ["Ironroad"]) == .present)
    }

    @Test("An install already connected when this version arrives is never interrupted")
    func upgradingInstall() {
        #expect(FirstRunLaunchPolicy.shouldPresent(completedVersion: 0, isConnected: true, arguments: ["Ironroad"]) == .markCompletedAndSkip)
    }

    @Test("A completed welcome is not shown again on launch")
    func completed() {
        #expect(FirstRunLaunchPolicy.shouldPresent(completedVersion: 1, isConnected: false, arguments: ["Ironroad"]) == .skip)
    }

    @Test("Development and UI-test launches skip it", arguments: ["--ironroad-ui-smoke", "--ironroad-demo-skills", "--roadwarden-reduce-motion", "--pause-curtain-proof"])
    func developmentLaunch(argument: String) {
        #expect(FirstRunLaunchPolicy.shouldPresent(completedVersion: 0, isConnected: false, arguments: ["Ironroad", argument]) == .skip)
    }

    @Test("Its own UI test forces it, even beside other arguments")
    func forced() {
        #expect(FirstRunLaunchPolicy.shouldPresent(completedVersion: 1, isConnected: true, arguments: ["Ironroad", "--ironroad-ui-smoke", "--ironroad-first-run"]) == .present)
    }
}
