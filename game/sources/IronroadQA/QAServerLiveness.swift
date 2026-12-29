import Foundation

/// The pidfile a running QA server writes to its own data directory at
/// boot, and removes on a clean shutdown — `<dataDirectory>/<QAServerConfiguration.Defaults.pidFileName>`,
/// `server.pid` by default.
public struct QAServerPidFile: Codable, Equatable, Sendable {
    /// The server process's own process ID, as `ProcessInfo.processInfo.processIdentifier`
    /// read it at boot.
    public var processID: Int32
    /// The port the server actually bound — read from `QAServerConfiguration.port`
    /// at the point the pidfile is written, never from anything a caller
    /// merely *configured* it to try.
    public var port: Int

    public init(processID: Int32, port: Int) {
        self.processID = processID
        self.port = port
    }
}

/// What reading `server.pid` found — injected by the caller exactly the way
/// `QAResetPlan.refusalReason(for:listing:)` injects `DirectoryListing`, so
/// "the file does not exist" and "the file exists but could not be read" are
/// two distinct facts rather than one `nil` conflating them (the same
/// three-valued shape `QAResetPlan.DirectoryListing` already uses for a data
/// directory's own contents, for the identical reason).
public enum QAServerPidFileRead: Equatable, Sendable {
    case doesNotExist
    case contents(Data)
    case unreadable
}

/// What `server.pid` says about the QA server for a given data directory —
/// used to compose a nicer refusal message when `reset`'s authoritative
/// check (`QADatabaseLock`) refuses, and, since Task 24's fix round (H4),
/// also consulted directly, *before* `QADatabaseLock` ever runs, as a
/// cheap, read-only early refusal when it unambiguously names a live
/// process. That early check can never turn an unsafe deletion into one
/// `reset` goes on to perform: it has no `.knownSafe`-equivalent case that
/// lets deletion proceed, only `.running`, and `.running` always refuses
/// before `QADatabaseLock` is reached at all. Every other reading —
/// `.notRunning`, `.staleFile`, `.malformed`, `.unreadable` — defers to
/// `QADatabaseLock` exactly as before this type gained an early-refusal
/// role at all. So this type still cannot vouch for safety, only add an
/// extra, narrower way to refuse ahead of the one check that can. See its
/// own history below for why it was never made the authority itself.
///
/// **This was `reset`'s authoritative gate for one round, and stopped being
/// one.** Two attempts to infer liveness from a written artefact both failed
/// for the same structural reason — an artefact is a proxy for the fact that
/// matters, and can be wrong about that fact independently of it:
/// - Round 1 probed a URL derived from configuration. A missing TLS trust
///   file, a `PORT` moved inside `qa.env`, an inline `PORT` at server start
///   that took precedence in the *server's own* environment while a
///   different process read a stale value from `qa.env`, and a stale
///   explicit `QA_SERVER_URL` all defeated it in turn.
/// - Round 2 replaced the probe with this pidfile, reasoning that the server
///   writing its own, real process ID removes the guessing. It does, for
///   identity — but not for the *write* itself: starting the same server
///   command twice writes a *second* pidfile naming the *second*
///   (about-to-fail) process, silently overwriting the first, still-live
///   server's entry before either process knows whether the second attempt
///   will even succeed. When the second process then fails to bind and
///   cleans up after itself, "this file still names me" is trivially true —
///   there was nothing else it could name by then — and the file the still-
///   running first server needed disappears anyway.
///
/// `QADatabaseLock` answers the actual question ("can I take an exclusive
/// hold on the database") directly, which has no equivalent write-time
/// clobbering hazard: there is no separate artefact for a second process to
/// overwrite. This type mainly survives because naming a real pid and port
/// in a refusal message is a nicer thing to show an operator than "the
/// database is locked" alone — a `server.pid` that is missing, stale,
/// unreadable, or simply mistaken (per the clobbering hazard above)
/// degrades this to a blander message, never to a wrong safety decision.
/// Its second role, the early refusal, cannot be wrong the same way either:
/// the clobbering hazard can make a live server's pidfile go missing or
/// name the wrong process, which only means the early check stays silent
/// and `QADatabaseLock` is asked instead — never that a `server.pid`
/// mistakenly claims liveness for a server that has actually stopped.
public enum QAServerLiveness: Equatable, Sendable, CustomStringConvertible {
    /// `server.pid` names a process that is still alive.
    case running(pid: Int32, port: Int)
    /// `server.pid` does not exist.
    case notRunning
    /// `server.pid` exists, but the process it names is not alive — most
    /// often an unclean shutdown (`kill -9`, a crash, a hard power loss)
    /// left it behind, though the write-time clobbering hazard this type's
    /// own documentation describes can produce the same shape for a
    /// different reason.
    case staleFile(pid: Int32, port: Int)
    /// `server.pid` exists but could not be parsed as a `QAServerPidFile`.
    case malformed
    /// `server.pid` exists but could not be read at all (a permissions
    /// problem, most concretely) — distinct from `.notRunning`, per the
    /// same "could not tell is not the same as confirmed absent" rule
    /// `QAResetPlan.DirectoryListing.unreadable` applies to a data
    /// directory's own contents. Harmless here, since this type never
    /// gates anything: the practical effect is only a blander message.
    case unreadable

    public var description: String {
        switch self {
        case let .running(pid, port):
            return "the QA server (pid \(pid), port \(port)) is running"
        case .notRunning:
            return "no server.pid was found"
        case let .staleFile(pid, port):
            return "server.pid names pid \(pid) (port \(port)), which is not running"
        case .malformed:
            return "server.pid exists but could not be read as a valid pidfile"
        case .unreadable:
            return "server.pid exists but could not be read"
        }
    }

    /// Pure decision: given what reading `server.pid` found, and a way to
    /// ask whether a given process ID is alive, decide what the file says.
    ///
    /// `isAlive` is injected the same way `QAServerConfiguration.fromEnvironment`
    /// injects `fileExists`, so this stays a pure function a test can drive
    /// without a real process table. A real caller passes
    /// `kill(pid, 0) == 0 || errno == EPERM` — `ESRCH` means the process
    /// does not exist, and any other outcome (including `EPERM`, which
    /// means a process with that ID exists but is owned by someone else)
    /// means it does.
    public static func interpret(pidFileRead: QAServerPidFileRead, isAlive: (Int32) -> Bool) -> QAServerLiveness {
        switch pidFileRead {
        case .doesNotExist:
            return .notRunning
        case .unreadable:
            return .unreadable
        case .contents(let data):
            guard let file = try? JSONDecoder().decode(QAServerPidFile.self, from: data) else {
                return .malformed
            }
            return isAlive(file.processID)
                ? .running(pid: file.processID, port: file.port)
                : .staleFile(pid: file.processID, port: file.port)
        }
    }
}
