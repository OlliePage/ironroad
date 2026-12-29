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

    @Test("Someone already playing never sees it, even if they disconnect later")
    func alreadyPlaying() throws {
        try withDefaults { defaults in
            #expect(!PhoneFirstRunHost.opensOnLaunch(defaults: defaults, isConnected: true, arguments: ["Ironroad"], isOpen: true))
            #expect(!PhoneFirstRunHost.opensOnLaunch(defaults: defaults, isConnected: false, arguments: ["Ironroad"], isOpen: true))
        }
    }

    @Test("Keys that work belong to somebody playing, saved or not")
    func inUse() throws {
        try withDefaults { defaults in
            let settings = ConnectionSettings.preview()
            #expect(PhoneFirstRunHost.opensOnLaunch(on: settings, defaults: defaults, arguments: ["Ironroad"]))
            settings.serverURLString = "https://first-run.invalid"
            settings.readKey = "read"
            #expect(settings.isUnconnected)
            #expect(!PhoneFirstRunHost.opensOnLaunch(on: settings, defaults: defaults, arguments: ["Ironroad"]))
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
        var isHidden = false
    }

    private func host(_ record: Record, on stage: FirstRunStage, isVisitorDue: Bool = false) throws -> WorkoutViewHost {
        try WorkoutViewHost(Game(record: record, isVisitorDue: isVisitorDue).modifier(PhoneFirstRunHost(
            settings: .preview(), services: { _ in Self.nothing },
            hidesGame: Binding(get: { record.isHidden }, set: { record.isHidden = $0 }),
            openConnection: { _, _ in }, stage: stage)))
    }

    private static let nothing = FirstRunServices(
        facts: { FirstRunFacts() }, waitingWords: { nil }, signIn: { .cancelled }, privacyPolicy: nil,
        saveWeight: { _ in nil }, connectHevy: { _ in .refused }, copiedKey: { nil },
        turnOnHealth: { _ in }, turnOnAlerts: {}, session: { nil })

    private func wait(until isSo: () -> Bool) async throws {
        for _ in 0..<100 where !isSo() { try await Task.sleep(for: .milliseconds(50)) }
    }

    @Test("Nothing of the game runs or comes up over the welcome of a new install, and it is there when the welcome ends")
    func noGameBehind() async throws {
        let record = Record(), stage = FirstRunStage(opensOnLaunch: true)
        let host = try host(record, on: stage, isVisitorDue: true)
        defer { host.close() }
        try await wait { record.isHidden }
        #expect(stage.open?.showing == .firstRun)
        // Long enough for the visitor to have come, had there been a game to bring it.
        try await Task.sleep(for: .seconds(1))
        #expect(record.timesBuilt == 0)
        #expect(host.window.rootViewController?.presentedViewController == nil)

        stage.close()
        try await wait { host.window.rootViewController?.presentedViewController != nil }
        #expect(record.timesBuilt == 1)
        #expect(!record.isHidden)
        #expect(host.window.rootViewController?.presentedViewController != nil)
    }

    @Test("An app with a player opens on its game, and the welcome seen again from Settings leaves that game as it was")
    func gameStaysBehind() async throws {
        let record = Record(), stage = FirstRunStage(opensOnLaunch: false)
        let host = try host(record, on: stage)
        defer { host.close() }
        try await wait { record.timesBuilt > 0 }
        #expect(stage.open == nil)
        stage.show(.tour, with: Self.nothing)
        try await wait { record.isHidden }
        #expect(record.isHidden)
        stage.close()
        try await wait { !record.isHidden }
        #expect(!record.isHidden)
        #expect(record.timesBuilt == 1)
    }

    @Test("Somebody already waiting comes back to their words, not to the opening screens")
    func waitingComesBack() {
        #expect(PhoneFirstRunHost.start(waitingWords: nil) == .gate)
        #expect(PhoneFirstRunHost.start(waitingWords: ["amber", "otter"]) == .waiting)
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
}
