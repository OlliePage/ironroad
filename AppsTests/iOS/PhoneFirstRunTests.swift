import Foundation
import IronroadCore
import SwiftUI
import Testing
@testable import Ironroad

@Suite("First run on the phone", .serialized)
@MainActor
struct PhoneFirstRunTests {
    private func withDefaults(_ body: (UserDefaults) -> Void) throws {
        let name = "FirstRunTests-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        body(defaults)
    }

    @Test("Switched off, nobody is shown it at launch")
    func closedAtLaunch() throws {
        try withDefaults { defaults in
            #expect(!PhoneFirstRunHost.opensOnLaunch(defaults: defaults, isConnected: false, arguments: ["Ironroad"], isOpen: false))
            #expect(defaults.integer(forKey: FirstRunLaunchPolicy.completedKey) == 0)
        }
    }

    @Test("A new install sees it until it has been finished")
    func openOnce() throws {
        try withDefaults { defaults in
            #expect(PhoneFirstRunHost.opensOnLaunch(defaults: defaults, isConnected: false, arguments: ["Ironroad"]))
            PhoneFirstRunHost.markCompleted(defaults)
            #expect(!PhoneFirstRunHost.opensOnLaunch(defaults: defaults, isConnected: false, arguments: ["Ironroad"], isOpen: true))
        }
    }

    @Test("Closed by iOS after signing in, it goes on at the next launch until it is over")
    func closedHalfWay() throws {
        try withDefaults { defaults in
            PhoneFirstRunHost.oweTheRest(defaults)
            #expect(PhoneFirstRunHost.opensOnLaunch(defaults: defaults, isConnected: true, isSignedIn: true, arguments: ["Ironroad"]))
            PhoneFirstRunHost.markCompleted(defaults)
            #expect(!PhoneFirstRunHost.opensOnLaunch(defaults: defaults, isConnected: true, isSignedIn: true, arguments: ["Ironroad"]))
        }
    }

    @Test("Whoever was sent to Connection to wait is asked their name and weight once they sign in there")
    func signsInFromConnection() throws {
        try withDefaults { defaults in
            PhoneFirstRunHost.oweOnceSignedIn(defaults)
            #expect(!PhoneFirstRunHost.opensOnLaunch(defaults: defaults, isConnected: false, arguments: ["Ironroad"]))
            #expect(!PhoneFirstRunHost.opensOnLaunch(defaults: defaults, isConnected: true, isUnreadable: true, arguments: ["Ironroad"]))
            #expect(PhoneFirstRunHost.opensOnLaunch(defaults: defaults, isConnected: true, isSignedIn: true, arguments: ["Ironroad"]))
            // With a setup code they are somebody who plays already.
            #expect(!PhoneFirstRunHost.opensOnLaunch(defaults: defaults, isConnected: true, arguments: ["Ironroad"]))
            #expect(defaults.integer(forKey: FirstRunLaunchPolicy.completedKey) == FirstRunLaunchPolicy.currentVersion)
        }
    }

    @Test("Someone already playing never sees it, even if they disconnect later")
    func alreadyPlaying() throws {
        try withDefaults { defaults in
            #expect(!PhoneFirstRunHost.opensOnLaunch(defaults: defaults, isConnected: true, arguments: ["Ironroad"], isOpen: true))
            #expect(!PhoneFirstRunHost.opensOnLaunch(defaults: defaults, isConnected: false, arguments: ["Ironroad"], isOpen: true))
        }
    }

    /// Stands in for the game. With a visitor due, it brings one the moment it is
    /// built, on a page that fills the screen.
    private struct Game: View {
        let record: Record
        let isVisitorDue: Bool
        @State private var isVisited = false

        var body: some View {
            Color.black
                .onAppear {
                    record.timesBuilt += 1
                    isVisited = isVisitorDue
                }
                .fullScreenCover(isPresented: $isVisited) { Color.brown }
        }
    }

