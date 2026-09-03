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

/// Whether the QA server for a given data directory is still running —
/// decided from `server.pid`'s own presence and contents, never inferred
/// from configuration.
///
/// This exists because every attempt to *infer* liveness from a probed URL
/// was defeated by a new way the CLI's resolved server address could
/// disagree with wherever the real server process actually bound (Task 24
/// review, Critical 1 — two rounds):
/// - a `QA_TLS_CERTIFICATE` pointing at a file that does not exist made the
///   probe fail without proving anything about whether the server was up;
/// - a `PORT` moved inside `qa.env` (a recognised variable there) left the
///   CLI probing the built-in default while the real server had moved;
/// - an **inline** `PORT` at server start (`PORT=8445 ironroad-qa-server`)
///   took precedence in the *server's own* process environment while
///   `qa.env` still said `PORT=8444` and the CLI's merged environment,
///   built from a *different* process environment, read that stale value —
///   the server and the CLI are two separate processes merging the same
///   file into two different starting environments, so no single "the
///   merged environment" exists for both to agree on;
/// - a stale, explicit `QA_SERVER_URL` pointing anywhere unreachable let a
///   probe report "not reachable" while a real server answered on the
///   correct, un-probed address.
///
/// All four share one root cause: deriving an address to *ask* from
/// configuration, then treating "nothing answered at that address" as proof
/// of "nothing is running". No amount of refining that inference closes the
/// class, because the inference itself is the defect — the address a probe
/// asks and the address a server actually bound are two independently
/// configurable things with no structural link between them.
///
/// `server.pid` has no such gap: the server for a given data directory is
/// the only process that ever writes to this exact path inside it, and it
/// writes its own, real process ID — not a value read from configuration.
/// `reset` reads that file and asks the operating system's own process
/// table whether the named process is alive (`kill(pid, 0)`), which is a
/// question about reality rather than about what any environment variable
/// claims.
public enum QAServerLiveness: Equatable, Sendable, CustomStringConvertible {
    /// `server.pid` names a process that is still alive.
    case running(pid: Int32, port: Int)
    /// `server.pid` does not exist — the server was never started against
    /// this data directory, or it shut down cleanly (which removes the
    /// file).
    case notRunning
    /// `server.pid` exists, but the process it names is not alive — an
    /// unclean shutdown (`kill -9`, a crash, a hard power loss) left it
    /// behind without removing it. Distinct from `.notRunning` so a caller
    /// can note that it found — and is about to delete — a stale file,
    /// rather than staying silent about it.
    case staleFile(pid: Int32, port: Int)
    /// `server.pid` exists but could not be parsed as a `QAServerPidFile`.
    /// Never treated as safe: this rig is the only writer of this file, so
    /// a value it cannot decode is a state worth an operator's attention,
    /// not a guess this type should make on its own — the same "could not
    /// tell is never confirmed safe" rule `QAResetPlan.DirectoryListing.unreadable`
    /// already applies to an unreadable data directory.
    case malformed

    public var description: String {
        switch self {
        case let .running(pid, port):
            return "the QA server (pid \(pid), port \(port)) is running"
        case .notRunning:
            return "no server.pid was found"
        case let .staleFile(pid, port):
            return "server.pid names pid \(pid) (port \(port)), which is not running — "
                + "left behind by an unclean shutdown"
        case .malformed:
            return "server.pid exists but could not be read as a valid pidfile"
        }
    }

    /// Pure decision: given `server.pid`'s raw contents (`nil` if the file
    /// does not exist) and a way to ask whether a given process ID is
    /// alive, decide the server's liveness.
    ///
    /// `isAlive` is injected the same way `QAServerConfiguration.fromEnvironment`
    /// injects `fileExists`, so this stays a pure function a test can drive
    /// without a real process table. A real caller passes
    /// `kill(pid, 0) == 0 || errno == EPERM` — `ESRCH` means the process
    /// does not exist, and any other outcome (including `EPERM`, which
    /// means a process with that ID exists but is owned by someone else)
    /// means it does.
    public static func interpret(pidFileContents: Data?, isAlive: (Int32) -> Bool) -> QAServerLiveness {
        guard let pidFileContents else {
            return .notRunning
        }
        guard let file = try? JSONDecoder().decode(QAServerPidFile.self, from: pidFileContents) else {
            return .malformed
        }
        return isAlive(file.processID)
            ? .running(pid: file.processID, port: file.port)
            : .staleFile(pid: file.processID, port: file.port)
    }
}
