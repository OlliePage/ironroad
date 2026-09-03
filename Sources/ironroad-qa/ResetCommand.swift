import Foundation
import IronroadQA

#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// Runs `reset` — the only destructive command in this rig. Deletes the QA
/// database, the clock, the fixture stash and the webhook archive; generates
/// a fresh `qa.env` when one is not already present; and clears the phone's
/// Energy documents inside the booted simulator's app container, if there is
/// one.
///
/// Every deletion this command performs is confined to two places: the
/// exact names `QAResetPlan.deletionTargets()` lists under the resolved
/// data directory, and (if found) the simulator's own `RecoveryEnergy`
/// directory under the booted app's data container. Nothing else is ever
/// touched, `qa/fixtures/` and `qa/certs/` above all — see this task's own
/// governing brief for why a previous round's `rm -rf qa` is precisely the
/// mistake this file exists to make structurally impossible: every path this
/// file removes is built by appending one specific, named component to a
/// specific, resolved directory, never by deleting a directory wholesale.
enum ResetCommand {

    /// Returns an exit code rather than calling `exit` itself, for the same
    /// reason every other command body in this executable does — see
    /// `Entrypoint`'s own documentation.
    ///
    /// `environment` is the qa.env-merged environment `Entrypoint` already
    /// computed, exactly as `runClockCommand`/`runSendCommand` pass it to
    /// their own command bodies; `settings` is resolved from the **real**
    /// environment alone (`QAToolSettings.fromEnvironment(realEnvironment)`,
    /// computed once in `Entrypoint.main()` before qa.env is ever read). That
    /// second fact is load-bearing, not incidental: it is what stops a
    /// `QA_DATA_DIR` written *inside* qa.env from ever taking effect here,
    /// the same guarantee `ironroad-qa-server`'s own entrypoint gives by
    /// overwriting the merged value after loading it (see that file's own
    /// documentation for the failure this prevents — the rig silently
    /// splitting across two directories). `reset` and the server resolving
    /// `QA_DATA_DIR` through two different routes that could disagree is
    /// exactly the hazard this task's brief calls out by name; using
    /// `settings.dataDirectory` here, rather than re-deriving a path from
    /// `environment["QA_DATA_DIR"]`, is what keeps the two structurally
    /// unable to.
    static func run(
        client: QAServerClient,
        settings: QAToolSettings,
        environment: [String: String],
        serverDefaults: QAServerConfiguration.Defaults = .default
    ) async -> QAExitCode {
        // `writeStandardError` writes straight to the unbuffered fd 2, but
        // `print` below defaults to fully-buffered stdout when it is not a
        // terminal (any redirected transcript). Line-buffering here is the
        // same fix `send` needed for the same reason: without it, a
        // deletion printed early can still be sitting in the buffer when a
        // later, unbuffered error line writes past it, so a transcript can
        // read as having happened in the wrong order (Task 24 review, Minor).
        setvbuf(stdout, nil, _IOLBF, 0)

        let dataDirectory = settings.dataDirectory

        // Step 1: refuse outright while the server is confirmed running.
        //
        // Authoritative signal: `server.pid`, written by the server itself
        // at boot and removed on a clean shutdown — see `QAServerLiveness`'s
        // own documentation for why this replaced probing a configured
        // address at all. Two rounds of review defeated every attempt to
        // *infer* liveness from a URL this process merely guessed at
        // (a missing certificate, a `PORT` moved inside `qa.env`, an inline
        // `PORT` at server start that took precedence in the *server's own*
        // environment while this process read a stale value from a
        // *different* one, a stale explicit `QA_SERVER_URL`); none of that
        // guessing is reachable here any more, because this check asks the
        // operating system whether a specific, named process is alive
        // rather than asking any address whether it answers.
        let pidFile = dataDirectory.appendingPathComponent(serverDefaults.pidFileName)
        let liveness = QAServerLiveness.interpret(
            pidFileContents: try? Data(contentsOf: pidFile),
            isAlive: isProcessAlive
        )
        switch liveness {
        case let .running(pid, port):
            writeStandardError("The QA server is still running; stop it first. (pid \(pid), port \(port))")
            return .serverStillRunning
        case .malformed:
            writeStandardError(
                "\(pidFile.path) exists but could not be read as a valid pidfile, so reset cannot "
                    + "confirm the server is not running. Confirm it yourself, then delete that file "
                    + "and retry."
            )
            return .configuration
        case .staleFile:
            print("Note: \(liveness) — proceeding; server.pid will be removed below.")
        case .notRunning:
            break
        }

        // Step 1b: a corroborating, best-effort signal only, never the
        // authority — a probe asks a URL this process resolved from
        // configuration, and configuration is exactly what the pidfile
        // check above exists to stop trusting. Only a definite `.reachable`
        // adds anything here: it means a server answered on the address
        // this rig's own defaults point at, which is worth refusing on even
        // though `server.pid` did not confirm it (for example, a `server.pid`
        // this process cannot read for an unrelated permissions reason).
        // Anything else the probe reports — `.definitelyNotRunning` or
        // `.inconclusive` — proves nothing either way and is not acted on;
        // treating an inconclusive *probe* as a reason to refuse would just
        // reintroduce a milder form of the same guesswork this round
        // removed from the authoritative path.
        if case .reachable = await client.probeHealth() {
            writeStandardError("The QA server is still running; stop it first.")
            return .serverStillRunning
        }

        // Guard against a misresolved QA_DATA_DIR before touching anything:
        // if the directory does not look like a QA data directory — it
        // exists and contains something this rig did not put there, or it
        // contains only generic recognised names with nothing that actually
        // proves it is a QA data directory, or it exists but could not be
        // read at all — refuse the whole operation rather than deleting
        // whichever of the recognised names happens to already exist inside
        // it. See `QAResetPlan.refusalReason` for the exact rule.
        //
        // `resolvingSymlinksInPath()` runs first, and every check below
        // reads the *resolved* path, not `url.path` directly:
        // `attributesOfItem(atPath:)` reports on a symbolic link itself
        // (`.typeSymbolicLink`) rather than what it points to, unlike
        // `fileExists`/`contentsOfDirectory`, which both follow it. Reading
        // `url.path` directly would make a `QA_DATA_DIR` that is itself a
        // symlink — data kept on another volume, a perfectly ordinary setup
        // — fail the directory check and refuse with a message blaming
        // permissions, which worked before this file gained the `.typeDirectory`
        // check at all (Task 24 review, round 2, New Important). A *dangling*
        // symlink still refuses, unchanged: `resolvingSymlinksInPath()`
        // cannot resolve a target that does not exist, so it returns the
        // path as given, and the unresolved link still reports
        // `.typeSymbolicLink` — confirmed by execution against both a
        // working and a dangling symlink.
        if let refusal = QAResetPlan.refusalReason(
            for: dataDirectory,
            listing: { url in
                let resolvedPath = url.resolvingSymlinksInPath().path
                guard let attributes = try? FileManager.default.attributesOfItem(atPath: resolvedPath) else {
                    return FileManager.default.fileExists(atPath: resolvedPath) ? .unreadable : .doesNotExist
                }
                guard (attributes[.type] as? FileAttributeType) == .typeDirectory,
                      let contents = try? FileManager.default.contentsOfDirectory(atPath: resolvedPath)
                else {
                    return .unreadable
                }
                return .entries(contents)
            }
        ) {
            writeStandardError("\(refusal)")
            return .configuration
        }

        // Step 2: remove the known, recognised entries. Never anything else,
        // and never the data directory itself — this loop only ever deletes
        // a child by name, so there is no code path here that could delete
        // `dataDirectory` (or, a fortiori, anything above it).
        for name in QAResetPlan.deletionTargets() {
            let target = dataDirectory.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: target.path) else {
                continue
            }
            do {
                try FileManager.default.removeItem(at: target)
                print("Removed \(target.path)")
            } catch {
                writeStandardError("Could not remove \(target.path): \(error)")
                return .ioError
            }
        }

