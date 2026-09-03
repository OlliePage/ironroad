import Foundation

/// Shells out to `xcrun simctl` via `Foundation.Process` at run time —
/// never linked, and never imported by anything the QA targets need on
/// Linux, since `swift test` runs the whole package inside a Linux
/// container. Everything in this file compiles unconditionally there;
/// `Process` itself is part of Foundation on both platforms, and
/// `isAvailable` simply reports `false` when `/usr/bin/xcrun` (a Darwin-only
/// path) is absent, which it always will be on Linux — the CI-safe skip
/// this whole file exists to give `ResetCommand` and (Task 25) `push`.
///
/// Owns no decision about what is *safe* to touch on the simulator's disk —
/// only how to run `simctl` and read back its answer. `ResetCommand` decides
/// which container path to look under and whether what it finds there is
/// worth removing.
struct SimulatorTool: Sendable {

    /// Every path and name this type uses, so a caller can retune them
    /// without editing this type.
    struct Constants: Sendable, Equatable {
        var xcrunPath: String
        /// Relative to the app's own data container (what
        /// `appDataContainer(device:bundleID:)` returns) — where the phone
        /// app writes its Energy documents. Matches the design's own
        /// on-disk layout for `RecoveryEnergy` (`Sources/IronroadCore/RecoveryEnergy.swift`'s
        /// persisted shape), one directory below `Library/Application Support/Ironroad`.
        var energyDocumentsPath: String

        init(
            xcrunPath: String = "/usr/bin/xcrun",
            energyDocumentsPath: String = "Library/Application Support/Ironroad/RecoveryEnergy"
        ) {
            self.xcrunPath = xcrunPath
            self.energyDocumentsPath = energyDocumentsPath
        }

        static let `default` = Constants()
    }

    /// Why a `SimulatorTool` operation could not be carried out.
    enum ToolError: Error, CustomStringConvertible, Equatable {
        /// `xcrun` is not at `Constants.xcrunPath` — reachable only via a
        /// TOCTOU window between `isAvailable` reporting `true` and `run`
        /// actually launching the process (the binary was removed in
        /// between), since every real caller checks `isAvailable` first.
        case xcrunUnavailable
        /// `arguments` exited `status` with `stderr`, for a command whose
        /// caller has no more specific interpretation of failure than "this
        /// did not work" — unlike `appDataContainer`, whose own two expected
        /// failure shapes (app not installed, no device booted) are not
        /// reported through this case at all; see its own documentation.
        case commandFailed(arguments: [String], status: Int32, stderr: String)

        var description: String {
            switch self {
            case .xcrunUnavailable:
                return "xcrun is not available on this machine; this command needs Xcode."
            case let .commandFailed(arguments, status, stderr):
                let command = (["xcrun"] + arguments).joined(separator: " ")
                let trimmedStderr = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                return "`\(command)` failed (exit \(status))"
                    + (trimmedStderr.isEmpty ? "." : ": \(trimmedStderr)")
            }
        }
    }

    private let constants: Constants

    init(constants: Constants = .default) {
        self.constants = constants
    }

    /// Whether `xcrun` exists on this machine at all — checked once, up
    /// front, by every caller (`ResetCommand`, Task 25's `push`) before
    /// attempting anything simulator-shaped, so "no Xcode here" prints one
    /// clear, defined skip rather than surfacing however `Process` happens
    /// to fail when told to launch a path that is not there.
    static var isAvailable: Bool {
        FileManager.default.fileExists(atPath: Constants.default.xcrunPath)
    }

    /// Runs `xcrun <arguments>`, waits for it to exit, and hands back its
    /// raw exit status, stdout and stderr — undecoded, uninterpreted.
    /// Deliberately does **not** throw for a non-zero exit status: what a
    /// given non-zero status *means* differs by which `simctl` subcommand
    /// was run (`appDataContainer` treats one as an expected, silent
    /// "nothing there"; `push` treats the same shape as a genuine failure),
    /// so only a caller that knows which subcommand it invoked can decide
    /// that. Throws only `.xcrunUnavailable` (`xcrun` vanished between
    /// `isAvailable` and this call) or lets `Process.run()`'s own error
    /// through unmodified if the process could not be launched at all.
    func run(_ arguments: [String]) throws -> (status: Int32, stdout: String, stderr: String) {
        guard FileManager.default.fileExists(atPath: constants.xcrunPath) else {
            throw ToolError.xcrunUnavailable
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: constants.xcrunPath)
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        try process.run()

        // Read before waiting: a child writing more than the pipe buffer
        // holds (64 KiB on Darwin) would otherwise block on a full pipe
        // while this process is blocked in `waitUntilExit()`, deadlocking
        // both. `readDataToEndOfFile()` drains the pipe as the child
        // writes, so no output volume can wedge this call.
        let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        return (
            process.terminationStatus,
            String(decoding: stdoutData, as: UTF8.self),
            String(decoding: stderrData, as: UTF8.self)
        )
    }

    /// `xcrun simctl get_app_container <device> <bundleID> data` — the
    /// booted simulator's own on-disk data container for the app, or `nil`
    /// when there is none to find. `simctl` exits non-zero for exactly two
    /// realistic reasons here — the named app is not installed on that
    /// device, or no device matching `device` is booted at all — and for
    /// both this returns `nil` rather than throwing, matching this method's
    /// own documented contract (a defined skip, not a failure) rather than
    /// pattern-matching `stderr` text Apple does not guarantee to keep
    /// stable across Xcode releases. A non-zero exit here can have no other
    /// realistic cause: `get_app_container` takes no argument this method
    /// does not already control, so there is no third failure shape for a
    /// caller to lose visibility into.
    func appDataContainer(device: String, bundleID: String) throws -> URL? {
        let result = try run(["simctl", "get_app_container", device, bundleID, "data"])
        guard result.status == 0 else {
            return nil
        }

        let path = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else {
            return nil
        }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    /// `xcrun simctl push <device> [bundleID] <payload>` — delivers a push
    /// notification payload to the simulator. `bundleID` is optional exactly
    /// as `simctl push` itself makes it optional: a payload's own `aps`
    /// dictionary can carry the target bundle ID that a JSON push file
    /// exported from Xcode already includes, in which case a caller passes
    /// `nil` here rather than repeating it.
    ///
    /// Unlike `appDataContainer`, a non-zero exit here has no defined
    /// "nothing to do" interpretation — Task 25's `push` command exists
    /// specifically to deliver a payload, so any failure to do that is a
    /// genuine one, thrown as `.commandFailed`.
    func push(device: String, bundleID: String?, payload: URL) throws {
        var arguments = ["simctl", "push", device]
        if let bundleID {
            arguments.append(bundleID)
        }
        arguments.append(payload.path)

        let result = try run(arguments)
        guard result.status == 0 else {
            throw ToolError.commandFailed(arguments: arguments, status: result.status, stderr: result.stderr)
        }
    }
}
