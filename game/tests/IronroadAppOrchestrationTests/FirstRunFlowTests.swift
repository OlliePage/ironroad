import Testing
@testable import IronroadAppOrchestration

@Suite("First-run flow")
struct FirstRunFlowTests {
    /// A friend who has just been let in, with everything on offer.
    private static let everything = FirstRunFacts(
        isConnected: true, offersSignIn: true, needsName: true, needsWeight: true, offersHevy: true,
        liftsCount: true, alertsUndecided: true, hasSession: true)

    private func walk(from step: FirstRunStep = .gate, tourOnly: Bool = false,
                      _ facts: FirstRunFacts) -> [FirstRunStep] {
        var flow = FirstRunFlow(startingAt: step, isTourOnly: tourOnly)
        var seen = [flow.step]
        for _ in 0..<20 {
            let before = flow
            flow.next(facts)
            if flow.isFinished || flow == before { break }
            seen.append(flow.step)
        }
        return seen
    }

    @Test("Signing in takes a friend through every screen in the approved order")
    func fullPath() {
        var signedOut = Self.everything
        signedOut.isConnected = false
        #expect(walk(signedOut) == [.gate, .levelUp, .loot, .rest, .signIn])
        #expect(walk(from: .signIn, Self.everything)
            == [.signIn, .name, .weight, .hevy, .health, .alerts, .firstSession])
    }

    @Test("Somebody back on a device that knows nothing of them is asked for Apple's permissions, and nothing the server knows")
    func returning() {
        func walk(_ facts: FirstRunFacts) -> [FirstRunStep] {
            var flow = FirstRunFlow(startingAt: .health, isReturning: true), seen: [FirstRunStep] = []
            while !flow.isFinished, seen.count < 5 {
                seen.append(flow.step)
                flow.next(facts)
            }
            #expect(flow.ending == .game)
            return seen
        }
        var facts = Self.everything
        #expect(walk(facts) == [.health, .alerts])
        // Before their results have come, alerts are asked about all the same.
        (facts.liftsCount, facts.hasSession) = (false, false)
        #expect(walk(facts) == [.health, .alerts])
        facts.alertsUndecided = false
        #expect(walk(facts) == [.health])
    }

    @Test("Nobody passes sign-in or the waiting screen without their own keys", arguments: [FirstRunStep.signIn, .waiting])
    func signInHolds(step: FirstRunStep) {
        var flow = FirstRunFlow(startingAt: step)
        flow.next(FirstRunFacts(offersSignIn: true))
        #expect(flow.step == step)
        #expect(!flow.isFinished)
    }

    @Test("Being let in opens the name screen from the waiting one")
    func letIn() {
        var flow = FirstRunFlow(startingAt: .signIn)
        flow.wait()
        #expect(flow.step == .waiting)
        flow.next(Self.everything)
        #expect(flow.step == .name)
    }

    @Test("A name is asked for once: whoever puts it off goes on, and whoever has one is not asked")
    func nameOnce() {
        #expect(walk(from: .name, Self.everything).prefix(2) == [.name, .weight])
        var named = Self.everything
        named.needsName = false
        #expect(walk(from: .signIn, named).prefix(2) == [.signIn, .weight])
    }

    @Test("Asking again and still not being let in ends at the account page")
    func stillWaiting() {
        var flow = FirstRunFlow(startingAt: .signIn)
        flow.wait()
        #expect(!flow.isFinished)
        flow.wait()
        #expect(flow.ending == .connection)
    }

    @Test("Only the sign-in help page can open App Review", arguments: FirstRunStep.allCases)
    func review(step: FirstRunStep) {
        var flow = FirstRunFlow(startingAt: step)
        flow.openReview()
        #expect(flow.ending == (step == .signIn ? .review : nil))
    }

    @Test("Only somebody signing in can leave for Connection", arguments: FirstRunStep.allCases)
    func leavesForConnection(step: FirstRunStep) {
        var flow = FirstRunFlow(startingAt: step)
        flow.leaveForConnection()
        #expect(flow.ending == (step == .signIn || step == .waiting ? .connection : nil))
    }

    @Test("With no sign-in on offer the run ends after showing the game")
    func signInClosed() {
        #expect(walk(FirstRunFacts()) == FirstRunStep.tour)
    }

    @Test("Hevy is never offered while it is held, nor alerts that could say nothing")
    func hevyHeld() {
        var held = Self.everything
        held.offersHevy = false
        held.liftsCount = false
        held.hasSession = false
        #expect(walk(from: .weight, held) == [.weight, .health, .firstSession])
    }

    @Test("Asked about by themselves, after the first session, alerts are the only screen")
    func alertsAlone() {
        var flow = FirstRunFlow(startingAt: .alerts, isReturning: true)
        flow.next(Self.everything)
        #expect(flow.ending == .game)
    }

    @Test("Without Hevy Pro the player goes on to Apple Health, and can change their mind")
    func noPro() {
        var flow = FirstRunFlow(startingAt: .hevy)
        flow.lacksHevyPro()
        #expect(flow.step == .noHevyPro)
        flow.returnToHevy()
        #expect(flow.step == .hevy)
        flow.lacksHevyPro()
        flow.next(Self.everything)
        #expect(flow.step == .health)
    }

    @Test("A refused key leads back to the key box, or to the way on without Hevy")
    func refusedKey() {
        var flow = FirstRunFlow(startingAt: .hevy)
        flow.refuseHevyKey()
        #expect(flow.step == .hevyRefused)
        flow.next(Self.everything)
        #expect(flow.step == .hevy)
        flow.refuseHevyKey()
        flow.lacksHevyPro()
        #expect(flow.step == .noHevyPro)
    }

    @Test("The side turnings do nothing from any other screen", arguments: FirstRunStep.allCases)
    func sideTurnings(step: FirstRunStep) {
        var flow = FirstRunFlow(startingAt: step)
        if step != .signIn { flow.wait() }
        if step != .hevy { flow.refuseHevyKey() }
        if step != .hevy, step != .hevyRefused { flow.lacksHevyPro() }
        if step != .noHevyPro { flow.returnToHevy() }
        #expect(flow.step == step)
    }

    @Test("A known weight and decided alerts are each passed over")
    func passedOver() {
        var facts = Self.everything
        facts.needsName = false
        facts.needsWeight = false
        #expect(walk(from: .signIn, facts) == [.signIn, .hevy, .health, .alerts, .firstSession])
        facts.alertsUndecided = false
        #expect(walk(from: .health, facts) == [.health, .firstSession])
    }

    @Test("The closing page comes to everybody new, with a first session or without, and the game comes after it", arguments: [true, false])
    func closingPage(hasSession: Bool) {
        var facts = Self.everything
        (facts.liftsCount, facts.hasSession) = (hasSession, hasSession)
        let expected: [FirstRunStep] = hasSession ? [.health, .alerts, .firstSession] : [.health, .firstSession]
        #expect(walk(from: .health, facts) == expected)
        var flow = FirstRunFlow(startingAt: .firstSession)
        flow.next(facts)
        #expect(flow.ending == .game)
    }

    @Test("Settings plays the four screens that show the game and stops, connected or not", arguments: [true, false])
    func replay(connected: Bool) {
        var facts = Self.everything
        facts.isConnected = connected
        #expect(walk(tourOnly: true, facts) == FirstRunStep.tour)
    }

    @Test("A fresh, unconnected install sees it only while it is switched on")
    func freshInstall() {
        #expect(FirstRunLaunchPolicy.shouldPresent(completedVersion: 0, isConnected: false, arguments: ["Ironroad"], isOpen: true) == .present)
        #expect(FirstRunLaunchPolicy.shouldPresent(completedVersion: 0, isConnected: false, arguments: ["Ironroad"], isOpen: false) == .skip)
    }

    @Test("It is switched on")
    func switchedOn() {
        #expect(FirstRunLaunchPolicy.shouldPresent(completedVersion: 0, isConnected: false, arguments: ["Ironroad"]) == .present)
    }

    @Test("An install already connected when this version arrives is never interrupted", arguments: [true, false])
    func upgradingInstall(isOpen: Bool) {
        #expect(FirstRunLaunchPolicy.shouldPresent(completedVersion: 0, isConnected: true, arguments: ["Ironroad"], isOpen: isOpen) == .markCompletedAndSkip)
    }

    @Test("Somebody new on a device that was played on before sees it, though they are signed in")
    func anotherPlayer() {
        func decision(_ isOpen: Bool, _ arguments: [String] = ["Ironroad"]) -> FirstRunLaunchPolicy.Decision {
            FirstRunLaunchPolicy.shouldPresent(completedVersion: FirstRunLaunchPolicy.owedToNewPlayer, isConnected: true,
                                               arguments: arguments, isOpen: isOpen)
        }
        #expect(decision(true) == .present)
        #expect(decision(false) == .markCompletedAndSkip)
        #expect(decision(true, ["Ironroad", "--ironroad-ui-smoke"]) == .skip)
    }

    @Test("A connection that cannot be read is not a new install, and nothing is recorded")
    func unreadableConnection() {
        #expect(FirstRunLaunchPolicy.shouldPresent(completedVersion: 0, isConnected: false, isUnreadable: true,
                                                   arguments: ["Ironroad"], isOpen: true) == .skip)
    }

    @Test("A completed welcome is not shown again on launch")
    func completed() {
        #expect(FirstRunLaunchPolicy.shouldPresent(completedVersion: 1, isConnected: false, arguments: ["Ironroad"], isOpen: true) == .skip)
    }

    @Test("Development and UI-test launches skip it", arguments: ["--ironroad-ui-smoke", "--ironroad-demo-skills", "--roadwarden-reduce-motion", "--pause-curtain-proof"])
    func developmentLaunch(argument: String) {
        #expect(FirstRunLaunchPolicy.shouldPresent(completedVersion: 0, isConnected: false, arguments: ["Ironroad", argument], isOpen: true) == .skip)
    }

    @Test("Its own UI test forces it, even beside other arguments")
    func forced() {
        #expect(FirstRunLaunchPolicy.shouldPresent(completedVersion: 1, isConnected: true, arguments: ["Ironroad", "--ironroad-ui-smoke", "--ironroad-first-run"]) == .present)
    }
}
