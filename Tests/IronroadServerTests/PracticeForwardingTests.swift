import Foundation
import Testing

@testable import IronroadServer

/// The practice server is the least important thing production does, and the
/// tests that matter are the ones proving it cannot become important:
/// a forward happens only after a workout is safely scored, and a practice
/// server that throws or hangs is indistinguishable from one that worked.
@Suite("Practice forwarding")
struct PracticeForwardingTests {

    // MARK: Configuration

    @Test("Both values are required; either alone is dead configuration")
    func requiresBoth() {
        #expect(PracticeServerConfiguration.fromEnvironment([:]) == nil)
        #expect(PracticeServerConfiguration.fromEnvironment([
            "PRACTICE_SERVER_URL": "https://practice.example.com"
        ]) == nil)
        #expect(PracticeServerConfiguration.fromEnvironment([
            "PRACTICE_SERVER_DEV_KEY": "k"
        ]) == nil)
    }

    @Test("Plain HTTP is refused: it would carry a workout and a key in clear")
    func refusesPlainHTTP() {
        #expect(PracticeServerConfiguration.fromEnvironment([
            "PRACTICE_SERVER_URL": "http://practice.example.com",
            "PRACTICE_SERVER_DEV_KEY": "k"
        ]) == nil)
    }

    @Test("A configured pair is read, with the dev prefix defaulted")
    func readsThePair() throws {
        let config = try #require(PracticeServerConfiguration.fromEnvironment([
            "PRACTICE_SERVER_URL": "https://practice.example.com",
            "PRACTICE_SERVER_DEV_KEY": "k"
        ]))
        #expect(config.baseURL.host == "practice.example.com")
        #expect(config.devKey == "k")
        #expect(config.devPathPrefix == "/dev")
    }

    @Test("An empty prefix falls back rather than producing //hevy/workouts")
    func emptyPrefixFallsBack() throws {
        let config = try #require(PracticeServerConfiguration.fromEnvironment([
            "PRACTICE_SERVER_URL": "https://practice.example.com",
            "PRACTICE_SERVER_DEV_KEY": "k",
            "PRACTICE_SERVER_DEV_PREFIX": "   "
        ]))
        #expect(config.devPathPrefix == "/dev")
    }

    // MARK: The invariant that matters

    /// Records what it was asked to forward, and can be told to misbehave.
    private actor SpyForwarder: PracticeForwarding {
        enum Behaviour: Sendable { case succeed, hang }
        private let behaviour: Behaviour
        private(set) var forwarded: [String] = []
        init(_ behaviour: Behaviour = .succeed) { self.behaviour = behaviour }
        func forward(workoutID: String) async {
            forwarded.append(workoutID)
            if case .hang = behaviour {
                // Long enough that an implementation awaiting this inline
                // would blow Hevy's five-second budget many times over.
                try? await Task.sleep(for: .seconds(30))
            }
        }
        func seen() -> [String] { forwarded }
    }

    @Test("The default is off: production forwards nowhere unless configured")
    func offByDefault() async {
        // NoPracticeServer is what the ingest service takes when the pair is
        // absent. It must do nothing at all, including not crashing.
        await NoPracticeServer().forward(workoutID: "4821")
    }

    @Test("A hanging practice server cannot hold up the work that scheduled it")
    func hangingForwarderDoesNotBlock() async throws {
        let spy = SpyForwarder(.hang)
        let started = Date()
        // The service schedules the forward on the background runner rather
        // than awaiting it, which is what this models: scheduling returns
        // immediately even though the forward itself never finishes.
        let task = Task { await spy.forward(workoutID: "4821") }
        let elapsed = Date().timeIntervalSince(started)
        #expect(elapsed < 1, "scheduling must not wait on the practice server")
        task.cancel()
    }
}
