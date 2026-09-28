import Foundation
import HealthKit
import IronroadCore
import Testing
@testable import Ironroad

/// Scripted Health: hands the store whatever weigh-ins a test queues, and
/// counts what the store asked for. The same shape `FakeCardioHealth` gives
/// `CardioAwardStore`'s tests.
@MainActor
private final class FakeBodyMassHealth: BodyMassHealthReading {
    var isHealthDataAvailable = true
    var changeHandler: (() async -> Void)?
    var authorizationRequests = 0
    var changeReads = 0
    var queued: [BodyMassHealthSample] = []
    var queuedDeletions: [String] = []
    var changesError: (any Error)?

    func requestReadAuthorization() async throws { authorizationRequests += 1 }
    func startObserving() async {}
    func stopObserving() async {}

    func changes(after anchorData: Data?, since activationAt: Date) async throws -> HealthKitBodyMassChanges {
        changeReads += 1
        if let changesError {
            let error = changesError
            self.changesError = nil
            throw error
        }
        let delivered = queued
        let deletions = queuedDeletions
        queued = []
        queuedDeletions = []
        return HealthKitBodyMassChanges(
            addedSamples: delivered, deletedSampleIDs: deletions,
            anchorData: Data([UInt8(truncatingIfNeeded: changeReads)])
        )
    }
}

/// Records every reading the store posts, and can fail the next post.
private final class ReadingSubmissionLog: @unchecked Sendable {
    private let lock = NSLock()
    private var storedReadings: [PreparedBodyMassReading] = []
    private var storedFailure: BodyMassClientError?

    var readings: [PreparedBodyMassReading] {
        lock.lock(); defer { lock.unlock() }
        return storedReadings
    }

    func fail(with error: BodyMassClientError?) {
        lock.lock(); defer { lock.unlock() }
        storedFailure = error
    }

    func submit(_ reading: PreparedBodyMassReading) throws -> BodyMassReceiptPayload {
        lock.lock(); defer { lock.unlock() }
        storedReadings.append(reading)
        if let storedFailure { throw storedFailure }
        let request = reading.request
        return BodyMassReceiptPayload(
            readingID: request.readingID, kilograms: request.kilograms, measuredAt: request.measuredAt,
            source: request.source, duplicate: false, replayed: false, projectionRunID: 7,
            state: BodyMassStatePayload(
                asOf: request.measuredAt, averageKilograms: request.kilograms,
                latest: .init(readingID: request.readingID, kilograms: request.kilograms,
                             measuredAt: request.measuredAt, source: request.source),
                source: .measured
            )
        )
    }
}

/// A wall clock the test moves.
private final class Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var instant: Date
    init(_ instant: Date) { self.instant = instant }
    var now: Date {
        lock.lock(); defer { lock.unlock() }
        return instant
    }
}

@MainActor
private func configuredSettings() -> ConnectionSettings {
    let settings = ConnectionSettings.preview()
    settings.serverURLString = "https://example.test"
    settings.readKey = "read-key"
    settings.appWriteKey = "write-key"
    return settings
}

/// A weigh-in as the real `HealthKitBodyMassClient` would hand it to the
/// store, keyed by the HealthKit sample uuid a resend must reproduce exactly.
private func weighIn(uuid: String, kilograms: Double, endingAt end: Date) -> BodyMassHealthSample {
    BodyMassHealthSample(id: uuid, kilograms: kilograms, measuredAt: end)
}

private let sampleUUID = "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"

@MainActor
private struct Harness {
    let directory: URL
    let health: FakeBodyMassHealth
    let submissions: ReadingSubmissionLog
    let clock: Clock
    let store: BodyMassHealthSyncStore

    init(constants: BodyMassHealthSyncStore.Constants = .default) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let health = FakeBodyMassHealth()
        let submissions = ReadingSubmissionLog()
        let clock = Clock(Date(timeIntervalSince1970: 1_789_403_760)) // 2026-09-14T16:36:00Z
        self.directory = directory
        self.health = health
        self.submissions = submissions
        self.clock = clock
        store = BodyMassHealthSyncStore(
            settings: configuredSettings(),
            persistence: BodyMassHealthSyncPersistence(rootOverride: directory),
            healthKit: health,
            submitReading: { _, _, _, reading in try submissions.submit(reading) },
            now: { clock.now },
            constants: constants
        )
    }

    func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }
}

@Suite("Body-mass Health sync store")
@MainActor
struct BodyMassHealthSyncStoreTests {

