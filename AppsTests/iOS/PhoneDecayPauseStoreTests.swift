import Foundation
import IronroadCore
import Testing
@testable import Ironroad

private let idlePayload = DecayPauseStatePayload(
    active: nil, year: 2027, asOf: Date(timeIntervalSince1970: 4_000),
    allowanceSeconds: 28 * 86_400, remainingSeconds: 28 * 86_400, pausesThisYear: []
)
private let activePayload = DecayPauseStatePayload(
    active: .init(pauseID: "pause_1", startedAt: Date(timeIntervalSince1970: 4_000), endsByAllowanceAt: nil),
    year: 2027, asOf: Date(timeIntervalSince1970: 4_000),
    allowanceSeconds: 28 * 86_400, remainingSeconds: 27 * 86_400, pausesThisYear: []
)

@Suite("Phone decay pause model", .serialized)
@MainActor
struct PhoneDecayPauseStoreTests {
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
