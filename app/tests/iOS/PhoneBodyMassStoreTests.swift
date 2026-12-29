import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@Suite("Scoped manual body-mass model", .serialized)
@MainActor
struct PhoneBodyMassStoreTests {
    @Test("A held pre-save GET cannot overwrite confirmed POST state or its recreated cache")
    func heldReadCannotReplaceConfirmedWrite() async throws {
        for failsRead in [false, true] {
            let fixture = MassModelFixture()
            defer { fixture.close() }
            if failsRead { await fixture.api.failRead(.transport) }
            await fixture.api.holdNextRead()
            let oldRead = Task { await fixture.model.refresh() }
            try await fixture.api.waitForReads(1)
            await fixture.model.save(kilograms: 82.4, measuredAt: fixture.measurementDate)
            let confirmed = await fixture.api.writeState
            #expect(fixture.model.snapshot == confirmed)
            await fixture.api.releaseRead(1)
            await oldRead.value
            #expect(fixture.model.snapshot == confirmed)
            #expect(fixture.model.readError == nil)
            #expect(try fixture.cache.load(scope: fixture.scope)?.value == confirmed)
            let restarted = fixture.makeModel()
            #expect(restarted.snapshot == confirmed && restarted.isLastKnown)
        }
    }

    @Test("An unreadable pending document is retried after storage becomes readable")
    func unreadableIntentRecoversWithoutAnotherSave() async throws {
        let fixture = MassModelFixture()
        defer { fixture.close() }
        let reading = try massPreparedFixture()
        try fixture.persistence.save(reading, scope: fixture.scope)
        fixture.persistence.failLoad = true
        let model = fixture.makeModel()
        model.setActive(true)
        #expect(model.storageErrorMessage != nil)
        fixture.persistence.failLoad = false
        await model.refresh()
        #expect(await fixture.api.writes.map(\.body) == [reading.body])
        #expect(model.storageErrorMessage == nil && model.pending == nil)
    }

    @Test("A lost response survives relaunch and retries the exact request ID and bytes")
    func unknownWriteRetriesAcrossRelaunch() async throws {
        let fixture = MassModelFixture()
        defer { fixture.close() }
        await fixture.api.loseNextResponse()
        await fixture.model.save(kilograms: 82.4, measuredAt: fixture.measurementDate)
        let original = try #require(fixture.model.pending)
        #expect(fixture.model.writeError == .transport)
        #expect(fixture.model.lastConfirmedReading == nil)
        #expect(try fixture.persistence.load(scope: fixture.scope) == original)
        fixture.model.setActive(false)
        let restarted = fixture.makeModel()
        restarted.setActive(true)
        await restarted.refresh()
        #expect(await fixture.api.writes == [original, original])
        #expect(restarted.pending == nil && restarted.writeError == nil)
        #expect(restarted.mutationRevision == 1)
        #expect(restarted.lastConfirmedReading == original.request)
        #expect(try fixture.persistence.load(scope: fixture.scope) == nil)
    }

