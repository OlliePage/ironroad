import Foundation
import IronroadCore
import Testing
@testable import Ironroad

private let idlePayload = DecayPauseStatePayload(
    active: nil, year: 1970, asOf: Date(timeIntervalSince1970: 4_000),
    allowanceSeconds: 28 * 86_400, remainingSeconds: 28 * 86_400, pausesThisYear: []
)
private let activePayload = DecayPauseStatePayload(
    active: .init(pauseID: "pause_1", startedAt: Date(timeIntervalSince1970: 4_000), endsByAllowanceAt: nil),
    year: 1970, asOf: Date(timeIntervalSince1970: 4_000),
    allowanceSeconds: 28 * 86_400, remainingSeconds: 27 * 86_400, pausesThisYear: []
)

@Suite("Phone decay pause model", .serialized)
@MainActor
struct PhoneDecayPauseStoreTests {
    @Test("Shell proof saves use its isolated profile writer")
    func shellProofConnectionIsolation() {
        var writes = 0
        let settings = PhonePauseCurtainShellProof.makeSettings { _ in
            writes += 1
            return -50 // A controlled writer rejection, never the real Keychain.
        }
        #expect(!settings.save(serverURLString: "https://pause-proof.invalid", readKey: "isolated"))
        #expect(writes == 1)
        #expect(settings.configurationVersion == 0)
    }

    @Test("refresh populates the snapshot from the API")
    func refreshPopulates() async throws {
        let fixture = DecayPauseModelFixture()
        defer { fixture.close() }
        await fixture.api.setState(idlePayload)
        await fixture.model.refresh()
        #expect(fixture.model.snapshot == idlePayload)
        #expect(fixture.model.errorMessage == nil)
        #expect(fixture.model.isLoading == false)
        #expect(await fixture.api.stateCalls == 1)
    }

    @Test("start and end round-trip through the API and update the snapshot")
    func startEndRoundTrip() async throws {
        let fixture = DecayPauseModelFixture()
        defer { fixture.close() }

        await fixture.api.setStart(activePayload)
        await fixture.model.start()
        #expect(fixture.model.snapshot == activePayload)
        #expect(fixture.model.isSaving == false)
        #expect(fixture.model.errorMessage == nil)
        #expect(await fixture.api.startCalls == 1)

        await fixture.api.setEnd(idlePayload)
        await fixture.model.end()
        #expect(fixture.model.snapshot == idlePayload)
        #expect(fixture.model.isSaving == false)
        #expect(await fixture.api.endCalls == 1)
    }

    @Test("A failed start surfaces its error and leaves the snapshot where the server last said it was; a refresh re-syncs")
    func exhaustedStartSurfacesErrorAndRefreshResyncs() async throws {
        let fixture = DecayPauseModelFixture()
        defer { fixture.close() }
        await fixture.api.setState(idlePayload)
        await fixture.model.refresh()
        #expect(fixture.model.snapshot == idlePayload)

        await fixture.api.failStart(DecayPauseClientError.allowanceExhausted)
        await fixture.model.start()
        #expect(fixture.model.errorMessage == DecayPauseClientError.allowanceExhausted.errorDescription)
        // No outbox: the toggle stays exactly where the server last said it was.
        #expect(fixture.model.snapshot == idlePayload)
        #expect(fixture.model.isSaving == false)

        // A refresh re-reads the authoritative state and clears the error.
        await fixture.model.refresh()
        #expect(fixture.model.errorMessage == nil)
        #expect(fixture.model.snapshot == idlePayload)
        #expect(await fixture.api.stateCalls == 2)
    }

    @Test("Only successful user mutations request curtain animation")
    func mutationAnimation() async {
        let fixture = DecayPauseModelFixture()
        defer { fixture.close() }
        await fixture.api.setState(activePayload)
        await fixture.model.refresh()
        #expect(fixture.model.curtainAnimationID == nil)
        #expect(fixture.model.presentation(at: Date(timeIntervalSince1970: 4_000)).isConfirmed)

        await fixture.api.failEnd(DecayPauseClientError.transport)
        await fixture.model.end()
        #expect(fixture.model.curtainAnimationID == nil)
        #expect(fixture.model.isLastKnown)
        #expect(fixture.model.presentation(at: Date(timeIntervalSince1970: 4_000)).isClosed)

        await fixture.api.setEnd(idlePayload)
        await fixture.model.end()
        #expect(fixture.model.curtainAnimationID != nil)
        #expect(!fixture.model.presentation(at: Date(timeIntervalSince1970: 4_000)).isClosed)

        await fixture.model.start()
        #expect(fixture.model.curtainAnimationID != nil)
        #expect(fixture.model.presentation(at: Date(timeIntervalSince1970: 4_000)).isConfirmed)
        let confirmedEvent = fixture.model.curtainAnimationID
        await fixture.model.refresh()
        #expect(fixture.model.curtainAnimationID == confirmedEvent)
    }

    @Test("Refresh and failed undo preserve an unconsumed successful pause event")
    func deferredEventSurvivesRefreshAndFailedUndo() async throws {
        let fixture = DecayPauseModelFixture()
        defer { fixture.close() }
        await fixture.model.start()
        let event = try #require(fixture.model.curtainAnimationID)
        await fixture.api.setState(activePayload)
        await fixture.model.refresh()
        #expect(fixture.model.curtainAnimationID == event)
        await fixture.api.failEnd(DecayPauseClientError.transport)
        await fixture.model.end()
        #expect(fixture.model.curtainAnimationID == event)
        #expect(fixture.model.presentation(at: Date(timeIntervalSince1970: 4_000)).isClosed)
        fixture.model.setActive(false)
        #expect(fixture.model.curtainAnimationID == nil)
    }

