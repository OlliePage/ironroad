import Combine
import Foundation
import IronroadCore

struct PhoneBodyMassSubmissionIdentity: Equatable {
    let connection: ReadRequestIdentity?
    let lifecycle: Int
}

/// One Workouts-owned read model and durable manual mutation. Views never own
/// the POST lifetime or construct a second polling loop.
@MainActor
final class PhoneBodyMassStore: ObservableObject {
    typealias ClientProvider = @MainActor () -> (any BodyMassAPI)?

    @Published private(set) var snapshot: BodyMassStatePayload?
    @Published private(set) var lastSuccessfulUpdate: Date?
    @Published private(set) var isLastKnown = false
    @Published private(set) var isLoading = false
    @Published private(set) var isSaving = false
    @Published private(set) var isActive = false
    @Published private(set) var pending: PreparedBodyMassReading?
    @Published private(set) var readError: BodyMassClientError?
    @Published private(set) var writeError: BodyMassClientError?
    @Published private(set) var storageErrorMessage: String?
    @Published private(set) var cacheErrorMessage: String?
    @Published private(set) var mutationRevision = 0
    @Published private(set) var lastConfirmedReading: BodyMassReadingRequest?

    var canDiscardRejectedReading: Bool {
        pending != nil && !isSaving && (writeError == .rejected || writeError == .conflict)
    }

    var connectionIdentity: ReadRequestIdentity? { activeIdentity }
    var submissionIdentity: PhoneBodyMassSubmissionIdentity {
        .init(connection: activeIdentity, lifecycle: lifecycleGeneration)
    }
    var canStartReading: Bool { isActive && !unreadableIntent && pending == nil && activeIdentity?.scope != "unconfigured" }
    var pendingIsConfirmed: Bool {
        pending.map { confirmedMutationIDs.contains($0.request.readingID) } ?? false
    }

    /// The server has said that it holds no weight for this player. False while
    /// it has not answered, so nobody is asked for a weight it may already have.
    var hasNoneRecorded: Bool {
        guard pending == nil else { return false }
        return snapshot.map { $0.latest == nil } ?? (readError == .neverGiven)
    }

    var hasRetryableReadFailure: Bool {
        readError != nil && readError != .readNotConfigured
    }

    private let settings: ConnectionSettings
    private let cache: ReadSnapshotCache<BodyMassStatePayload>
    private let persistence: any PhoneBodyMassIntentPersisting
    private let clientProvider: ClientProvider
    private let now: @Sendable () -> Date
    private let makeReadingID: @Sendable () -> String
    private var activeIdentity: ReadRequestIdentity?
    private var readGeneration = 0
    private var writeGeneration = 0
    private var lifecycleGeneration = 0
    private var writeTask: Task<Void, Never>?
    private var unreadableIntent = false
    private var confirmedMutationIDs: Set<String> = []
    private var configurationObservation: AnyCancellable?

    init(settings: ConnectionSettings,
         cache: ReadSnapshotCache<BodyMassStatePayload> = .bodyMass(),
         persistence: (any PhoneBodyMassIntentPersisting)? = nil,
         now: @escaping @Sendable () -> Date = Date.init,
         makeReadingID: @escaping @Sendable () -> String = { BodyMassReadings.newReadingID() },
         clientProvider: ClientProvider? = nil) {
        self.settings = settings
        self.cache = cache
        self.persistence = persistence ?? PhoneBodyMassIntentPersistence()
        self.now = now
        self.makeReadingID = makeReadingID
        self.clientProvider = clientProvider ?? {
            guard let connection = settings.configuration else { return nil }
            return BodyMassClient(baseURL: connection.url, readKey: connection.key,
                                  appWriteKey: settings.writeConfiguration?.key)
        }
        configurationDidChange()
        configurationObservation = settings.$configurationVersion.dropFirst().sink { [weak self] version in
            self?.configurationDidChange(version: version)
        }
    }

    func setActive(_ active: Bool) {
        guard isActive != active else { return }
        isActive = active
        if !active { cancelOperations() }
    }

    func refresh() async {
        guard isActive, !Task.isCancelled else { return }
        configurationDidChange()
        let lifetime = lifecycleGeneration
        await retryPending()
        guard isActive, !Task.isCancelled, lifecycleGeneration == lifetime else { return }
        guard let client = clientProvider(), let identity = activeIdentity,
              identity.scope != "unconfigured" else { readError = .readNotConfigured; return }
        readGeneration &+= 1
        let owner = readGeneration
        isLoading = true
        defer { if readGeneration == owner { isLoading = false } }
        do {
            let state = try await client.state()
            guard acceptsRead(owner, identity) else { return }
            try BodyMassPayloadValidation.state(state)
            publish(state, identity: identity)
        } catch {
            guard acceptsRead(owner, identity) else { return }
            readError = Self.safeError(error)
            isLastKnown = snapshot != nil
        }
    }

    func save(kilograms: Double, measuredAt: Date, submission: PhoneBodyMassSubmissionIdentity? = nil,
              readingID: String? = nil) async {
        guard isActive, !Task.isCancelled else { return }
        configurationDidChange()
        if let submission, submission != submissionIdentity { return }
        guard activeIdentity?.scope != "unconfigured", clientProvider() != nil else {
            writeError = .readNotConfigured
            return
        }
        guard !unreadableIntent, pending == nil else { return }
        do {
            pending = try .prepare(kilograms: kilograms, measuredAt: measuredAt,
                                   readingID: readingID ?? makeReadingID(), now: now())
            lastConfirmedReading = nil
            writeError = nil
            await retryPending()
        } catch { writeError = Self.safeError(error) }
    }