    @Test("Held read success and error cannot publish or clean up a replacement after scope or key changes")
    func heldReadRejectsChangedIdentity() async throws {
        for changesScope in [false, true] {
            for fails in [false, true] {
                let fixture = MassModelFixture()
                defer { fixture.close() }
                if fails { await fixture.api.failRead(.transport) }
                await fixture.api.holdNextRead()
                let old = Task { await fixture.model.refresh() }
                try await fixture.api.waitForReads(1)
                let oldScope = fixture.scope
                #expect(fixture.reads.settings.save(
                    serverURLString: changesScope ? "https://other-mass.invalid" : fixture.reads.settings.serverURLString,
                    readKey: changesScope ? "account-b" : fixture.reads.settings.readKey,
                    appWriteKey: "new-app-key", notificationWriteKey: "new-notification-key",
                    accountTag: nil, appleUserID: nil))
                await fixture.api.failRead(nil)
                let current = massStateFixture(average: 85)
                await fixture.api.setReadState(current)
                await fixture.api.holdNextRead()
                let replacement = Task { await fixture.model.refresh() }
                try await fixture.api.waitForReads(2)
                await fixture.api.releaseRead(1)
                await old.value
                #expect(fixture.model.isLoading && fixture.model.snapshot == nil && fixture.model.readError == nil)
                #expect(try fixture.cache.load(scope: oldScope) == nil)
                await fixture.api.releaseRead(2)
                await replacement.value
                #expect(fixture.model.snapshot == current && !fixture.model.isLoading)
                #expect(try fixture.cache.load(scope: fixture.scope)?.value == current)
            }
        }
    }

    @Test("Confirmation belongs to the saved read scope")
    func confirmedStatusDoesNotCrossScope() async throws {
        let fixture = MassModelFixture()
        defer { fixture.close() }
        await fixture.model.save(kilograms: 82.4, measuredAt: fixture.measurementDate)
        #expect(fixture.model.lastConfirmedReading?.kilograms == 82.4)
        #expect(fixture.reads.settings.save(serverURLString: "https://other-mass.invalid", readKey: "account-b",
            appWriteKey: "app-b", notificationWriteKey: "notification-b", accountTag: nil, appleUserID: nil))
        #expect(fixture.model.lastConfirmedReading == nil && fixture.model.snapshot == nil)
    }

    @Test("Intent is durable before a held POST and a second Save cannot replace it")
    func savesBeforePostAndRejectsConcurrentNewReading() async throws {
        let fixture = MassModelFixture()
        defer { fixture.close() }
        await fixture.api.holdNextWrite()
        let save = Task { await fixture.model.save(kilograms: 82.4, measuredAt: fixture.measurementDate) }
        try await fixture.api.waitForWrites(1)
        let original = try #require(fixture.model.pending)
        #expect(try fixture.persistence.load(scope: fixture.scope) == original)
        await fixture.model.save(kilograms: 90, measuredAt: fixture.measurementDate)
        #expect(await fixture.api.writes == [original])
        #expect(fixture.model.pending == original)
        await fixture.api.releaseWrite(1)
        await save.value
        #expect(fixture.model.pending == nil && fixture.model.mutationRevision == 1)
    }

    @Test("A held write crossing read scope cannot publish, cache, or retire either scope")
    func heldWriteRejectsChangedScope() async throws {
        let fixture = MassModelFixture()
        defer { fixture.close() }
        await fixture.model.refresh()
        let oldScope = fixture.scope
        await fixture.api.holdNextWrite()
        let old = Task { await fixture.model.save(kilograms: 82.4, measuredAt: fixture.measurementDate) }
        try await fixture.api.waitForWrites(1)
        let pending = try #require(fixture.model.pending)
        #expect(fixture.reads.settings.save(serverURLString: "https://other-mass.invalid", readKey: "account-b",
            appWriteKey: "mass-app-b", notificationWriteKey: "mass-notification-b", accountTag: nil, appleUserID: nil))
        #expect(fixture.model.snapshot == nil && !fixture.model.isLastKnown)
        await fixture.api.releaseWrite(1)
        await old.value
        #expect(fixture.model.snapshot == nil && fixture.model.pending == nil && fixture.model.mutationRevision == 0)
        #expect(try fixture.persistence.load(scope: oldScope) == pending)
        #expect(try fixture.persistence.load(scope: fixture.scope) == nil)
        #expect(try fixture.cache.load(scope: fixture.scope) == nil)
    }

    @Test("A rotated app key keeps pending bytes and old cleanup cannot retire the new write")
    func keyRotationPreservesPendingAndReplacementOwnership() async throws {
        let fixture = MassModelFixture()
        defer { fixture.close() }
        await fixture.api.holdNextWrite()
        let old = Task { await fixture.model.save(kilograms: 82.4, measuredAt: fixture.measurementDate) }
        try await fixture.api.waitForWrites(1)
        let pending = try #require(fixture.model.pending)
        let scope = fixture.scope
        #expect(fixture.reads.settings.save(serverURLString: fixture.reads.settings.serverURLString,
            readKey: fixture.reads.settings.readKey, appWriteKey: "rotated-app-key", notificationWriteKey: "notification-key",
            accountTag: nil, appleUserID: nil))
        #expect(fixture.scope == scope && fixture.model.pending == pending)
        await fixture.api.holdNextWrite()
        let replacement = Task { await fixture.model.retryPending() }
        try await fixture.api.waitForWrites(2)
        await fixture.api.releaseWrite(1)
        await old.value
        #expect(fixture.model.isSaving && fixture.model.pending == pending)
        #expect(try fixture.persistence.load(scope: scope) == pending)
        await fixture.api.releaseWrite(2)
        await replacement.value
        #expect(await fixture.api.writes == [pending, pending])
        #expect(fixture.model.pending == nil && fixture.model.mutationRevision == 1)
    }

    @Test("Persistence and local retirement failures keep one retry and truthful confirmation")
    func storageFailuresKeepExactIntent() async throws {
        let fixture = MassModelFixture()
        defer { fixture.close() }
        fixture.persistence.failSave = true
        await fixture.model.save(kilograms: 82.4, measuredAt: fixture.measurementDate)
        let pending = try #require(fixture.model.pending)
        #expect(await fixture.api.writes.isEmpty)
        #expect(fixture.model.storageErrorMessage != nil)
        fixture.persistence.failSave = false
        fixture.persistence.failRemove = true
        await fixture.model.retryPending()
        #expect(fixture.model.snapshot != nil && fixture.model.pending == pending)
        #expect(fixture.model.storageErrorMessage != nil && fixture.model.mutationRevision == 1)
        fixture.persistence.failRemove = false
        await fixture.model.retryPending()
        #expect(fixture.model.pending == nil && fixture.model.storageErrorMessage == nil)
        #expect(await fixture.api.writes == [pending, pending])
        #expect(fixture.model.mutationRevision == 1)
    }

    @Test("An inactive model cannot start a queued Save or retry, and only a rejected attempt can be discarded")
    func inactiveAndRejectedSavePolicy() async throws {
        let fixture = MassModelFixture()
        defer { fixture.close() }
        fixture.model.setActive(false)
        await fixture.model.save(kilograms: 82.4, measuredAt: fixture.measurementDate)
        await fixture.model.retryPending()
        #expect(await fixture.api.writes.isEmpty && fixture.model.pending == nil)
        fixture.model.setActive(true)
        await fixture.api.failWrite(.transport)
        await fixture.model.save(kilograms: 82.4, measuredAt: fixture.measurementDate)
        #expect(!fixture.model.canDiscardRejectedReading)
        fixture.model.discardRejectedReading()
        #expect(fixture.model.pending != nil)
        await fixture.api.failWrite(.rejected)
        await fixture.model.retryPending()
        #expect(fixture.model.canDiscardRejectedReading)
        fixture.model.discardRejectedReading()
        #expect(fixture.model.pending == nil)
        #expect(try fixture.persistence.load(scope: fixture.scope) == nil)
    }

    @Test("A queued form submission cannot start after its captured connection or experience changes")
    func staleFormSubmissionCannotStartWrite() async throws {
        let fixture = MassModelFixture()
        defer { fixture.close() }
        let old = fixture.model.submissionIdentity
        #expect(fixture.reads.settings.save(serverURLString: "https://other-mass.invalid", readKey: "account-b",
            appWriteKey: "app-b", notificationWriteKey: "notification-b", accountTag: nil, appleUserID: nil))
        await fixture.model.save(kilograms: 82.4, measuredAt: fixture.measurementDate, submission: old)
        let beforeBackground = fixture.model.submissionIdentity
        fixture.model.setActive(false)
        fixture.model.setActive(true)
        await fixture.model.save(kilograms: 82.4, measuredAt: fixture.measurementDate, submission: beforeBackground)
        #expect(await fixture.api.writes.isEmpty && fixture.model.pending == nil)
    }
}