    @Test("Account switches clear both the previous curtain and its animation")
    func accountSwitch() async throws {
        let fixture = DecayPauseModelFixture()
        defer { fixture.close() }
        let suite = "DecayPauseAccountSwitch-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false,
            loadsStoredValues: false, bundledCredentials: { _ in nil },
            phoneProfileWriter: { _ in 0 })
        #expect(settings.save(serverURLString: "https://w3.invalid", readKey: "account-a"))
        let model = PhoneDecayPauseStore(settings: settings,
            cache: .decayPause(rootURL: fixture.reads.directory),
            now: { Date(timeIntervalSince1970: 4_000) }, clientProvider: { fixture.api })
        model.setActive(true)
        defer { model.setActive(false) }
        await model.start()
        #expect(model.curtainAnimationID != nil)
        // A saved connection publishes its new identity; editing a draft key
        // alone is not an account switch and does not notify the stores.
        #expect(settings.save(serverURLString: "https://w3.invalid", readKey: "account-b"))
        #expect(model.snapshot == nil)
        #expect(model.curtainAnimationID == nil)
        #expect(!model.presentation(at: Date(timeIntervalSince1970: 4_000)).isClosed)
    }

    @Test("A restored cached pause is closed but unconfirmed and does not animate")
    func restoreCache() async {
        let fixture = DecayPauseModelFixture()
        defer { fixture.close() }
        await fixture.model.start()
        let restored = PhoneDecayPauseStore(settings: fixture.reads.settings,
            cache: .decayPause(rootURL: fixture.reads.directory),
            now: { Date(timeIntervalSince1970: 4_000) }, clientProvider: { fixture.api })
        let presentation = restored.presentation(at: Date(timeIntervalSince1970: 4_000))
        #expect(presentation.isClosed)
        #expect(!presentation.isConfirmed)
        #expect(restored.curtainAnimationID == nil)
    }

    @Test("A delayed pre-mutation read cannot reopen a newly paused world")
    func staleReadCannotUndoStart() async {
        let fixture = DecayPauseModelFixture()
        defer { fixture.close() }
        await fixture.api.holdNextRead()
        let read = Task { await fixture.model.refresh() }
        await fixture.api.waitForHeldRead()
        await fixture.model.start()
        await fixture.api.finishHeldRead(idlePayload)
        await read.value
        #expect(fixture.model.snapshot == activePayload)
        #expect(fixture.model.presentation(at: Date(timeIntervalSince1970: 4_000)).isConfirmed)
    }

    @Test("An inactive model performs no reads or writes")
    func inactiveModelDoesNothing() async throws {
        let fixture = DecayPauseModelFixture()
        defer { fixture.close() }
        fixture.model.setActive(false)
        await fixture.model.refresh()
        await fixture.model.start()
        await fixture.model.end()
        #expect(await fixture.api.stateCalls == 0)
        #expect(await fixture.api.startCalls == 0)
        #expect(await fixture.api.endCalls == 0)
    }
}

@MainActor
struct DecayPauseModelFixture {
    let reads = WorkoutReadFixture()
    let api = ControlledDecayPauseAPI()
    let model: PhoneDecayPauseStore

    init() {
        let api = api
        model = PhoneDecayPauseStore(
            settings: reads.settings,
            cache: .decayPause(rootURL: reads.directory),
            now: { Date(timeIntervalSince1970: 4_000) },
            clientProvider: { api }
        )
        model.setActive(true)
    }

    func close() {
        model.setActive(false)
        reads.removeCache()
    }
}

actor ControlledDecayPauseAPI: DecayPauseAPI {
    private var stateResult: Result<DecayPauseStatePayload, Error> = .success(idlePayload)
    private var startResult: Result<DecayPauseStatePayload, Error> = .success(activePayload)
    private var endResult: Result<DecayPauseStatePayload, Error> = .success(idlePayload)
    private var holdsRead = false
    private var heldRead: CheckedContinuation<DecayPauseStatePayload, Never>?
    private var readWaiter: CheckedContinuation<Void, Never>?
    func holdNextRead() { holdsRead = true }
    func waitForHeldRead() async {
        if heldRead != nil { return }
        await withCheckedContinuation { readWaiter = $0 }
    }
    func finishHeldRead(_ value: DecayPauseStatePayload) {
        heldRead?.resume(returning: value)
        heldRead = nil
    }
    private(set) var stateCalls = 0
    private(set) var startCalls = 0
    private(set) var endCalls = 0

    func setState(_ value: DecayPauseStatePayload) { stateResult = .success(value) }
    func failState(_ error: Error) { stateResult = .failure(error) }
    func setStart(_ value: DecayPauseStatePayload) { startResult = .success(value) }
    func failStart(_ error: Error) { startResult = .failure(error) }
    func setEnd(_ value: DecayPauseStatePayload) { endResult = .success(value) }
    func failEnd(_ error: Error) { endResult = .failure(error) }

    func state() async throws -> DecayPauseStatePayload {
        stateCalls += 1
        if holdsRead {
            holdsRead = false
            return await withCheckedContinuation {
                heldRead = $0
                readWaiter?.resume()
                readWaiter = nil
            }
        }
        switch stateResult {
        case .success(let value): return value
        case .failure(let error): throw error
        }
    }

    func start() async throws -> DecayPauseStatePayload {
        startCalls += 1
        switch startResult {
        case .success(let value): return value
        case .failure(let error): throw error
        }
    }

    func end() async throws -> DecayPauseStatePayload {
        endCalls += 1
        switch endResult {
        case .success(let value): return value
        case .failure(let error): throw error
        }
    }
}
