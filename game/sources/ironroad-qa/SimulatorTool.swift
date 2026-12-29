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
        /// app writes its Energy documents. Matches the on-disk layout
        /// `app/sources/iOS/RecoveryEnergyPersistence.swift` actually writes to,
        /// one directory below `Library/Application Support/Ironroad`.
        var energyDocumentsPath: String

        /// How long `run` waits for `xcrun` to finish before giving up on
        /// it. Simulator commands normally complete in well under a second;
        /// this is a backstop against a wedged CoreSimulator daemon, not a
        /// tuning knob for ordinary use. Every caller of `run` (`reset`'s
        /// Step 4, Task 25's `push`) treats a timeout as a failure it can
        /// recover from — a stuck simulator must not hang `reset` forever,
        /// especially since by Step 4 the database has already been
        /// deleted.
        var commandTimeoutSeconds: Double

        init(
            xcrunPath: String = "/usr/bin/xcrun",
            energyDocumentsPath: String = "Library/Application Support/Ironroad/RecoveryEnergy",
            commandTimeoutSeconds: Double = 30
        ) {
            self.xcrunPath = xcrunPath
            self.energyDocumentsPath = energyDocumentsPath
            self.commandTimeoutSeconds = commandTimeoutSeconds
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
        /// `arguments` did not finish within `Constants.commandTimeoutSeconds`.
        /// `terminate()` was sent to the child, but this type does not wait
        /// to confirm it actually exited — see `run`'s own documentation
        /// for why.
        case timedOut(arguments: [String], seconds: Double)

        var description: String {
            switch self {
            case .xcrunUnavailable:
                return "xcrun is not available on this machine; this command needs Xcode."
            case let .commandFailed(arguments, status, stderr):
                let command = (["xcrun"] + arguments).joined(separator: " ")
                let trimmedStderr = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                return "`\(command)` failed (exit \(status))"
                    + (trimmedStderr.isEmpty ? "." : ": \(trimmedStderr)")
            case let .timedOut(arguments, seconds):
                let command = (["xcrun"] + arguments).joined(separator: " ")
                return "`\(command)` did not finish within \(Int(seconds))s; the simulator may be "
                    + "stuck. Try `xcrun simctl shutdown all` or restarting Simulator."
            }
        }
    }

    /// A plain mutable box for one pipe's accumulated output, read and
    /// written from exactly one background queue and read again from the
    /// caller's thread only after `DispatchGroup.wait` has returned for
    /// that queue's `leave()` — which establishes a happens-before edge, so
    /// the final read in `run` below is never racing the write. `@unchecked`
    /// because that guarantee is a property of how this type is used
    /// (always paired with the same `DispatchGroup`), not something the
    /// compiler can see from `Data`'s own (non-Sendable) shape.
    private final class PipeReadResult: @unchecked Sendable {
        var data = Data()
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
    /// that. Throws `.xcrunUnavailable` (`xcrun` vanished between
    /// `isAvailable` and this call), `.timedOut` (see below), or lets
    /// `Process.run()`'s own error through unmodified if the process could
    /// not be launched at all.
    ///
    /// Reads both pipes **concurrently**, on two background queues, rather
    /// than draining one with `readDataToEndOfFile()` before starting the
    /// other. The sequential form deadlocks: a child that writes enough to
    /// fill one pipe's OS buffer (64 KiB on Darwin) before it is done with
    /// the other blocks inside its own `write()` until something reads that
    /// pipe — but this process, still waiting for the FIRST pipe to reach
    /// EOF, never gets there. Reproduced live (Task 24 review, Important 4):
    /// a child writing >64 KiB to stderr before touching stdout hung the
    /// previous, sequential version of this method indefinitely; the
    /// concurrent version below drained both and returned normally. An
    /// earlier version of this doc comment claimed the sequential reads
    /// could not be wedged by output volume — that claim was false, and
    /// this is the fix for what it got wrong, not a restatement of it.
    ///
    /// Bounded by `constants.commandTimeoutSeconds`: if both pipes have not
    /// reached EOF by the deadline, `terminate()` is sent to the child and
    /// `.timedOut` is thrown. This does not wait to confirm the child
    /// actually exits — `Process` reaps it independently of whether this
    /// method calls `waitUntilExit()` — because a process wedged badly
    /// enough to blow through the timeout in the first place is not a
    /// process this method should risk blocking on a second time.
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

        let stdoutResult = PipeReadResult()
        let stderrResult = PipeReadResult()
        let group = DispatchGroup()

        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            stdoutResult.data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            stderrResult.data = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        guard group.wait(timeout: .now() + constants.commandTimeoutSeconds) == .success else {
            process.terminate()
            throw ToolError.timedOut(arguments: arguments, seconds: constants.commandTimeoutSeconds)
        }

        process.waitUntilExit()

        return (
            process.terminationStatus,
            String(decoding: stdoutResult.data, as: UTF8.self),
            String(decoding: stderrResult.data, as: UTF8.self)
        )
    }

    /// `xcrun simctl get_app_container <device> <bundleID> data` — the
    /// booted simulator's own on-disk data container for the app, or `nil`
    /// when there is none to find. `simctl` exits non-zero here for two
    /// realistic reasons — the named app is not installed on that device, or
    /// no device matching `device` is booted at all — and for both this
    /// returns `nil` rather than throwing, matching this method's own
    /// documented contract (a defined skip, not a failure) rather than
    /// pattern-matching `stderr` text Apple does not guarantee to keep
    /// stable across Xcode releases.
    ///
    /// This exit code alone does not distinguish those two reasons from
    /// each other, or from a third, genuinely unexpected `simctl` failure —
    /// `"No devices are booted."` and `"Invalid device: …"` have been
    /// observed sharing the same exit status (Task 24 review, Important 5).
    /// A caller that needs to tell "nothing to check" apart from "something
    /// worth reporting went wrong while a device WAS booted" should call
    /// `hasBootedDevice()` first, rather than trying to read that
    /// distinction out of this method's own `nil`.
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

    /// `xcrun simctl list devices booted -j` — whether at least one
    /// simulator is currently booted, independent of any particular app.
    ///
    /// Exists so `reset`'s own reporting (`ResetCommand.reportSimulatorReset`)
    /// can tell "no device is booted, there was never anything to check"
    /// apart from "a device IS booted, but its Ironroad container could not
    /// be found" — a distinction `appDataContainer`'s own collapsed exit
    /// code cannot make (see that method's own documentation), and one that
    /// matters here specifically: printing the same reassuring "left alone"
    /// message in both cases would hide the second one, which is exactly
    /// the silent-failure shape hazard 3 exists to prevent.
    ///
    /// **Throws**, rather than returning `false`, for a non-zero exit, an
    /// undecodable stdout, or JSON that does not parse as the expected
    /// shape — every one of those means "this command could not tell",
    /// which is a different fact from "it told me zero devices are booted"
    /// and must not be folded into it. An earlier version of this method
    /// treated all three as `false`, on the stated reasoning that doing so
    /// was "the safer of the two readings" — that was backwards: the plain
    /// "no device is booted" message is the *reassuring* one, so silently
    /// substituting it for a genuine failure is the less safe reading, not
    /// the safer one. Confirmed live (Task 24 review round 2):
    /// `DEVELOPER_DIR=/nonexistent-xcode` makes this exact `simctl`
    /// invocation exit 1 with `xcrun: error: missing DEVELOPER_DIR path: …`
    /// — before this fix, `reset` printed the calm "no device is booted"
    /// message and exited 0 regardless, on a machine that could well have
    /// had the app installed and a real, drained Energy document waiting
    /// behind that reassurance.
    func hasBootedDevice() throws -> Bool {
        let arguments = ["simctl", "list", "devices", "booted", "-j"]
        let result = try run(arguments)
        guard result.status == 0 else {
            throw ToolError.commandFailed(arguments: arguments, status: result.status, stderr: result.stderr)
        }
        guard let data = result.stdout.data(using: .utf8) else {
            throw ToolError.commandFailed(
                arguments: arguments, status: result.status,
                stderr: "stdout could not be decoded as UTF-8"
            )
        }

        struct DeviceList: Decodable {
            struct Device: Decodable {}
            let devices: [String: [Device]]
        }
        guard let list = try? JSONDecoder().decode(DeviceList.self, from: data) else {
            throw ToolError.commandFailed(
                arguments: arguments, status: result.status,
                stderr: "stdout did not parse as simctl's own JSON device-list shape"
            )
        }
        return list.devices.values.contains { !$0.isEmpty }
    }

    /// `xcrun simctl push <device> [bundleID] <payload>` — delivers a push
    /// notification payload to the simulator. `bundleID` is optional exactly
    /// as `simctl push` itself makes it optional: a payload's own top-level
    /// `"Simulator Target Bundle"` key (not inside `aps`; see
    /// `PushValidation`) can carry the target bundle ID that a JSON push
    /// file exported from Xcode already includes, in which case a caller
    /// passes `nil` here rather than repeating it.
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