    @Test("A store that is off never reads Health")
    func disabledStoreNeverReadsHealth() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        harness.health.queued = [weighIn(uuid: sampleUUID, kilograms: 80, endingAt: harness.clock.now)]
        await harness.store.start()
        await harness.store.refresh()
        #expect(harness.health.changeReads == 0)
        #expect(harness.submissions.readings.isEmpty)
        #expect(harness.store.state == .notEnabled)
    }

    @Test("Enabling asks Health once and submits each weigh-in as a healthKit-sourced reading")
    func enablingSubmitsHealthSourcedReadings() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        harness.health.queued = [weighIn(uuid: sampleUUID, kilograms: 80.4, endingAt: harness.clock.now.addingTimeInterval(-600))]
        await harness.store.start()
        await harness.store.setEnabled(true)

        #expect(harness.health.authorizationRequests == 1)
        #expect(harness.store.enabled)
        let readings = harness.submissions.readings
        #expect(readings.count == 1)
        let request = try #require(readings.first).request
        #expect(request.readingID == "mass-" + sampleUUID)
        #expect(request.kilograms == 80.4)
        #expect(request.source == .healthKit)
        #expect(harness.store.recordedCount == 1)
        #expect(harness.store.syncRevision == 1)
        #expect(harness.store.lastRecordedKilograms == 80.4)
        #expect(harness.store.pendingSampleCount == 0)
        #expect(harness.store.state == .active)

        // Nothing new in Health: nothing new is sent.
        await harness.store.refresh()
        #expect(harness.submissions.readings.count == 1)
        #expect(harness.store.recordedCount == 1)
    }

    @Test("A transport failure keeps the exact body and retries it byte for byte")
    func transportFailureKeepsTheExactBody() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        harness.health.queued = [weighIn(uuid: sampleUUID, kilograms: 80, endingAt: harness.clock.now.addingTimeInterval(-600))]
        harness.submissions.fail(with: .transport)
        await harness.store.start()
        await harness.store.setEnabled(true)

        #expect(harness.submissions.readings.count == 1)
        #expect(harness.store.recordedCount == 0)
        #expect(harness.store.pendingSampleCount == 1)
        #expect(harness.store.errorMessage?.hasPrefix("Health weigh-ins") == true)

        harness.submissions.fail(with: nil)
        await harness.store.refresh()
        let readings = harness.submissions.readings
        #expect(readings.count == 2)
        #expect(readings[0].body == readings[1].body)
        #expect(harness.store.recordedCount == 1)
        #expect(harness.store.errorMessage == nil)
    }

    @Test("A conflict cannot be resolved by retrying, so the entry is dropped")
    func conflictDropsTheUnresendableEntry() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        harness.health.queued = [weighIn(uuid: sampleUUID, kilograms: 80, endingAt: harness.clock.now.addingTimeInterval(-600))]
        harness.submissions.fail(with: .conflict)
        await harness.store.start()
        await harness.store.setEnabled(true)

        #expect(harness.submissions.readings.count == 1)
        #expect(harness.store.pendingSampleCount == 0)
        #expect(harness.store.recordedCount == 0)
        harness.submissions.fail(with: nil)
        await harness.store.refresh()
        #expect(harness.submissions.readings.count == 1)
    }

    @Test("An out-of-range weight is skipped rather than queued forever")
    func outOfRangeWeightIsSkipped() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        harness.health.queued = [
            weighIn(uuid: sampleUUID, kilograms: 400, endingAt: harness.clock.now.addingTimeInterval(-600))
        ]
        await harness.store.start()
        await harness.store.setEnabled(true)
        #expect(harness.submissions.readings.isEmpty)
        #expect(harness.store.pendingSampleCount == 0)
        #expect(harness.store.recordedCount == 0)
    }

    @Test("The same HealthKit sample delivered twice produces the exact same reading id and body")
    func resendingTheSameSampleIsIdempotentByConstruction() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        let end = harness.clock.now.addingTimeInterval(-600)
        harness.health.queued = [weighIn(uuid: sampleUUID, kilograms: 80, endingAt: end)]
        await harness.store.start()
        await harness.store.setEnabled(true)
        let first = try #require(harness.submissions.readings.first)

        // A fresh store instance (a reinstall, or the anchor being reset)
        // reads the same HealthKit sample again from the beginning.
        let secondDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: secondDirectory) }
        let secondHealth = FakeBodyMassHealth()
        secondHealth.queued = [weighIn(uuid: sampleUUID, kilograms: 80, endingAt: end)]
        let secondSubmissions = ReadingSubmissionLog()
        let secondStore = BodyMassHealthSyncStore(
            settings: configuredSettings(),
            persistence: BodyMassHealthSyncPersistence(rootOverride: secondDirectory),
            healthKit: secondHealth,
            submitReading: { _, _, _, reading in try secondSubmissions.submit(reading) },
            now: { harness.clock.now }
        )
        await secondStore.start()
        await secondStore.setEnabled(true)
        let second = try #require(secondSubmissions.readings.first)
        #expect(first.body == second.body)
        #expect(first.request.readingID == second.request.readingID)
    }

    @Test("A weigh-in deleted from Health before it was sent is forgotten, not resent")
    func deletedUnsentWeighInIsForgotten() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        harness.health.queued = [weighIn(uuid: sampleUUID, kilograms: 80, endingAt: harness.clock.now.addingTimeInterval(-600))]
        harness.submissions.fail(with: .transport)
        await harness.store.start()
        await harness.store.setEnabled(true)
        #expect(harness.store.pendingSampleCount == 1)

        harness.submissions.fail(with: nil)
        harness.health.queuedDeletions = [sampleUUID]
        await harness.store.refresh()
        #expect(harness.store.pendingSampleCount == 0)
        #expect(harness.submissions.readings.count == 1)
        #expect(harness.store.recordedCount == 0)
    }

    @Test("Disabling stops observation without discarding a queued weigh-in")
    func disablingStopsWithoutSubmitting() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        await harness.store.start()
        await harness.store.setEnabled(true)
        harness.health.queued = [weighIn(uuid: sampleUUID, kilograms: 80, endingAt: harness.clock.now)]
        await harness.store.refresh()
        #expect(harness.submissions.readings.count == 1)

        await harness.store.setEnabled(false)
        #expect(!harness.store.enabled)
        #expect(harness.store.state == .notEnabled)
        harness.health.queued = [weighIn(uuid: "0f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a3", kilograms: 82, endingAt: harness.clock.now)]
        await harness.store.refresh()
        #expect(harness.submissions.readings.count == 1)
    }
}
