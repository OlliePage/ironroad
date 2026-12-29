import Foundation
import HevyKit
import IronroadCore
import Logging

/// Where a player's routines are read from, and a tag for that one Hevy account.
public struct HevyRoutineSource: Sendable {
    public let tag: String
    public let fetch: XPForecastService.FetchLibrary

    public init(tag: String, fetch: @escaping XPForecastService.FetchLibrary) {
        self.tag = tag
        self.fetch = fetch
    }
}

/// Every player's own Hevy: takes a key, forgets it, and hands out the calls
/// made with it (`docs/superpowers/plans/2026-12-22-next-features/hevykey.md`).
///
/// A key is only ever here, in `HevyKeyVault`'s hands and in the calls made with
/// it. Everything else is given calls and never a key, and nothing here logs
/// more than whose key it was. The owner is not among them: their key is the
/// server's `HEVY_API_KEY`, and their Hevy is read as it always was.
public actor HevyConnections {
    public typealias MakeCalls = @Sendable (HevyKey) -> HevyCalls
    /// The exercise list one player sees, renewed from their own Hevy.
    public typealias MakeTemplates = @Sendable (UserID, @escaping HevyCalls.FetchExerciseTemplates) -> any ExerciseTemplateProviding

    /// Everything that reads one player's Hevy with one key.
    struct Reader: Sendable {
        let user: UserID
        let line: HevyLine
        let calls: HevyCalls
        let templates: any ExerciseTemplateProviding
        fileprivate let fingerprint: String
    }

    /// What is to be done for each player who has given a key.
    enum Due: Sendable {
        case read(Reader)
        /// Hevy refused it a day ago or more.
        case tryAgain(UserID)
    }

    static let triesAllowed = 5
    static let triesWindow: TimeInterval = 10 * 60
    static let refusedKeyInterval: TimeInterval = 24 * 60 * 60

    private let store: any HevyConnectionStore
    private let vault: HevyKeyVault
    private let ownersFingerprint: String?
    private let makeCalls: MakeCalls
    private let makeTemplates: MakeTemplates
    private let now: @Sendable () -> Date
    private let logger: Logger

    private var readers: [UserID: Reader] = [:]
    private var tries: [UserID: [Date]] = [:]
    /// Whose key would not open, so that it is said once.
    private var unreadable: Set<UserID> = []

    /// Something changed, so `HevyPlayersService` should look now.
    nonisolated let changes: AsyncStream<Void>
    private nonisolated let changed: AsyncStream<Void>.Continuation

    /// - Parameter ownersKey: Only to know it again if a player gives it. Nil
    ///   where the owner has no Hevy.
    public init(store: any HevyConnectionStore, vault: HevyKeyVault, ownersKey: String?, makeCalls: @escaping MakeCalls,
                makeTemplates: @escaping MakeTemplates, now: @escaping @Sendable () -> Date = Date.init,
                logger: Logger = Logger(label: "ironroad.hevy-connections")) {
        self.store = store
        self.vault = vault
        self.ownersFingerprint = ownersKey.flatMap { HevyKey($0) }.map(vault.fingerprint(of:))
        self.makeCalls = makeCalls
        self.makeTemplates = makeTemplates
        self.now = now
        self.logger = logger
        (changes, changed) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    nonisolated func lookAgain() { changed.yield() }

    // MARK: What a player asks

    public func status(for user: UserID) async throws -> HevyConnectionPayload {
        guard user != .owner else { return HevyConnectionPayload(state: .server) }
        guard let kept = try await store.connection(for: user) else { return HevyConnectionPayload(state: .notConnected) }
        return HevyConnectionPayload(state: reader(for: kept) == nil ? .refused : .connected, connectedAt: kept.connectedAt)
    }

    /// Tries the key with one small read, and keeps it only if Hevy takes it.
    /// - Throws: `HevyConnectionRefusal`, and then nothing was changed.
    public func connect(_ pasted: String, for user: UserID) async throws -> HevyConnectionPayload {
        guard user != .owner else { throw HevyConnectionRefusal.ownersIsASetting }
        guard let key = HevyKey(pasted) else { throw HevyConnectionRefusal.notAKey }
        guard mayTry(user) else { throw HevyConnectionRefusal.tooMany }
        let fingerprint = vault.fingerprint(of: key)
        guard fingerprint != ownersFingerprint else { throw HevyConnectionRefusal.inUse }

        let newest: HevyWorkout?
        do {
            newest = try await makeCalls(key).newestWorkout()
        } catch HevyError.unauthorised {
            throw HevyConnectionRefusal.refusedByHevy
        } catch let cancellation as CancellationError {
            throw cancellation
        } catch {
            logger.warning("Hevy did not answer when a player gave a key", metadata: Self.whose(user))
            throw HevyConnectionRefusal.hevyNotAnswering
        }

        let kept: HevyConnection
        do {
            kept = try await store.save(
                sealedKey: try vault.seal(key, for: user), fingerprint: fingerprint,
                newestWorkoutIDs: [newest?.id].compactMap { $0 }, at: now(), for: user)
        } catch is HevyConnectionInUse {
            throw HevyConnectionRefusal.inUse
        }
        // One that had been refused starts again too, so its old line goes.
        if let old = readers[user], old.fingerprint != kept.fingerprint || old.line.wasRefused { forget(user) }
        unreadable.remove(user)
        lookAgain()
        logger.info("A player connected their own Hevy", metadata: Self.whose(user))
        return HevyConnectionPayload(state: .connected, connectedAt: kept.connectedAt, newest: newest.flatMap(Self.summary))
    }

    /// The key is gone when this returns. What it already brought in stays.
    public func disconnect(_ user: UserID) async throws -> HevyConnectionPayload {
        guard user != .owner else { throw HevyConnectionRefusal.ownersIsASetting }
        try await store.delete(for: user)
        forget(user)
        lookAgain()
        logger.info("A player took their Hevy key back, if they had given one", metadata: Self.whose(user))
        return HevyConnectionPayload(state: .notConnected)
    }

    private func mayTry(_ user: UserID) -> Bool {
        let instant = now()
        let recent = tries[user, default: []].filter { instant.timeIntervalSince($0) < Self.triesWindow }
        guard recent.count < Self.triesAllowed else {
            tries[user] = recent
            return false
        }
        tries[user] = recent + [instant]
        return true
    }

    private static func summary(_ workout: HevyWorkout) -> HevyConnectionPayload.Newest? {
        guard let title = workout.title, let endedAt = workout.endDate else { return nil }
        return .init(title: String(title.prefix(120)), endedAt: endedAt)
    }

    // MARK: What the server reads

    /// Nil for a player who has given no key. A key that is refused or cannot be
    /// read gives the answer Hevy would, without asking it.
    public func routines(for user: UserID) async throws -> HevyRoutineSource? {
        guard user != .owner, let kept = try await store.connection(for: user) else { return nil }
        guard let reader = reader(for: kept) else {
            return HevyRoutineSource(tag: kept.fingerprint, fetch: { _ in throw HevyError.unauthorised(status: 401) })
        }
        return HevyRoutineSource(tag: kept.fingerprint, fetch: reader.calls.routineLibrary)
    }

    /// Nil for anyone whose own Hevy cannot be read, who sees the list as it was
    /// last saved.
    public func templates(for user: UserID) async throws -> (any ExerciseTemplateProviding)? {
        guard user != .owner, let kept = try await store.connection(for: user) else { return nil }
        return reader(for: kept)?.templates
    }

    /// One workout, read with whatever key the player has now: their queue
    /// outlives any one of them.
    func workout(_ id: String, for user: UserID) async throws -> HevyWorkout {
        guard user != .owner, let kept = try await store.connection(for: user), let reader = reader(for: kept) else {
            throw HevyError.unauthorised(status: 401)
        }
        return try await reader.calls.workout(id)
    }

    func due() async throws -> [Due] {
        let kept = try await store.connections()
        for (user, reader) in readers where !kept.contains(where: { $0.user == user && $0.fingerprint == reader.fingerprint }) {
            forget(user)
        }
        return kept.compactMap { connection in
            if let reader = reader(for: connection) { return .read(reader) }
            guard connection.state == .refused,
                  now().timeIntervalSince(connection.checkedAt) >= Self.refusedKeyInterval else { return nil }
            return .tryAgain(connection.user)
        }
    }

    /// Whether Hevy takes a key it had refused. One call, whatever comes of it,
    /// and then not another for a day.
    func tryAgain(_ user: UserID) async throws {
        guard let kept = try await store.connection(for: user), kept.state == .refused,
              let key = vault.open(kept.sealedKey, for: user) else { return }
        var state = HevyConnection.State.refused
        do {
            _ = try await makeCalls(key).newestWorkout()
            state = .connected
        } catch let cancellation as CancellationError {
            throw cancellation
        } catch {}
        try await store.note(state, fingerprint: kept.fingerprint, at: now(), for: user)
        guard state == .connected else { return }
        forget(user)
        lookAgain()
        logger.info("Hevy takes a player's key again", metadata: Self.whose(user))
    }

    /// The one reader of this connection, made the first time it is asked for.
    /// Nil when the key is refused or does not open.
    private func reader(for kept: HevyConnection) -> Reader? {
        guard kept.state == .connected else { return nil }
        let (user, fingerprint) = (kept.user, kept.fingerprint)
        if let reader = readers[user], reader.fingerprint == fingerprint, !reader.line.isClosed { return reader }
        guard let key = vault.open(kept.sealedKey, for: user) else {
            if unreadable.insert(user).inserted {
                logger.warning("A player's Hevy key does not open with this server's secret, so they have to give it again",
                               metadata: Self.whose(user))
            }
            return nil
        }
        forget(user)
        let line = HevyLine(
            isTheirs: { [store] in try await store.connection(for: user)?.fingerprint == fingerprint },
            refused: { [weak self] in await self?.refused(user, fingerprint: fingerprint) }, now: now)
        let calls = makeCalls(key).on(line)
        let reader = Reader(user: user, line: line, calls: calls, templates: makeTemplates(user, calls.exerciseTemplates),
                            fingerprint: fingerprint)
        readers[user] = reader
        return reader
    }

    private func forget(_ user: UserID) { readers.removeValue(forKey: user)?.line.close() }

    private func refused(_ user: UserID, fingerprint: String) async {
        logger.warning("Hevy turned away a player's own key, so theirs is not read until it takes it", metadata: Self.whose(user))
        do {
            try await store.note(.refused, fingerprint: fingerprint, at: now(), for: user)
        } catch {
            logger.error("Could not record that a player's Hevy key was refused", metadata: Self.whose(user))
        }
        lookAgain()
    }

    private static func whose(_ user: UserID) -> Logger.Metadata { ["account": .string(user.rawValue)] }
}

extension HevyConnectionRefusal: Error {}
