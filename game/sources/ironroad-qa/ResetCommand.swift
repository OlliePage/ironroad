import Foundation
import IronroadQA
import GRDB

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
/// Every deletion this command's own logic performs is confined to two
/// places: the exact names `QAResetPlan.deletionTargets()` lists under the
/// resolved data directory, and (if found) the simulator's own
/// `RecoveryEnergy` directory under the booted app's data container —
/// `tools/qa/fixtures/` and `tools/qa/certs/` above all are never touched, per this
/// task's own governing brief. The one thing that is not this file's own
/// deletion logic, and so is not confined by it, is SQLite's own automatic
/// hot-journal recovery: opening `qa.sqlite` when a stale `-journal` file
/// sits beside it (left by an interrupted write from long before this rig
/// added a lock check at all) can consume that file as an inherent effect
/// of opening the database, exactly as a server's own next boot would.
/// `attemptDatabaseProbe` is the only place that can trigger it, and `run`'s
/// own ordering confines that one call to running last, only once every
/// other check has already found no reason to refuse (Task 24 review, round
/// 4, Critical 1 — an earlier ordering let this exact interaction happen
/// *before* a misresolved-`QA_DATA_DIR` refusal, deleting two files from a
/// directory this command had just printed "Refusing to touch it" about).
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
    ///
    /// **Ordering within this function is a safety property, not
    /// happenstance.** Every check down to and including reading
    /// `server.pid` is purely read-only and may run in any order. Two
    /// operations after that are not: taking and instantly releasing an
    /// exclusive lock on `qa.sqlite-shm` (a reversible OS-level bookkeeping
    /// operation, not a write) inside evidence-gathering, and, only when
    /// that evidence leaves the question open, `attemptDatabaseProbe`, which
    /// can rewrite file content — see that function's own documentation for
    /// why both are named there as the two mutating operations this
    /// function can reach. Both are confined to running last, immediately
    /// before Step 2's deletion loop, after every earlier refusal has
    /// already had its chance to fire without them.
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
        enableLineBufferedStandardOutput()

        let dataDirectory = settings.dataDirectory

        // Step 1: guard against a misresolved QA_DATA_DIR before touching
        // anything at all — if the directory does not look like a QA data
        // directory — it exists and contains something this rig did not put
        // there, or it contains only generic recognised names with nothing
        // that actually proves it is a QA data directory, or it exists but
        // could not be read at all — refuse the whole operation. See
        // `QAResetPlan.refusalReason` for the exact rule. Deliberately the
        // very first check: everything below it either cannot mutate
        // anything (Steps 1b–1d) or is confined to running only after every
        // refusal here has already had its chance (the database probe).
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
            serverDefaults: serverDefaults,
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

        // Step 1b: a corroborating, best-effort signal only, never the
        // authority — a probe asks a URL this process resolved from
        // configuration, which is exactly the kind of guess `QADatabaseLock`
        // exists to stop relying on for the real decision below. Only a
        // definite `.reachable` adds anything here: it means a server
        // answered on the address this rig's own defaults point at, worth
        // refusing on even though the database check further down might not
        // catch it (a database file this process cannot examine for an
        // unrelated reason, say). Anything else the probe reports proves
        // nothing either way and is not acted on. Read-only — a `GET`
        // request — so its position relative to the other checks here does
        // not matter for safety, only style.
        if case .reachable = await client.probeHealth() {
            writeStandardError("The QA server is still running; stop it first.")
            return .serverStillRunning
        }

        // Step 1c: read server.pid — read-only. Composes a nicer refusal
        // message *if* the database check below refuses (its original,
        // sole role) and, since Task 24's fix round (H4), is also consulted
        // directly, immediately below, as cheap read-only insurance.
        // Gathered here, alongside the other read-only checks and before
        // the one mutating step, rather than inline inside that later
        // refusal branch, so every non-mutating read this function performs
        // is visibly grouped before the one step that is not (Task 24
        // review, round 4, Critical 1's ordering fix).
        let pidFile = dataDirectory.appendingPathComponent(serverDefaults.pidFileName)
        let pidFileLiveness = QAServerLiveness.interpret(pidFileRead: readPidFile(pidFile), isAlive: isProcessAlive)

        // Step 1c-bis: cheap insurance, not the authoritative gate.
        // `QADatabaseLock` below is what decides whether deletion may
        // proceed, and still runs unconditionally even when this finds
        // nothing — a stale or absent pidfile must never be read as
        // "confirmed safe" (`QAServerLiveness`'s own documentation explains
        // why a written artefact cannot be trusted that far). This check
        // only ever *refuses*, never *permits*, so it cannot introduce a
        // false-safe reading: it exists purely to fail fast, with the
        // deletion loop still several steps away, when `server.pid` is
        // itself unambiguous about naming a live process (Task 24 fix
        // round, H4 — closing the gap between this file's own claim, at
        // `QAResetPlan.deletionTargets`'s documentation, that a live
        // pidfile is confirmed dead before deletion, and the fact that
        // nothing here actually branched on it).
        if case let .running(pid, port) = pidFileLiveness {
            writeStandardError("The QA server is still running; stop it first. (pid \(pid), port \(port))")
            return .serverStillRunning
        }

        // Step 1d: the authoritative check — whether `qa.sqlite` is safe to
        // delete. `gatherDatabaseEvidence` never changes any file's
        // *content* (its one interaction beyond plain reads is taking and
        // immediately releasing an exclusive lock on `-shm`, an OS-level
        // bookkeeping operation, not a write); `attemptDatabaseProbe` can
        // change file content, and is called only when the evidence alone
        // leaves the question open (`QADatabaseLock.assess(_:)` returning
        // `.needsProbe`) — see both types' own documentation for exactly
        // what each does and does not leave unchanged. This whole step runs
        // last in this function, immediately before Step 2's deletion loop,
        // precisely because `attemptDatabaseProbe` is the one call in it
        // that can rewrite file content.
        let databasePath = dataDirectory.appendingPathComponent(serverDefaults.databaseFileName).path
        let evidence = gatherDatabaseEvidence(atPath: databasePath)

        switch QADatabaseLock.decide(evidence: evidence, probe: { attemptDatabaseProbe(atPath: databasePath) }) {
        case .safeToProceed:
            break
        case .refuseBusy(let reason):
            // `pidFileLiveness` can no longer be `.running` by the time
            // this branch runs — Step 1c-bis above already refused for
            // that case — so there is only ever the one message to give
            // here, naming whatever `QADatabaseLock` itself found instead.
            writeStandardError("The QA server is still running (\(reason)); stop it first.")
            return .serverStillRunning
        case .refuseIndeterminate(let reason):
            // Named after what was actually found — a file-format fault, a
            // permissions problem, or any other I/O surprise — rather than
            // "the QA server is not running", which would send an operator
            // hunting a process that need not exist at all for this to
            // happen (Task 24 review, round 4).
            writeStandardError(
                "Could not confirm qa.sqlite is safe to delete (\(reason)); refusing to guess. "
                    + "Investigate, then retry."
            )
            return .configuration
        }

        // Step 2: remove the known, recognised entries. Never anything else,
        // and never the data directory itself — this loop only ever deletes
        // a child by name, so there is no code path here that could delete
        // `dataDirectory` (or, a fortiori, anything above it).
        //
        // `serverDefaults` is threaded through explicitly here and at the
        // guard above — both used to read `.default` regardless of what was
        // passed in, so a caller supplying a non-default `serverDefaults`
        // (a renamed `qa.sqlite`, say) would have had the guard check one
        // file while this loop deleted a different one (Task 24 review,
        // round 3, the half-wired-injection finding).
        for name in QAResetPlan.deletionTargets(serverDefaults: serverDefaults) {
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
            // A rig set up before Task 7 has a `qa.env` with no
            // CONTENT_PUBLISH_API_KEY at all; production treats an absent
            // key as "publishing switched off", not a boot refusal, but a
            // QA rig should still be able to exercise `content.py publish`
            // without an operator hand-editing the file. Everything else in
            // an existing file is left exactly as it is.
            do {
                let contents = try String(contentsOf: environmentFile, encoding: .utf8)
                var values = try QAEnvironmentFile.parse(contents)
                if values["CONTENT_PUBLISH_API_KEY"] == nil {
                    values["CONTENT_PUBLISH_API_KEY"] = QACredentials.generate().contentPublishAPIKey
                    try QAEnvironmentFile.write(values, to: environmentFile)
                    print("Added CONTENT_PUBLISH_API_KEY to qa.env.")
                }
            } catch {
                writeStandardError("Could not update \(environmentFile.path): \(error)")
                return .ioError
            }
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
                    + "what you type into the app's Settings; its NOTIFICATION_WRITE_API_KEY is "
                    + "the credential the QA server requires to boot at all."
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
    ///
    /// Feeds `QAServerLiveness`'s interpretation of `server.pid` — its
    /// message-composition role, and, since Task 24's fix round (H4), the
    /// cheap early-refusal check at Step 1c-bis above too. See that type's
    /// own documentation for why neither role lets it override
    /// `QADatabaseLock`'s own decision.
    private static func isProcessAlive(_ pid: Int32) -> Bool {
        kill(pid, 0) == 0 || errno == EPERM
    }

    /// Reads `pidFile`, distinguishing "does not exist" from "exists but
    /// could not be read" — the same three-valued shape the data-directory
    /// guard above already uses (`QAResetPlan.DirectoryListing`), and for
    /// the identical reason: collapsing the two into one `nil` (what a bare
    /// `try? Data(contentsOf:)` does) would read an unreadable file as
    /// "absent" (Task 24 review, round 3, Important 1). This now feeds one
    /// decision — the Step 1c-bis early refusal only fires on `.running`,
    /// never on `.unreadable`, so collapsing "could not read" into "absent"
    /// here would silently widen that decision's blind spot — as well as
    /// `QAServerLiveness`'s message composition; implemented correctly for
    /// both, on the same principle: "could not tell" is a fact worth
    /// keeping distinct, not a default to guess past.
    private static func readPidFile(_ pidFile: URL) -> QAServerPidFileRead {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: pidFile.path) else {
            return FileManager.default.fileExists(atPath: pidFile.path) ? .unreadable : .doesNotExist
        }
        guard (attributes[.type] as? FileAttributeType) != .typeDirectory,
              let data = try? Data(contentsOf: pidFile)
        else {
            return .unreadable
        }
        return .contents(data)
    }

    /// Gathers `QADatabaseLock.Evidence` about `databasePath` — five checks,
    /// none of which mutate `qa.sqlite` or its siblings' *content*. Kept
    /// here, in the untested executable, only because it is I/O; see
    /// `QADatabaseLock.assess(_:)` for the pure decision this evidence
    /// feeds.
    private static func gatherDatabaseEvidence(atPath databasePath: String) -> QADatabaseLock.Evidence {
        let mainFileExists = FileManager.default.fileExists(atPath: databasePath)
        let mainFileIsDirectory: Bool
        if mainFileExists {
            let attributes = try? FileManager.default.attributesOfItem(atPath: databasePath)
            mainFileIsDirectory = (attributes?[.type] as? FileAttributeType) == .typeDirectory
        } else {
            mainFileIsDirectory = false
        }
        let mainFileIsWritable = mainFileExists && !mainFileIsDirectory
            && FileManager.default.isWritableFile(atPath: databasePath)
        let writeAheadOrSharedMemoryExists = FileManager.default.fileExists(atPath: databasePath + "-wal")
            || FileManager.default.fileExists(atPath: databasePath + "-shm")
        let lockProbe = probeSharedMemoryLock(atPath: databasePath + "-shm")

        let sharedMemoryLockHeld: Bool?
        let sharedMemoryLockOpenFailed: String?
        switch lockProbe {
        case .absent:
            sharedMemoryLockHeld = nil
            sharedMemoryLockOpenFailed = nil
        case .held:
            sharedMemoryLockHeld = true
            sharedMemoryLockOpenFailed = nil
        case .free:
            sharedMemoryLockHeld = false
            sharedMemoryLockOpenFailed = nil
        case .openFailed(let reason):
            sharedMemoryLockHeld = nil
            sharedMemoryLockOpenFailed = reason
        }

        return QADatabaseLock.Evidence(
            mainFileExists: mainFileExists,
            mainFileIsDirectory: mainFileIsDirectory,
            mainFileIsWritable: mainFileIsWritable,
            writeAheadOrSharedMemoryExists: writeAheadOrSharedMemoryExists,
            sharedMemoryLockHeld: sharedMemoryLockHeld,
            sharedMemoryLockOpenFailed: sharedMemoryLockOpenFailed
        )
    }

    /// What attempting the exclusive `qa.sqlite-shm` lock found — see
    /// `probeSharedMemoryLock` below. `.openFailed` is kept distinct from
    /// `.held`: an open failure (a permissions fault, most often) is not
    /// evidence that another connection holds the database, and folding it
    /// into `.held` told a normal-user `reset` to "stop the server, then
    /// retry" forever for a fault stopping the server can never fix (Task 24
    /// fix round, H3).
    private enum SharedMemoryLockProbe {
        case absent
        case held
        case free
        case openFailed(reason: String)
    }

    /// Attempts an exclusive POSIX byte-range lock covering the whole of
    /// `shmPath` (`qa.sqlite-shm`) and releases it immediately — `.absent`
    /// when the file does not exist at all, `.held` when the attempt was
    /// refused (another connection holds it), `.free` when it succeeded
    /// (confirmed free), `.openFailed` when `open()` itself failed (a
    /// permissions fault, most often — kept distinct from `.held` since
    /// Task 24's fix round: see `SharedMemoryLockProbe`'s own
    /// documentation).
    ///
    /// This is the fact that closes both the round-4 read-only Critical and
    /// the round-4 orphan-sibling Important (Task 24 review, round 5): it
    /// needs no write access to `qa.sqlite` itself — `-shm` is independently
    /// lockable regardless of the main file's own permissions (confirmed
    /// live: a `qa.sqlite` `chmod`ed to 444 still has a `qa.sqlite-shm` at
    /// mode 644) — and, unlike `writeAheadOrSharedMemoryExists`, it can
    /// *positively confirm* the absence of a holder rather than merely
    /// failing to find evidence of one.
    ///
    /// Locks the **whole file** (`l_start: 0, l_len: 0`, meaning "to EOF"),
    /// not a specific byte range within it. An earlier attempt to replicate
    /// SQLite's own internal wal-index lock byte offsets directly (a narrow
    /// range within the file) failed empirically — a live, idle server's
    /// connection did not hold whichever bytes were guessed, so the
    /// narrow-range probe reported "no holder" for a database a real server
    /// had open. Locking the whole file conflicts with a hold on *any* byte
    /// within it, wherever SQLite actually places its own locks, without
    /// this code needing to know or replicate that internal layout.
    /// Measured against a real server in all the states that matter: held
    /// while idle, held while `qa.sqlite` is `chmod`ed 444, held while
    /// `qa.sqlite` itself has been removed by hand (the file remains open
    /// via its unlinked inode), and free once the server has actually
    /// stopped — including when `qa.sqlite` itself is absent or read-only at
    /// that point.
    ///
    /// `F_SETLK` (non-blocking): a conflicting lock must be reported
    /// immediately as "held", never waited out.
    private static func probeSharedMemoryLock(atPath shmPath: String) -> SharedMemoryLockProbe {
        guard FileManager.default.fileExists(atPath: shmPath) else {
            return .absent
        }

        let fd = open(shmPath, O_RDWR)
        guard fd >= 0 else {
            // Could not even open it (a permissions problem on the `-shm`
            // file itself, say — observed when a `qa.sqlite-shm` is left
            // root-owned by a server once started under sudo). This is not
            // the same fact as "another connection holds it": that is an
            // ordinary busy state a retry after stopping the server
            // resolves, while this is a fault no amount of retrying `reset`
            // can fix on its own, so it is reported as its own case rather
            // than folded into `.held` (Task 24 fix round, H3).
            let errnoText = String(cString: strerror(errno))
            return .openFailed(reason: "could not open \(shmPath) (\(errnoText))")
        }
        defer { close(fd) }

        var lock = flock()
        lock.l_type = Int16(F_WRLCK)
        lock.l_whence = Int16(SEEK_SET)
        lock.l_start = 0
        lock.l_len = 0

        guard fcntl(fd, F_SETLK, &lock) == 0 else {
            return .held
        }

        var unlock = flock()
        unlock.l_type = Int16(F_UNLCK)
        unlock.l_whence = Int16(SEEK_SET)
        unlock.l_start = 0
        unlock.l_len = 0
        _ = fcntl(fd, F_SETLK, &unlock)

        return .free
    }

    /// Attempts a mutating `PRAGMA journal_mode` switch against
    /// `databasePath` — one of two mutating operations `run` can reach
    /// before Step 2's own deletion (the other being `probeSharedMemoryLock`'s
    /// own instantaneous take-and-release), and the only one of the two that
    /// touches file *content* rather than lock state. Called from exactly
    /// one place in `run`, as the last step before Step 2's deletion loop,
    /// never earlier. See `QADatabaseLock`'s own documentation for why this
    /// specific mechanism, rather than the more obvious-looking `BEGIN
    /// EXCLUSIVE`, is what this rig uses for the narrow set of cases that
    /// still reach it.
    ///
    /// Reached only when `QADatabaseLock.assess(_:)` returns `.needsProbe`.
    /// Since round 5 that is a narrower set of cases than it once was — most
    /// real states are now decided directly by `Evidence.sharedMemoryLockHeld`
    /// — but it is **not** limited to "a regular, writable file": a
    /// directory at `databasePath` with a `-wal` sibling and no `-shm` also
    /// reaches `.needsProbe` (measured: `DatabaseQueue(path:)` then throws
    /// `SQLITE_CANTOPEN`, correctly classified as `.failed`, below). What
    /// every case reaching this function *does* share is that
    /// `gatherDatabaseEvidence` has already run, so a refusal reached
    /// without calling this function at all never attempts anything
    /// mutating. Opens a plain `DatabaseQueue` — never
    /// `IronroadPersistence.IronroadDatabase`, which would run the full
    /// migrator as a side effect of merely checking liveness.
    ///
    /// **Deliberately does not restore WAL mode after switching away from
    /// it.** An earlier version did, on the reasoning that it kept the
    /// probe "side-effect-free" — false on two counts: switching away from
    /// WAL performs a real checkpoint (the `-wal` content merges into the
    /// main file, which can grow substantially) whether or not anything is
    /// switched back afterward, and switching back to WAL does **not**
    /// recreate `-wal`/`-shm` immediately either (measured: `PRAGMA
    /// journal_mode=WAL` alone, with no subsequent read or write, leaves
    /// only the main file on disk) — so the old comment was wrong about
    /// what restoring even did. Removed rather than corrected, because it
    /// was also pointless: every path that reaches `.acquired` here flows
    /// straight into `run`'s Step 2, which deletes this exact file
    /// immediately afterward — there is no path on which this database
    /// survives long enough for its journal mode to matter.
    private static func attemptDatabaseProbe(atPath databasePath: String) -> QADatabaseLock.ProbeResult {
        do {
            let queue = try DatabaseQueue(path: databasePath)
            do {
                // `writeWithoutTransaction`, not `write`: GRDB's `write`
                // wraps the closure in an explicit transaction, and SQLite
                // refuses to change `journal_mode` inside one. `busyMode`
                // defaults to `.immediateError` (GRDB's own default), so a
                // conflicting connection surfaces as a catchable
                // `DatabaseError` immediately rather than blocking.
                let reportedMode = try queue.writeWithoutTransaction { db in
                    try String.fetchOne(db, sql: "PRAGMA journal_mode=DELETE")
                }
                guard reportedMode?.lowercased() == "delete" else {
                    // SQLite can decline the mode change by silently
                    // returning the OLD mode name rather than throwing, in
                    // some circumstances where it cannot obtain the
                    // necessary exclusivity — treated the same as an
                    // explicit busy error.
                    return .busy
                }
                return .acquired
            } catch let error as DatabaseError
                where error.resultCode == .SQLITE_BUSY || error.resultCode == .SQLITE_LOCKED {
                return .busy
            } catch let error as DatabaseError where error.resultCode == .SQLITE_NOTADB {
                return .notADatabase
            } catch {
                return .failed(reason: "\(error)")
            }
        } catch let error as DatabaseError where error.resultCode == .SQLITE_NOTADB {
            // Measured to surface here, at connection construction, rather
            // than only once a statement runs: GRDB validates the schema
            // (`SELECT * FROM sqlite_master LIMIT 1`) as part of opening a
            // `DatabaseQueue`, so a non-database file is caught before this
            // function's own `writeWithoutTransaction` block ever runs.
            return .notADatabase
        } catch {
            return .failed(reason: "\(error)")
        }
    }

    private static func writeStandardError(_ message: String) {
        FileHandle.standardError.write(Data("\(message)\n".utf8))
    }
}