@MainActor
struct MassModelFixture {
    let reads = WorkoutReadFixture()
    let api = ControlledMassAPI()
    let persistence: FaultingMassPersistence
    let model: PhoneBodyMassStore
    let measurementDate = Date(timeIntervalSince1970: 1_000.123456)
    var cache: ReadSnapshotCache<BodyMassStatePayload> { .bodyMass(rootURL: reads.directory) }
    var scope: String { ReadRequestIdentity.current(reads.settings).scope }

    init() {
        let api = api
        persistence = FaultingMassPersistence(directory: reads.directory.appendingPathComponent("intents"))
        model = PhoneBodyMassStore(settings: reads.settings, cache: .bodyMass(rootURL: reads.directory),
            persistence: persistence, now: { Date(timeIntervalSince1970: 4_000) }, clientProvider: { api })
        model.setActive(true)
    }

    func makeModel() -> PhoneBodyMassStore {
        let api = api
        return PhoneBodyMassStore(settings: reads.settings, cache: cache, persistence: persistence,
            now: { Date(timeIntervalSince1970: 4_000) }, clientProvider: { api })
    }

    func close() { model.setActive(false); reads.removeCache() }
}

@MainActor
final class FaultingMassPersistence: PhoneBodyMassIntentPersisting {
    let base: PhoneBodyMassIntentPersistence
    var failLoad = false, failSave = false, failRemove = false
    init(directory: URL) { base = .init(directory: directory) }
    func load(scope: String) throws -> PreparedBodyMassReading? {
        if failLoad { throw PhoneBodyMassPersistenceError.unreadable }
        return try base.load(scope: scope)
    }
    func save(_ reading: PreparedBodyMassReading, scope: String) throws {
        if failSave { throw PhoneBodyMassPersistenceError.cannotSave }
        try base.save(reading, scope: scope)
    }
    func remove(_ reading: PreparedBodyMassReading, scope: String) throws {
        if failRemove { throw PhoneBodyMassPersistenceError.cannotSave }
        try base.remove(reading, scope: scope)
    }
}