    @MainActor
    private final class Record {
        var timesBuilt = 0
        var timesAsked = 0
        var hasPlayer: Bool
        init(hasPlayer: Bool) { self.hasPlayer = hasPlayer }
    }

    private func host(_ record: Record, on stage: FirstRunStage, isVisitorDue: Bool) throws -> WorkoutViewHost {
        try WorkoutViewHost(Game(record: record, isVisitorDue: isVisitorDue).modifier(FirstRunGame(stage: stage, opensOnLaunch: {
            record.timesAsked += 1
            return !record.hasPlayer
        })))
    }

    private static let nothing = FirstRunServices(
        facts: { FirstRunFacts() }, waitingWords: { nil }, signIn: { .cancelled },
        suggestedName: { nil }, saveName: { _ in nil }, saveWeight: { _ in nil }, connectHevy: { _ in .refused }, copiedKey: { nil },
        turnOnHealth: { _ in }, turnOnAlerts: {}, session: { nil })

    @Test("Nothing of the game runs or comes up over a new install's welcome, not even once they are let in, and it is there at the end")
    func noGameBehind() async throws {
        let record = Record(hasPlayer: false), stage = FirstRunStage()
        let host = try host(record, on: stage, isVisitorDue: true)
        defer { host.close() }
        stage.open = (.firstRun, Self.nothing)
        try await Task.sleep(for: .milliseconds(300))
        record.hasPlayer = true
        stage.open = (.firstRun, Self.nothing)
        // Long enough for the visitor to have come, had there been a game to bring it.
        try await Task.sleep(for: .seconds(1))
        #expect(record.timesBuilt == 0)
        #expect(host.window.rootViewController?.presentedViewController == nil)

        stage.open = nil
        for _ in 0..<400 where host.window.rootViewController?.presentedViewController == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(record.timesBuilt == 1)
        #expect(record.timesAsked == 1)
        #expect(host.window.rootViewController?.presentedViewController != nil)
    }

    @Test("An app with a player opens on its game, and the welcome seen again from Settings leaves that game as it was")
    func gameStaysBehind() async throws {
        let record = Record(hasPlayer: true), stage = FirstRunStage()
        let host = try host(record, on: stage, isVisitorDue: false)
        defer { host.close() }
        for _ in 0..<400 where record.timesBuilt == 0 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(record.timesBuilt == 1)
        stage.open = (.tour, Self.nothing)
        try await Task.sleep(for: .milliseconds(300))
        stage.open = nil
        try await Task.sleep(for: .milliseconds(300))
        #expect(record.timesBuilt == 1)
        #expect(record.timesAsked == 1)
    }

    @Test("Somebody already waiting comes back to their words, not to the opening screens")
    func waitingComesBack() {
        #expect(PhoneFirstRunHost.start(waitingWords: nil) == .gate)
        #expect(PhoneFirstRunHost.start(waitingWords: ["amber", "otter"]) == .waiting)
    }

    @Test("A welcome that ended before the first session asks about alerts after it, once")
    func alertsOnce() throws {
        try withDefaults { defaults in
            #expect(!PhoneFirstRunHost.takeAlerts(defaults), "Somebody already playing never had a welcome")
            PhoneFirstRunHost.keepAlertsForLater(FirstRunFacts(isConnected: true, alertsUndecided: true), in: defaults)
            #expect(PhoneFirstRunHost.owesAlerts(defaults))
            #expect(PhoneFirstRunHost.takeAlerts(defaults))
            #expect(!PhoneFirstRunHost.takeAlerts(defaults))
            // The welcome asked, or iOS has an answer already.
            for facts in [FirstRunFacts(liftsCount: true, alertsUndecided: true, hasSession: true), FirstRunFacts(isConnected: true)] {
                PhoneFirstRunHost.keepAlertsForLater(facts, in: defaults)
                #expect(!PhoneFirstRunHost.owesAlerts(defaults))
            }
        }
    }