    func retryPending() async {
        guard isActive, !Task.isCancelled else { return }
        configurationDidChange()
        guard let identity = activeIdentity,
              identity.scope != "unconfigured" else { return }
        if unreadableIntent {
            do {
                pending = try persistence.load(scope: identity.scope)
                unreadableIntent = false
                storageErrorMessage = nil
            } catch { storageErrorMessage = Self.storageMessage(error); return }
        }
        guard let reading = pending else { return }
        if let writeTask { await writeTask.value; return }
        guard let client = clientProvider() else { writeError = .readNotConfigured; return }
        writeGeneration &+= 1
        let owner = writeGeneration
        isSaving = true
        let task = Task<Void, Never> { @MainActor [weak self] in
            guard let self else { return }
            await self.performWrite(reading, client: client, owner: owner, identity: identity)
        }
        writeTask = task
        await task.value
    }

    private func performWrite(_ reading: PreparedBodyMassReading, client: any BodyMassAPI,
                              owner: Int, identity: ReadRequestIdentity) async {
        defer {
            if writeGeneration == owner { isSaving = false; writeTask = nil }
        }
        guard acceptsWrite(owner, identity), pending == reading else { return }
        do { try persistence.save(reading, scope: identity.scope); storageErrorMessage = nil }
        catch { storageErrorMessage = Self.storageMessage(error); return }
        do {
            let receipt = try await client.record(reading)
            guard acceptsWrite(owner, identity), pending == reading else { return }
            try BodyMassPayloadValidation.receipt(receipt, matches: reading)
            // A read started before this mutation is no longer the final
            // state, even if its response or error arrives after the POST.
            readGeneration &+= 1
            isLoading = false
            publish(receipt.state, identity: identity)
            writeError = nil
            lastConfirmedReading = reading.request
            if confirmedMutationIDs.insert(reading.request.readingID).inserted { mutationRevision &+= 1 }
            do {
                try persistence.remove(reading, scope: identity.scope)
                pending = nil
                storageErrorMessage = nil
            } catch { storageErrorMessage = "The reading was confirmed, but its saved retry could not be cleared. Try again." }
        } catch {
            guard acceptsWrite(owner, identity), pending == reading else { return }
            writeError = Self.safeError(error)
        }
    }

    func discardRejectedReading() {
        guard isActive, canDiscardRejectedReading, let reading = pending,
              let identity = activeIdentity, identity == .current(settings) else { return }
        do {
            try persistence.remove(reading, scope: identity.scope)
            pending = nil
            writeError = nil
            storageErrorMessage = nil
        } catch { storageErrorMessage = Self.storageMessage(error) }
    }

    func configurationDidChange(version: Int? = nil) {
        let identity = ReadRequestIdentity.current(settings, version: version)
        guard identity != activeIdentity else { return }
        let changesScope = identity.scope != activeIdentity?.scope
        activeIdentity = identity
        cancelOperations()
        writeError = nil
        guard changesScope else { return }
        snapshot = nil
        isLastKnown = false
        lastSuccessfulUpdate = nil
        readError = nil
        cacheErrorMessage = nil
        pending = nil
        unreadableIntent = false
        storageErrorMessage = nil
        confirmedMutationIDs = []
        lastConfirmedReading = nil
        guard identity.scope != "unconfigured" else { readError = .readNotConfigured; return }
        do {
            if let cached = try cache.load(scope: identity.scope) {
                snapshot = cached.value
                lastSuccessfulUpdate = cached.savedAt
                isLastKnown = true
            }
        } catch { cacheErrorMessage = ReadSnapshotCacheError.unreadable.localizedDescription }
        do { pending = try persistence.load(scope: identity.scope) }
        catch { unreadableIntent = true; storageErrorMessage = Self.storageMessage(error) }
    }

    private func publish(_ state: BodyMassStatePayload, identity: ReadRequestIdentity) {
        let date = now()
        snapshot = state
        lastSuccessfulUpdate = date
        isLastKnown = false
        readError = nil
        do { try cache.save(state, at: date, scope: identity.scope); cacheErrorMessage = nil }
        catch { cacheErrorMessage = ReadSnapshotCacheError.cannotSave.localizedDescription }
    }

    private func cancelOperations() {
        lifecycleGeneration &+= 1
        readGeneration &+= 1
        writeGeneration &+= 1
        writeTask?.cancel()
        writeTask = nil
        isLoading = false
        isSaving = false
        isLastKnown = snapshot != nil
    }

    private func acceptsRead(_ owner: Int, _ identity: ReadRequestIdentity) -> Bool {
        isActive && !Task.isCancelled && readGeneration == owner
            && identity == activeIdentity && identity == .current(settings)
    }

    private func acceptsWrite(_ owner: Int, _ identity: ReadRequestIdentity) -> Bool {
        isActive && !Task.isCancelled && writeGeneration == owner
            && identity == activeIdentity && identity == .current(settings)
    }

    private static func safeError(_ error: any Error) -> BodyMassClientError {
        (error as? BodyMassClientError) ?? .transport
    }

    private static func storageMessage(_ error: any Error) -> String {
        (error as? PhoneBodyMassPersistenceError)?.localizedDescription
            ?? PhoneBodyMassPersistenceError.cannotSave.localizedDescription
    }
}