        // Step 3: qa.env — generate one only when none exists; never
        // overwrite a caller's own.
        let environmentFile = settings.environmentFile
        if FileManager.default.fileExists(atPath: environmentFile.path) {
            print("\(environmentFile.path) already exists; left untouched.")
        } else {
            guard Entrypoint.isPresentAndNotBlank(environment["BODY_MASS_KG"]),
                  let bodyMassKilograms = environment["BODY_MASS_KG"]
            else {
                writeStandardError(
                    "BODY_MASS_KG is not set. reset will not guess a body mass, because a "
                        + "guessed value mis-scores every bodyweight fixture while looking successful."
                )
                return .configuration
            }

            let values = QACredentials.generate().environmentValues(bodyMassKilograms: bodyMassKilograms)
            do {
                try QAEnvironmentFile.write(values, to: environmentFile)
            } catch {
                writeStandardError("Could not write \(environmentFile.path): \(error)")
                return .ioError
            }
            print(
                "Wrote \(environmentFile.path). Its READ_API_KEY and APP_WRITE_API_KEY are "
                    + "what you type into the app's Settings."
            )
        }

        // Step 4: the simulator's Energy documents, if there is a booted
        // simulator with Ironroad installed at all. Neither "no Xcode here"
        // nor "nothing installed/booted" is an error — see `SimulatorTool`'s
        // own documentation for why both are defined skips rather than
        // failures.
        if SimulatorTool.isAvailable {
            reportSimulatorReset(bundleID: settings.bundleID)
        } else {
            print("Simulator: xcrun not available; skipped.")
        }