    @Test("A weight is asked for only when the server says it has none, never because it could not be asked")
    func weightNeeded() async {
        let fixture = MassModelFixture()
        defer { fixture.close() }
        #expect(!fixture.model.hasNoneRecorded)
        for error in [BodyMassClientError.transport, .unavailable, .unauthorised] {
            await fixture.api.failRead(error)
            await fixture.model.refresh()
            #expect(!fixture.model.hasNoneRecorded)
        }
        await fixture.api.failRead(.neverGiven)
        await fixture.model.refresh()
        #expect(fixture.model.hasNoneRecorded)
        await fixture.api.failRead(nil)
        await fixture.api.setReadState(massStateFixture(latestKg: 82.4))
        await fixture.model.refresh()
        #expect(!fixture.model.hasNoneRecorded)
    }

    @Test("Home tells a new player that their last session is being read, that Hevy is silent, or to train")
    func homeBeforeTheFirstSession() async {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let history = fixture.history(api: ControlledWorkoutRead(.init(workouts: [])))
        await history.refresh()
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        let answers = [
            (WorkoutSyncPayload(configured: true, connectedAt: day), HevyConnectionCopy.reading),
            (WorkoutSyncPayload(configured: true, connectedAt: day, failureCode: .sourceUnavailable), HevyConnectionCopy.silent),
            (WorkoutSyncPayload(configured: true, connectedAt: day, bootstrapCompletedAt: day), "TRAIN, THEN COME BACK"),
            (WorkoutSyncPayload(configured: false), "TRAIN, THEN COME BACK")
        ]
        for (answer, title) in answers {
            let sync = PhoneWorkoutSyncStatusViewModel(settings: fixture.settings, cache: .syncStatus(rootURL: fixture.directory),
                                                       request: { _, _ in answer })
            await sync.refresh()
            let home = PhoneHomeScreen(viewModel: .preview(), settings: fixture.settings, energyStore: .preview(snapshot: .initial()),
                                       history: history, syncStatus: sync, unseenOutcomeCount: 0, openOutcomeInbox: {},
                                       refreshWorkoutProgress: {})
            #expect(home.workoutWait.title == title)
        }
    }

    @Test("A weight the server takes moves on")
    func weightSaved() async {
        let fixture = MassModelFixture()
        defer { fixture.close() }
        #expect(await FirstRunServices.saveWeight(82.5, in: fixture.model, measuredAt: fixture.measurementDate) == nil)
        #expect(await fixture.api.writes.count == 1)
    }

    @Test("A weight that cannot reach the server is kept for later and moves on")
    func weightQueued() async {
        let fixture = MassModelFixture()
        defer { fixture.close() }
        await fixture.api.failWrite(.transport)
        #expect(await FirstRunServices.saveWeight(82.5, in: fixture.model, measuredAt: fixture.measurementDate) == nil)
        #expect(fixture.model.pending != nil)
    }

    @Test("A weight the server refuses is said and not kept")
    func weightRefused() async {
        let fixture = MassModelFixture()
        defer { fixture.close() }
        await fixture.api.failWrite(.rejected)
        #expect(await FirstRunServices.saveWeight(82.5, in: fixture.model, measuredAt: fixture.measurementDate) != nil)
        #expect(fixture.model.pending == nil)
    }

    @Test("The privacy page ends with the way to the whole policy, and is no longer than its words while there is none",
          arguments: [CGFloat(18), 27])
    func wholePolicy(size: CGFloat) {
        func height(_ words: PrivacyWords) -> CGFloat {
            UIHostingController(rootView: words).sizeThatFits(in: CGSize(width: 340, height: 20_000)).height
        }
        let none = height(PrivacyWords(size: size, policy: nil))
        #expect(height(PrivacyWords(size: size, policy: PrivacyCopy.policy(at: ""))) == none)
        // The row and the space above it, and a finger has all of its 44 points.
        #expect(height(PrivacyWords(size: size, policy: PrivacyCopy.policy(at: "https://example.org/privacy/"))) >= none + 44 + size)
    }
}