actor ControlledMassAPI: BodyMassAPI {
    private var readState = massStateFixture()
    private(set) var writeState = massStateFixture(asOf: Date(timeIntervalSince1970: 3_000), average: 85, latestKg: 82.4)
    private var readFailure: BodyMassClientError?
    private var writeFailure: BodyMassClientError?
    private var loseResponse = false
    private var holdRead = false, holdWrite = false
    private var readReleases: [Int: CheckedContinuation<Void, Never>] = [:]
    private var writeReleases: [Int: CheckedContinuation<Void, Never>] = [:]
    private var committed: Set<String> = []
    private(set) var readCalls = 0
    private(set) var writes: [PreparedBodyMassReading] = []

    func failRead(_ error: BodyMassClientError?) { readFailure = error }
    func failWrite(_ error: BodyMassClientError?) { writeFailure = error }
    func setReadState(_ state: BodyMassStatePayload) { readState = state }
    func setWriteState(_ state: BodyMassStatePayload) { writeState = state }
    func loseNextResponse() { loseResponse = true }
    func holdNextRead() { holdRead = true }
    func holdNextWrite() { holdWrite = true }
    func releaseRead(_ number: Int) { readReleases.removeValue(forKey: number)?.resume() }
    func releaseWrite(_ number: Int) { writeReleases.removeValue(forKey: number)?.resume() }
    func state() async throws -> BodyMassStatePayload {
        readCalls += 1
        let call = readCalls, state = readState, error = readFailure
        if holdRead { holdRead = false; await withCheckedContinuation { readReleases[call] = $0 } }
        if let error { throw error }
        return state
    }
    func record(_ reading: PreparedBodyMassReading) async throws -> BodyMassReceiptPayload {
        writes.append(reading)
        let call = writes.count, state = writeState, error = writeFailure, loses = loseResponse
        loseResponse = false
        if holdWrite { holdWrite = false; await withCheckedContinuation { writeReleases[call] = $0 } }
        if let error { throw error }
        let duplicate = !committed.insert(reading.request.readingID).inserted
        readState = state
        if loses { throw BodyMassClientError.transport }
        return massReceiptFixture(reading: reading, state: state, duplicate: duplicate)
    }
    func waitForReads(_ count: Int) async throws {
        let deadline = ContinuousClock.now + workoutTestWaitLimit
        while readCalls < count {
            guard ContinuousClock.now < deadline else { throw WorkoutReadTestError.timedOut }
            await Task.yield()
        }
    }
    func waitForWrites(_ count: Int) async throws {
        let deadline = ContinuousClock.now + workoutTestWaitLimit
        while writes.count < count {
            guard ContinuousClock.now < deadline else { throw WorkoutReadTestError.timedOut }
            await Task.yield()
        }
    }
}