        return .ok
    }

    /// Handles Step 4 in isolation so `run`'s own control flow stays a
    /// straight line through Steps 1–3. Never returns a failing exit code:
    /// every branch here — no booted device, the app not installed, a
    /// booted device whose container could not be read, no Energy documents
    /// to remove, a successful removal, or a genuine `SimulatorTool`
    /// failure — is reported to the owner and treated as non-fatal to
    /// `reset` as a whole, exactly as the brief specifies for the two cases
    /// it names explicitly.
    private static func reportSimulatorReset(bundleID: String) {
        let tool = SimulatorTool()
        let noDeviceMessage = "Simulator: Ironroad is not installed on the booted device, or no "
            + "device is booted; Energy documents left alone."

        // Checked first, and independently of `appDataContainer` below, so
        // this method can tell "nothing to check" apart from "a device IS
        // booted, but its container could not be found" — a distinction
        // `appDataContainer`'s own collapsed exit status cannot make (Task
        // 24 review, Important 5). Printing the same reassuring message in
        // both cases would hide the second one — a phone that keeps a stale,
        // drained Energy document behind a message claiming nothing is
        // wrong is exactly the silent failure hazard 3 exists to prevent.
        let hasBootedDevice: Bool
        do {
            hasBootedDevice = try tool.hasBootedDevice()
        } catch {
            writeStandardError("Simulator: \(error). Energy documents left alone.")
            return
        }

        let container: URL?
        do {
            container = try tool.appDataContainer(device: "booted", bundleID: bundleID)
        } catch {
            // `appDataContainer` itself only ever throws `.xcrunUnavailable`
            // (a TOCTOU race with the `isAvailable` check just above),
            // `.timedOut`, or lets `Process.run()`'s own launch failure
            // through — all genuinely unexpected here, so reported plainly
            // rather than folded into either message below, which would
            // misdescribe them.
            writeStandardError("Simulator: \(error). Energy documents left alone.")
            return
        }

        guard let container else {
            if hasBootedDevice {
                print(
                    "Simulator: a device is booted, but Ironroad's data container could not be "
                        + "found on it (it may simply not be installed there); Energy documents "
                        + "left alone."
                )
            } else {
                print(noDeviceMessage)
            }
            return
        }

        let energyDirectory = container.appendingPathComponent(SimulatorTool.Constants.default.energyDocumentsPath)
        guard FileManager.default.fileExists(atPath: energyDirectory.path) else {
            print("Simulator: Ironroad is installed, but has no Energy documents yet; nothing to remove.")
            return
        }

        do {
            try FileManager.default.removeItem(at: energyDirectory)
            print("Removed \(energyDirectory.path)")
        } catch {
            writeStandardError("Could not remove \(energyDirectory.path): \(error)")
        }
    }

    /// Whether a process with this ID is currently alive, asked of the
    /// operating system's own process table (`kill(pid, 0)` — sends no
    /// signal, just checks) rather than inferred from anything this rig
    /// configured. `ESRCH` (no such process) is the only outcome treated as
    /// "not alive"; `EPERM` (a process with this ID exists but is owned by
    /// someone else — this rig always runs its own server as the same
    /// user, but a leftover pid could in principle have been recycled by an
    /// unrelated process by the time this runs) still means it exists.
    private static func isProcessAlive(_ pid: Int32) -> Bool {
        kill(pid, 0) == 0 || errno == EPERM
    }

    private static func writeStandardError(_ message: String) {
        FileHandle.standardError.write(Data("\(message)\n".utf8))
    }
}
