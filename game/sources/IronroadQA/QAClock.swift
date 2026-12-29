import Foundation

/// The wall clock plus a persisted offset. Shifted, never frozen: between
/// commands it advances at the wall clock's rate, so a QA server that has
/// been told "you are two months in the future" keeps living two months in
/// the future rather than sitting at one frozen instant.
///
/// The offset survives a restart by being written to `stateFile` on every
/// change, so a QA server that has simulated months of training does not
/// jump backwards under rows a store already wrote against the shifted
/// clock — `RecoveryEnergy` tolerates a clock moving backwards safely, but a
/// restart silently discarding a simulated shift is a diagnosability trap
/// worth avoiding outright.
public final class QAClock: @unchecked Sendable {

    /// Why a `QAClock` operation could not be carried out.
    public enum ClockError: Error, Equatable, CustomStringConvertible {
        /// `advance(by:)` or `set(to:)` was asked to move the clock to
        /// `requested`, which is earlier than `current`.
        case wouldMoveBackwards(current: Date, requested: Date)
        /// `advance(by:)` was given a value that is not a finite number of
        /// seconds (for example `.infinity` or `.nan`).
        case invalidSeconds(Double)
        /// `stateFile` exists but could not be read back as the persisted
        /// clock state.
        case unreadableState(path: String, reason: String)

        public var description: String {
            switch self {
            case let .wouldMoveBackwards(current, requested):
                return "the clock cannot move backwards: it is currently \(current) "
                    + "and \(requested) is earlier"
            case let .invalidSeconds(seconds):
                return "\(seconds) is not a valid number of seconds to advance by"
            case let .unreadableState(path, reason):
                return "could not read the clock state at \(path): \(reason)"
            }
        }
    }

    /// The persisted state file's shape: `{"offsetSeconds": <Double>}`. A
    /// dedicated type rather than a bare dictionary, so the one JSON key in
    /// the whole format is spelled once, as this property's name, rather
    /// than repeated as a string literal at every read and write site.
    private struct PersistedState: Codable {
        var offsetSeconds: TimeInterval
    }

    /// The file `QAClock` persists its offset to. Public so a caller can
    /// show it, for example when listing what a QA server's `tools/qa/data`
    /// directory holds.
    public let stateFile: URL

    private let wallClock: @Sendable () -> Date
    private let lock = NSLock()
    private var storedOffsetSeconds: TimeInterval

    /// Loads the offset from `stateFile` if present. A missing file is
    /// offset 0 and is written immediately, so the file exists from first
    /// boot and `ls tools/qa/data` always shows the clock's state. A file that
    /// exists but cannot be read, or cannot be decoded as the persisted
    /// state shape, throws `.unreadableState` rather than silently
    /// resetting to offset 0 — a corrupted clock file must be noticed, not
    /// papered over.
    public init(stateFile: URL, wallClock: @escaping @Sendable () -> Date = Date.init) throws {
        self.stateFile = stateFile
        self.wallClock = wallClock

        if FileManager.default.fileExists(atPath: stateFile.path) {
            let data: Data
            do {
                data = try Data(contentsOf: stateFile)
            } catch {
                throw ClockError.unreadableState(path: stateFile.path, reason: String(describing: error))
            }
            let loaded: TimeInterval
            do {
                loaded = try JSONDecoder().decode(PersistedState.self, from: data).offsetSeconds
            } catch {
                throw ClockError.unreadableState(path: stateFile.path, reason: String(describing: error))
            }
            // By induction over this type's own API the offset can only ever
            // be finite and >= 0 (`init` sets 0; `advance` adds a value
            // guarded >= 0; `set` computes `instant - wallNow` where
            // `instant >= wallNow + offset`). Anything else in the file is
            // definitionally corruption — most plausibly a hand edit of the
            // plain-text `tools/qa/data/clock.json` — and must be noticed rather
            // than silently adopted.
            guard loaded.isFinite, loaded >= 0 else {
                throw ClockError.unreadableState(
                    path: stateFile.path,
                    reason: "offsetSeconds \(loaded) is not a finite, non-negative number of seconds"
                )
            }
            self.storedOffsetSeconds = loaded
        } else {
            self.storedOffsetSeconds = 0
            try Self.persist(offsetSeconds: 0, to: stateFile)
        }
    }

    /// The offset currently added to the wall clock, in seconds.
    public var offsetSeconds: TimeInterval {
        lock.lock()
        defer { lock.unlock() }
        return storedOffsetSeconds
    }

    /// The wall clock plus the persisted offset, read fresh on every call.
    public func current() -> Date {
        lock.lock()
        defer { lock.unlock() }
        return wallClock().addingTimeInterval(storedOffsetSeconds)
    }

    /// The closure handed to every store, service and router, so production
    /// wiring and QA wiring differ only in which clock this closure reads.
    public var now: @Sendable () -> Date {
        { [self] in self.current() }
    }

    /// Adds `seconds` (>= 0, finite) to the offset and persists the result
    /// atomically. `advance(by: 0)` is allowed — a caller may want the
    /// side effects of the surrounding route (for example a recovery sweep)
    /// without actually moving the clock.
    @discardableResult
    public func advance(by seconds: TimeInterval) throws -> Date {
        guard seconds.isFinite else {
            throw ClockError.invalidSeconds(seconds)
        }

        lock.lock()
        defer { lock.unlock() }

        let wallNow = wallClock()
        let currentInstant = wallNow.addingTimeInterval(storedOffsetSeconds)

        guard seconds >= 0 else {
            throw ClockError.wouldMoveBackwards(
                current: currentInstant,
                requested: currentInstant.addingTimeInterval(seconds)
            )
        }

        let newOffsetSeconds = storedOffsetSeconds + seconds
        try Self.persist(offsetSeconds: newOffsetSeconds, to: stateFile)
        storedOffsetSeconds = newOffsetSeconds
        return wallNow.addingTimeInterval(newOffsetSeconds)
    }

    /// Sets the offset so `current()` equals `instant` at the moment this
    /// call is made; refuses to go backwards, leaving both the in-memory
    /// offset and the state file untouched.
    @discardableResult
    public func set(to instant: Date) throws -> Date {
        lock.lock()
        defer { lock.unlock() }

        let wallNow = wallClock()
        let currentInstant = wallNow.addingTimeInterval(storedOffsetSeconds)

        guard instant >= currentInstant else {
            throw ClockError.wouldMoveBackwards(current: currentInstant, requested: instant)
        }

        let newOffsetSeconds = instant.timeIntervalSince(wallNow)
        try Self.persist(offsetSeconds: newOffsetSeconds, to: stateFile)
        storedOffsetSeconds = newOffsetSeconds
        return instant
    }

    /// Writes `offsetSeconds` to `stateFile` atomically, creating the
    /// parent directory first so the very first write (from `init`) does
    /// not require `tools/qa/data` to already exist.
    private static func persist(offsetSeconds: TimeInterval, to stateFile: URL) throws {
        try FileManager.default.createDirectory(
            at: stateFile.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let data = try JSONEncoder().encode(PersistedState(offsetSeconds: offsetSeconds))
        try data.write(to: stateFile, options: .atomic)
    }
}
