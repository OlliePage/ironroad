#!/usr/bin/env python3
"""Build and install merged Ironroad on the paired physical iPhone and Watch.

Only the managed detached checkout is advanced. The caller's worktree, app
containers, Keychain and Fly deployment are never reset. Receipts/logs live
under the shared Git directory, outside tracked source.
"""

import argparse
import codecs
from contextlib import contextmanager, redirect_stderr, redirect_stdout
from datetime import datetime, timezone
import fcntl
import hashlib
import json
import logging
import os
from pathlib import Path
import plistlib
import re
import selectors
import shlex
import signal
import subprocess
import sys
import threading
import time
import uuid

from release_progress import stage_active
from release_version import VersionError, release_number
from slow_mac import time_limit

from update_push import PushError, send as send_update_push


ROOT = Path(__file__).resolve().parents[2]
BUNDLES = {"iOS": "uk.co.ollie.ironroad", "watchOS": "uk.co.ollie.ironroad.watch"}
DEVICE_NAMES = {"iOS": "iPhone", "watchOS": "Apple Watch"}
# The "What's new" release log Settings reads on both apps. See AGENTS.md's
# "Release log (What's new)" section for who updates it and when.
RELEASES_JSON_PATH = "app/sources/Shared/releases.json"
VERIFIED = "installed and verified"
# From 22 Sep 2026 the iPhone (iOS 26.6.2, CoreDevice 518.33) answered every
# app-list query with no apps at all, Apple's own included, locked or not,
# while installs still succeeded. The install is then confirmed from the
# device's own install record instead of a version read-back.
READBACK_UNAVAILABLE = "installed; version read-back unavailable"
INSTALLED_STATES = (VERIFIED, READBACK_UNAVAILABLE)
ACTIVE_PHASES = {"starting", "fetching", "checking", "preparing", "building", "verifying", "installing"}
PROGRESS_INTERVAL = 20
ERROR_TAIL_CHARACTERS = 12000
ERROR_TAIL_LINES = 40


class ProgressHandler(logging.Handler):
    def emit(self, record):
        # Resolve stdout at emission time so the run's terminal/log tee is respected.
        print(self.format(record), flush=True)


logger = logging.Logger("ironroad.update", level=logging.INFO)
progress_handler = ProgressHandler()
progress_handler.setFormatter(logging.Formatter("[%(levelname)s] %(message)s"))
logger.addHandler(progress_handler)


def raw_output(value):
    """Persist tool output without sending it to the progress terminal."""
    log = getattr(sys.stdout, "log", None)
    if log is not None:
        log.write(value)
        log.flush()


def command_diagnostics(args, tail, first_error=None, *, lines=ERROR_TAIL_LINES):
    saved = "the full log is saved" if getattr(sys.stdout, 'log', None) is not None else "no run log exists yet"
    logger.error("%s failed. Recent command output follows; %s.", Path(args[0]).name, saved)
    # This output is already in the raw log. Replay it only to the terminal.
    terminal = sys.stdout.terminal if isinstance(sys.stdout, RunOutput) else sys.stdout
    if terminal is not None:
        excerpt = "\n".join(tail.splitlines()[-lines:]) or "(No command output received.)"
        if first_error and first_error not in excerpt:
            excerpt = first_error + "\n" + excerpt
        terminal.write("--- Failed command: " + Path(args[0]).name + " ---\n")
        excerpt = "\n".join(line[:297] + "..." if len(line) > 300 else line for line in excerpt.splitlines())
        terminal.write(excerpt + "\n--- End of recent command output ---\n")
        terminal.flush()


class UpdateError(Exception):
    pass


class Cancelled(UpdateError):
    """A command was stopped because a sibling lane already failed."""


def run_concurrently(cancel, jobs):
    """Run jobs side by side. The first real failure stops the others through `cancel`
    and is the error raised; commands stopped that way only report Cancelled."""
    failures = []
    def lane(job):
        try:
            job()
        except BaseException as error:
            failures.append(error)
            if not isinstance(error, Cancelled):
                cancel.set()
    threads = [threading.Thread(target=lane, args=(job,), daemon=True) for job in jobs]
    for thread in threads:
        thread.start()
    try:
        for thread in threads:
            thread.join()
    except BaseException:
        cancel.set()
        for thread in threads:
            thread.join()
        raise
    real = [error for error in failures if not isinstance(error, Cancelled)]
    if real or failures:
        raise (real or failures)[0]


def now():
    return datetime.now(timezone.utc).isoformat()


def atomic_json(path, value):
    temporary = path.with_name(path.name + "." + uuid.uuid4().hex + ".tmp")
    temporary.write_text(json.dumps(value, indent=2, sort_keys=True) + "\n")
    os.chmod(temporary, 0o600)
    temporary.replace(path)


def command(args, cwd=ROOT, timeout=120, build=False, keep=(), retryable=False, activity=None, stdin=None, diagnostics_lines=ERROR_TAIL_LINES, cancel=None):
    env = os.environ.copy()
    env.pop("GH_TOKEN", None)
    env.pop("GITHUB_TOKEN", None)
    if build:
        # Xcode script-phase logs must not inherit unrelated service secrets.
        # `keep` names what this one command is told as well.
        # IRONROAD_WARDROBE_PYTHON is where this Mac keeps a Python with Pillow: Xcode puts its own first.
        allowed = {"HOME", "PATH", "USER", "LOGNAME", "TMPDIR", "LANG", "LC_ALL",
                   "DEVELOPER_DIR", "SSH_AUTH_SOCK", "SHELL", "TERM", "IRONROAD_WARDROBE_PYTHON", *keep}
        env = {key: value for key, value in env.items() if key in allowed}
    timeout = time_limit(timeout)
    if cancel is not None and cancel.is_set():
        raise Cancelled(f"{args[0]} was not started because another release step failed.")
    raw_output("+ " + shlex.join([str(arg) for arg in args]) + "\n")
    captured = []
    tail = ""
    first_error = None
    diagnostic_line = ""
    try:
        with subprocess.Popen([str(arg) for arg in args], cwd=cwd, env=env, stdin=stdin,
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              start_new_session=True) as process:
            try:
                started = time.monotonic()
                deadline = started + timeout
                next_progress = started + PROGRESS_INTERVAL
                decoder = codecs.getincrementaldecoder("utf-8")(errors="replace")
                with selectors.DefaultSelector() as ready:
                    ready.register(process.stdout, selectors.EVENT_READ)
                    while ready.get_map():
                        remaining = deadline - time.monotonic()
                        if remaining <= 0:
                            raise subprocess.TimeoutExpired(args, timeout)
                        if cancel is not None and cancel.is_set():
                            raise Cancelled(f"{Path(str(args[0])).name} was stopped because another release step failed.")
                        events = ready.select(min(remaining, max(0, next_progress - time.monotonic()), 1 if cancel is not None else remaining))
                        if time.monotonic() >= next_progress:
                            if not stage_active():
                                logger.info("Still %s… (%ds elapsed)", activity or ("building the apps" if build else "working"),
                                            int(time.monotonic() - started))
                            next_progress = time.monotonic() + PROGRESS_INTERVAL
                        if not events:
                            continue
                        chunk = os.read(process.stdout.fileno(), 65536)
                        output = decoder.decode(chunk, final=not chunk)
                        raw_output(output)
                        tail = (tail + output)[-ERROR_TAIL_CHARACTERS:]
                        if first_error is None:
                            lines = (diagnostic_line + output).splitlines(keepends=True)
                            diagnostic_line = ""
                            if chunk and lines and not lines[-1].endswith(("\n", "\r")):
                                # Wait for a complete line before selecting a diagnostic.
                                # Keep its start bounded even for malformed tool output.
                                diagnostic_line = lines.pop()[:12000]
                            for line in lines:
                                if re.search(r"\b(error|fatal|failed|failure|exception|traceback)\b", line, re.I):
                                    first_error = line.strip()[:300]
                                    break
                        if not build:
                            captured.append(output)
                        if not chunk:
                            ready.unregister(process.stdout)
                returncode = process.wait(timeout=max(0, deadline - time.monotonic()))
            except BaseException:
                # Stop this command and its children before releasing the update lock.
                try:
                    os.killpg(process.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                process.wait()
                raise
    except (OSError, subprocess.TimeoutExpired) as error:
        if retryable:
            raw_output(f"Retryable command could not finish: {error}\n")
        else:
            command_diagnostics(args, tail, first_error, lines=diagnostics_lines)
        raise UpdateError(f"{args[0]} could not finish; check the run log and device connection.") from error
    if returncode:
        if retryable:
            raw_output(f"Retryable command failed with exit {returncode}.\n")
        else:
            command_diagnostics(args, tail, first_error, lines=diagnostics_lines)
        raise UpdateError(f"{args[0]} failed with exit {returncode}; see the run log.")
    return "".join(captured).strip()


class RunOutput:
    """Tee progress to the terminal and log; terminal=None is a detached worker."""

    def __init__(self, terminal, log):
        self.terminal, self.log = terminal, log

    def write(self, value):
        if self.terminal is not None:
            self.terminal.write(value)
        return self.log.write(value)

    def flush(self):
        if self.terminal is not None:
            self.terminal.flush()
        self.log.flush()


def state_directory(root=ROOT):
    result = subprocess.run(["git", "-C", str(root), "rev-parse", "--git-common-dir"],
                            capture_output=True, text=True, check=True)
    common = Path(result.stdout.strip())
    if not common.is_absolute():
        common = root / common
    directory = common.resolve() / "ironroad-updates"
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    return directory


@contextmanager
def update_lock(directory):
    with (directory / "update.lock").open("a+") as handle:
        try:
            fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as error:
            raise UpdateError("An app update is already running. Use make -C tools update-status.") from error
        yield handle


def read_status(directory):
    path = directory / "status.json"
    if not path.exists():
        return None
    return json.loads(path.read_text())


def status_log_path(directory, status):
    """Resolve a moved run only when its retained receipt identifies that log."""
    recorded = Path(status["log"])
    if recorded.is_file() or not recorded.is_absolute():
        return recorded
    if (recorded.name != "update.log" or recorded.parent.parent.name != "runs" or
            recorded.parent.parent.parent.name != directory.name or recorded.parent.name in {".", ".."}):
        return recorded
    candidate = directory / "runs" / recorded.parent.name / recorded.name
    try:
        receipt = json.loads(candidate.with_name("receipt.json").read_text())
    except (OSError, ValueError):
        return recorded
    if candidate.is_file() and isinstance(receipt, dict) and receipt.get("log") == str(recorded):
        return candidate
    return recorded


def show_status(directory):
    status = read_status(directory)
    if status is None:
        print("No update run recorded. Use make -C tools update-local-check to inspect the devices.")
        return
    phase = status["phase"]
    try:
        with update_lock(directory):
            if phase in ACTIVE_PHASES:
                phase = "interrupted — run make -C tools update-local to retry"
    except UpdateError:
        pass
    print(f"Update: {phase}")
    if status.get("revision"):
        print(f"Source: {status['revision']} · build {status['buildNumber']}")
    show_device_results(status)
    if status.get("error"):
        print(status["error"])
    log = status_log_path(directory, status)
    print(f"Log: {log}" + (" (not found)" if not log.is_file() else ""))
    print("Run make -C tools update-local-check for a fresh comparison with merged master and both devices.")


def show_device_results(status):
    for platform, value in status.get("devices", {}).items():
        print(f"{DEVICE_NAMES.get(platform, platform)}: {value['state']}" +
              (f" · {value['version']} ({value['build']})" if value.get("build") else ""))
        if value.get("lastObservedVersion") and value["state"] not in INSTALLED_STATES:
            last = value["lastObservedVersion"]
            print(f"  Last confirmed version: {last['version']} ({last['build']}); current version unverified.")
        if value.get("error"):
            print(f"  {value['error']}")
        if value.get("recovery"):
            print(f"  {value['recovery']}")
        if value.get("noticeError"):
            print(f"  Notification failed: {value['noticeError']}")
        if value.get("readback"):
            print(f"  {value['readback']}")
        if value.get("notice"):
            print(f"  {value['notice']}")


def select_device(devices, platform, selector=None):
    candidates = [device for device in devices
                  if device.get("hardwareProperties", {}).get("platform") == platform
                  and device.get("hardwareProperties", {}).get("reality") == "physical"
                  and device.get("connectionProperties", {}).get("pairingState") == "paired"]
    if selector:
        candidates = [device for device in candidates if selector in (
            device.get("identifier"), device.get("hardwareProperties", {}).get("udid"),
            device.get("deviceProperties", {}).get("name"))]
    elif platform == "iOS":
        # An iPad is an iOS device too. It is updated only when it is named.
        candidates = [device for device in candidates
                      if device.get("hardwareProperties", {}).get("deviceType") != "iPad"]
    if len(candidates) != 1:
        option = "--phone" if platform == "iOS" else "--watch"
        raise UpdateError(f"Expected one paired physical {platform} device; found {len(candidates)}. "
                          f"Connect/unlock it, or select it with {option} <device name or ID>.")
    device = candidates[0]
    if device.get("deviceProperties", {}).get("developerModeStatus") != "enabled":
        raise UpdateError(f"Enable Developer Mode on the {platform} device before updating.")
    return device["identifier"]


def installed_version(result, bundle_id):
    rows = [app for app in result.get("apps", []) if app.get("bundleIdentifier") == bundle_id]
    if not rows:
        return None
    if len(rows) != 1 or not isinstance(rows[0].get("bundleVersion"), str):
        raise UpdateError("The device returned an invalid installed-app version.")
    return {"version": rows[0].get("version", "Unknown"), "build": rows[0]["bundleVersion"]}


def install_record_version(result, bundle_id, product, build_number):
    """Bind devicectl's install record to the audited product that was installed."""
    rows = [app for app in result.get("installedApplications", []) if app.get("bundleID") == bundle_id]
    if len(rows) != 1:
        raise UpdateError("The device's install record does not name the built app.")
    location = rows[0].get("installationURL")
    if not isinstance(location, str) or not location.startswith("file://") \
            or not location.rstrip("/").endswith("/" + Path(product).name):
        raise UpdateError("The device's install record has no location for the built app.")
    info = plistlib.loads((Path(product) / "Info.plist").read_bytes())
    if info.get("CFBundleIdentifier") != bundle_id or info.get("CFBundleVersion") != build_number:
        raise UpdateError("The installed product is not the build that was audited.")
    return {"version": info.get("CFBundleShortVersionString", "Unknown"), "build": build_number,
            "installationURL": location}


def audit_products(app, revision, build_number, watch_only=False):
    watch = app if watch_only else app / "Watch" / "Ironroad.app"
    products = {"watchOS": watch} if watch_only else {"iOS": app, "watchOS": watch}
    bundles = [(product, BUNDLES[platform]) for platform, product in products.items()]
    bundles.append((watch / "PlugIns/IronroadComplications.appex", BUNDLES["watchOS"] + ".complications"))
    if not watch_only:
        bundles.extend([
            # A Home Screen widget is bound to this exact extension identity:
            # a missing or renamed widget leaves every placed widget blank.
            (app / "PlugIns/IronroadSkillsWidget.appex", BUNDLES["iOS"] + ".skillswidget"),
            (app / "PlugIns/IronroadNotificationService.appex", BUNDLES["iOS"] + ".notification-service"),
            (app / "PlugIns/IronroadNotificationContent.appex", BUNDLES["iOS"] + ".notification-content"),
        ])
    version = None
    for bundle, identifier in bundles:
        if not (bundle / "Info.plist").is_file():
            raise UpdateError(f"Missing bundled app or extension: {bundle.name}; nothing will be installed.")
        with (bundle / "Info.plist").open("rb") as stream:
            info = plistlib.load(stream)
        if info.get("CFBundleIdentifier") != identifier or info.get("CFBundleVersion") != build_number:
            raise UpdateError(f"Wrong identity or build number in {bundle.name}; nothing will be installed.")
        if version is None:
            version = info.get("CFBundleShortVersionString")
        if not isinstance(version, str) or not version or info.get("CFBundleShortVersionString") != version:
            raise UpdateError("Phone, Watch and extension versions must agree.")
        if bundle in products.values() and info.get("IronroadSourceRevision") != revision:
            raise UpdateError("App source stamp is missing or stale; nothing will be installed.")
    if any(app.rglob("*.xctest")):
        raise UpdateError("A test host was found in the app. Use a clean normal build directory.")
    if any(app.rglob("BundledWorlds.json")):
        raise UpdateError("The isolated build unexpectedly contains bundled server credentials.")
    return products, version


def read_profile(bundle):
    # Keep certificates and device lists out of update logs.
    try:
        result = subprocess.run(["security", "cms", "-D", "-i", str(bundle / "embedded.mobileprovision")],
                                capture_output=True, check=True, timeout=30)
        profile = plistlib.loads(result.stdout)
        if not isinstance(profile, dict):
            raise ValueError("Expected a profile dictionary")
        return profile
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        raise UpdateError(f"Cannot read the provisioning profile for {bundle.name}; nothing will be installed.") from error


def audit_device_profiles(products, udids, reader=None):
    """Check selected devices' apps and extensions before any installation.

    A phone's embedded Watch app uses the Watch device, not the phone UDID.
    This local check catches stale profiles; Xcode, codesign and the device
    remain the signing authorities.
    """
    reader = reader or read_profile
    evidence = []
    for platform, udid in udids.items():
        app = products[platform]
        for bundle in [app, *sorted((app / "PlugIns").rglob("*.appex"))]:
            info = plistlib.loads((bundle / "Info.plist").read_bytes())
            identifier = info["CFBundleIdentifier"]
            profile = reader(bundle)
            expiry = profile.get("ExpirationDate")
            if not isinstance(expiry, datetime) or expiry.replace(tzinfo=timezone.utc) <= datetime.now(timezone.utc):
                raise UpdateError(f"Expired or invalid provisioning profile for {identifier}; nothing will be installed. "
                                  "Refresh signing in Xcode for the selected device.")
            allowed_devices = profile.get("ProvisionedDevices")
            if not isinstance(allowed_devices, list) or udid not in allowed_devices:
                raise UpdateError(f"Provisioning profile for {identifier} does not include the selected {DEVICE_NAMES[platform]}; "
                                  "nothing will be installed. Refresh Xcode's provisioning profile for this target "
                                  "and device, then retry. Reconnecting cannot fix this profile mismatch.")
            evidence.append({"platform": platform, "bundleIdentifier": identifier, "profileUUID": profile.get("UUID"),
                             "profileName": profile.get("Name"), "expiresAt": expiry.isoformat(), "deviceIncluded": True})
    return evidence


class Updater:
    def __init__(self, directory, run_directory, status, root=ROOT, execute=command,
                 clock=time.monotonic, sleep=time.sleep):
        self.directory, self.run_directory, self.status = directory, run_directory, status
        self.root, self.execute = root, execute
        self.clock, self.sleep = clock, sleep
        self.delivery_timeout, self.delivery_interval = 300, 20
        self.unlock_timeout, self.unlock_interval = 120, 5

    def release_log_notice(self, source, revision):
        """Warn, without failing the update, when app-visible commits landed

        since `app/sources/Shared/releases.json` was last touched, and log the
        newest release date the build ships. This is a courtesy check, not a
        gate: a Git failure or a missing/malformed file here must never stop
        an otherwise-good build from installing.
        """
        last_touch = None
        try:
            last_touch = self.execute(["git", "-C", source, "log", "-1", "--format=%H",
                                       revision, "--", RELEASES_JSON_PATH])
        except UpdateError:
            pass
        if last_touch:
            changed = None
            try:
                # `--no-merges` drops merge commits outright, and excluding
                # the release log itself from the pathspec means a commit
                # that only touches it is never counted as an app change.
                changed = self.execute([
                    "git", "-C", source, "log", "--no-merges", "--format=%H",
                    f"{last_touch}..{revision}", "--", "app/sources", "game/sources", f":!{RELEASES_JSON_PATH}"])
            except UpdateError:
                pass
            if changed:
                count = len([line for line in changed.splitlines() if line.strip()])
                if count:
                    logger.warning(
                        "What's new: %d commit(s) changed the apps since %s was last updated — "
                        "check Settings → What's new covers them.", count, RELEASES_JSON_PATH)
        newest = None
        try:
            data = json.loads((Path(source) / RELEASES_JSON_PATH).read_text())
            releases = data.get("releases")
            if isinstance(releases, list) and releases:
                candidate = releases[0].get("date")
                if isinstance(candidate, str):
                    newest = candidate
        except (OSError, ValueError, AttributeError):
            pass
        logger.info("What's new: newest release shipped is %s.", newest or "none recorded")

    def phase(self, value, **fields):
        previous = self.status.get("phase")
        self.status.update(phase=value, updatedAt=now(), **fields)
        atomic_json(self.directory / "status.json", self.status)
        atomic_json(self.run_directory / "receipt.json", self.status)
        message = {
            "fetching": "Getting the latest release…",
            "checking": "Checking the release and connected devices…",
            "preparing": "Preparing the build…",
            "building": "Building " + {"phone": "the iPhone app", "watch": "the Apple Watch app"}.get(
                self.status.get("only"), "the iPhone and Apple Watch apps") + "…",
            "verifying": "Checking the built apps and signing…",
        }.get(value)
        if message and previous != value:
            logger.info(message)

    def device_result(self, arguments, name, retryable=False):
        path = self.run_directory / f"{name}.json"
        path.unlink(missing_ok=True)
        # Place tool options before the subcommand. Launch accepts trailing
        # application arguments, which must never swallow our JSON/log options.
        options = {"retryable": True, "activity": "checking the Apple Watch version"} if retryable else {}
        self.execute(["xcrun", "devicectl", "--timeout", "60", "--json-output", path, *arguments],
                     timeout=75, **options)
        payload = json.loads(path.read_text())
        if payload.get("info", {}).get("outcome") != "success":
            raise UpdateError(f"Device command {name} did not report success.")
        return payload["result"]

    def installed(self, platform, identifier, name, retryable=False):
        options = {"retryable": True} if retryable else {}
        return installed_version(self.device_result([
            "device", "info", "apps", "--device", identifier, "--bundle-id", BUNDLES[platform]], name, **options),
            BUNDLES[platform])

    def app_list_available(self, platform, identifier, name):
        """Whether the device lists any app at all; None when it cannot be asked.

        A bundle-filtered query cannot tell "not installed" from "the device
        listed nothing"; every device has Apple's own apps to list.
        """
        try:
            result = self.device_result(["device", "info", "apps", "--device", identifier, "--include-all-apps"], name)
        except (UpdateError, OSError, ValueError, subprocess.SubprocessError):
            return None
        return bool(result.get("apps"))

    def locked(self, platform, identifier, name):
        try:
            result = self.device_result(["device", "info", "lockState", "--device", identifier], name)
        except (UpdateError, OSError, ValueError, subprocess.SubprocessError):
            return None
        state = result.get("passcodeRequired")
        return state if isinstance(state, bool) else None

    def wait_for_unlock(self, platform, identifier):
        """Ask for an unlock before installing; install anyway once the wait ends."""
        label = DEVICE_NAMES[platform]
        if not self.locked(platform, identifier, f"{platform}-lock"):
            return
        if self.unlock_timeout <= 0:
            logger.warning("%s is locked; installing anyway. Unlock it if the installation fails.", label)
            return
        logger.warning("%s is locked. Unlock it and keep it unlocked until its installation finishes "
                       "(waiting up to %ds)…", label, self.unlock_timeout)
        deadline = self.clock() + self.unlock_timeout
        attempt = 0
        while self.clock() < deadline:
            self.sleep(self.unlock_interval)
            attempt += 1
            if self.locked(platform, identifier, f"{platform}-lock-{attempt}") is False:
                logger.info("%s unlocked; continuing…", label)
                return
        logger.warning("%s is still locked; installing anyway.", label)

    def confirm_from_install_record(self, platform, identifier, record, product, build_number):
        label = DEVICE_NAMES[platform]
        listing = self.app_list_available(platform, identifier, f"{platform}-all-apps")
        if listing:
            # The list works and Ironroad is absent: a real contradiction.
            raise UpdateError(f"The {label} lists its apps but not Ironroad, although the install reported success.")
        confirmed = install_record_version(record, BUNDLES[platform], product, build_number)
        why = ("listed no apps at all, not even Apple's own" if listing is False else "could not be asked for its apps")
        if self.locked(platform, identifier, f"{platform}-after-lock"):
            why += " (it was locked)"
        confirmed["readback"] = (
            f"Version read-back unavailable: the {label} {why}. The device's install record confirms "
            f"{BUNDLES[platform]} was installed from this build ({build_number}) at {confirmed['installationURL']}.")
        return confirmed

    def prepare_checkout(self, revision):
        source = self.directory / "source"
        if not source.exists():
            self.execute(["git", "-C", self.root, "worktree", "add", "--detach", source, revision])
        else:
            actual = self.execute(["git", "-C", source, "rev-parse", "--show-toplevel"])
            if Path(actual).resolve() != source.resolve():
                raise UpdateError("The managed source directory is not its own worktree.")
            common = self.execute(["git", "-C", source, "rev-parse", "--path-format=absolute", "--git-common-dir"])
            if Path(common).resolve() != self.directory.parent.resolve():
                raise UpdateError("The managed source directory belongs to a different repository.")
            if self.execute(["git", "-C", source, "status", "--porcelain", "--untracked-files=all"]):
                raise UpdateError(f"The managed build checkout has edits: {source}. Preserve them before retrying.")
            self.execute(["git", "-C", source, "checkout", "--detach", revision])
        return source

    def send_notice(self, platform, identifier, version, build_number):
        path = self.directory / "update-notices.json"
        ledger = json.loads(path.read_text()) if path.exists() else {}
        identity = json.dumps([identifier, self.status["revision"], version, build_number])
        key = hashlib.sha256(identity.encode()).hexdigest()
        if ledger.get(key, {}).get("state") == "accepted":
            return "already acknowledged"
        # Stable identity also collapses a retry after a lost provider response.
        notification_id = str(uuid.uuid5(uuid.NAMESPACE_URL, "ironroad-app-update:" + key))
        ledger[key] = {"state": "pending", "apnsID": notification_id}
        atomic_json(path, ledger)
        send_update_push(self.directory, platform, identifier, version, build_number,
                         self.status["revision"], notification_id)
        ledger[key] = {"state": "accepted", "apnsID": notification_id, "acceptedAt": now()}
        atomic_json(path, ledger)
        return "update notice accepted by Apple"

    def _wait_for_watch_delivery(self, identifier, target, announce=True):
        """Poll for the iPhone's embedded Watch app landing on its own.

        The direct Mac→Watch tunnel install is the flaky path; the phone
        already embeds the Watch app and iOS delivers it independently once
        the phone install lands. Tolerates a flaky read (`UpdateError`) and
        keeps polling; only a timeout or a matching read ends the wait.
        """
        if self.delivery_timeout <= 0:
            return None
        minutes = self.delivery_timeout / 60
        minutes_text = f"{minutes:.0f}" if minutes == int(minutes) else f"{minutes:.1f}"
        logger.info("Apple Watch: %swaiting up to %s min to confirm iPhone delivery of %s (%s)…",
                    "" if announce else "checking again — ", minutes_text, target["version"], target["build"])
        logger.info("Apple Watch: each version check may take up to 75s; a running check and the polling interval can extend the wait.")
        state = self.status["devices"]["watchOS"]
        state.update(state="waiting for delivery verification", deliveryChecks=0, deliveryChecksUnavailable=0)
        self.phase("installing")
        deadline = self.clock() + self.delivery_timeout
        attempt = 0
        while self.clock() < deadline:
            attempt += 1
            state["deliveryChecks"] = attempt
            try:
                reading = self.installed("watchOS", identifier, f"watchOS-delivery-{attempt}", retryable=True)
            except UpdateError:
                reading = None
                state["deliveryChecksUnavailable"] += 1
                last = state.get("lastObservedVersion")
                detail = (f" Last confirmed version: {last['version']} ({last['build']})." if last else
                          " No installed version confirmed yet.")
                logger.warning("Apple Watch: check %d — verification unavailable; delivery is unknown.%s "
                               "Retrying; command details are in the run log.", attempt, detail)
            else:
                if reading is not None:
                    state["lastObservedVersion"] = reading
                    if reading != target:
                        logger.info("Apple Watch: check %d — reports %s (%s); waiting for %s (%s).",
                                    attempt, reading["version"], reading["build"], target["version"], target["build"])
                else:
                    logger.warning("Apple Watch: check %d — device did not return an Ironroad version; "
                                   "delivery is unknown. Retrying.", attempt)
            self.phase("installing")
            if reading == target:
                return reading
            self.sleep(self.delivery_interval)
        return None

    def install_pair(self, devices, products, version, build_number, force=False):
        failures = []
        self.phase("installing")
        paired = "iOS" in devices and "watchOS" in devices
        for platform, identifier in devices.items():
            state = self.status["devices"][platform]
            label = DEVICE_NAMES[platform]
            target = {"version": version, "build": build_number}
            try:
                logger.info("%s: checking installed version…", label)
                try:
                    before = self.installed(platform, identifier, f"{platform}-before")
                except UpdateError:
                    # This read only avoids redundant installs. A failed query
                    # must not prevent an already audited app from installing.
                    before = None
                    logger.warning("%s: version check unavailable; attempting the verified build installation…", label)
                if platform == "watchOS" and before is not None:
                    state["lastObservedVersion"] = before
                needs_install = force or before != target
                delivered, route, record = None, None, None
                # The phone's package embeds the Watch app; once the phone
                # install verifies, iOS usually delivers it to the Watch on
                # its own within a few minutes. Prefer that over the flaky
                # direct Mac→Watch tunnel install when it is plausible.
                attempt_wait = (needs_install and platform == "watchOS" and paired and not force
                               and self.delivery_timeout > 0
                               and self.status["devices"]["iOS"]["state"] in INSTALLED_STATES)
                if attempt_wait:
                    delivered = self._wait_for_watch_delivery(identifier, target)
                    if delivered is None:
                        logger.warning("%s: delivery not confirmed; trying direct installation…", label)
                    else:
                        route = "delivered by iPhone"
                if delivered is None:
                    if needs_install:
                        state["state"] = "installing"
                        self.phase("installing")
                        self.wait_for_unlock(platform, identifier)
                        logger.info("%s: installing %s (%s)…", label, version, build_number)
                        try:
                            record = self.device_result(["device", "install", "app", "--device", identifier,
                                                         products[platform]], f"{platform}-install")
                        except UpdateError:
                            # The direct install often fails because the phone
                            # is mid-delivery ("a coordinated install exists")
                            # or the tunnel dropped. The device's reason is only
                            # in the run log, so give the iPhone one more
                            # bounded chance whenever the wait applied.
                            if not attempt_wait:
                                raise
                            logger.warning("%s: direct install failed; giving the iPhone one more chance to deliver…", label)
                            delivered = self._wait_for_watch_delivery(identifier, target, announce=False)
                            if delivered is None:
                                raise
                            route = "delivered by iPhone"
                        if delivered is None:
                            logger.info("%s: verifying installed version…", label)
                            if platform == "watchOS":
                                route = "direct install"
                    else:
                        logger.info("%s: already up to date; confirming the version…", label)
                if delivered is not None:
                    after = delivered
                else:
                    try:
                        after = self.installed(platform, identifier, f"{platform}-after")
                    except UpdateError:
                        after = None
                    if after is None:
                        # Empty app lists can be transient too. Retry only the
                        # idempotent read, never the installation; an install
                        # record is still required if both reads are unavailable.
                        logger.warning("%s: version read unavailable; retrying installed-version verification once…", label)
                        try:
                            after = self.installed(platform, identifier, f"{platform}-after-retry")
                        except UpdateError:
                            if not (record or {}).get("installedApplications"):
                                raise
                            after = None
                    if platform == "watchOS" and after is not None:
                        state["lastObservedVersion"] = after
                    if after is None and record is not None:
                        after = self.confirm_from_install_record(platform, identifier, record, products[platform],
                                                                 build_number)
                    elif after is None:
                        raise UpdateError(f"The {label} did not list Ironroad, so its installed version could not be read back.")
                    elif after != target:
                        raise UpdateError("Installed version did not match the built product.")
                verdict = READBACK_UNAVAILABLE if "readback" in after else VERIFIED
                state.update(after, state=verdict)
                if route:
                    state["route"] = route
                self.phase("installing")
                if verdict == VERIFIED:
                    logger.info("%s: installed and verified — %s (%s)%s", label, version, build_number,
                               ", delivered by iPhone" if route == "delivered by iPhone" else "")
                else:
                    logger.warning("%s: installed %s (%s); %s", label, version, build_number, after["readback"])
                try:
                    state["notice"] = self.send_notice(platform, identifier, version, build_number)
                except (UpdateError, PushError, OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
                    state["noticeError"] = str(error)
                    logger.error("%s: notification failed — %s", label, error)
                    failures.append(platform)
            except (UpdateError, PushError, OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
                state["error"] = str(error)
                if state["state"] not in INSTALLED_STATES:
                    state["state"] = "not verified"
                    if platform == "watchOS":
                        state["recovery"] = ("Check the Watch connection in Xcode > Window > Devices and Simulators. "
                                             "For tunnel errors, keep the Watch unlocked near the iPhone and Mac, "
                                             "with Wi-Fi enabled on the same network. Retry after this run finishes; "
                                             "verified iPhone installs are retained.")
                        logger.warning("Apple Watch: %s", state["recovery"])
                logger.error("%s: %s — %s", label, state['state'], error)
                failures.append(platform)
            self.phase("installing")
        if failures:
            raise UpdateError("Update or acknowledgement incomplete for " + ", ".join(failures) +
                              ". See each device's error and rerun make -C tools update-local; verified installs are retained.")

    def run(self, args):
        self.status["only"] = args.only
        self.delivery_timeout = getattr(args, "watch_delivery_wait", 300)
        platforms = {"phone": ("iOS",), "watch": ("watchOS",), None: tuple(BUNDLES)}[args.only]
        self.phase("fetching")
        self.execute(["git", "-C", self.root, "fetch", "origin", "refs/heads/master:refs/remotes/origin/master"])
        revision = self.execute(["git", "-C", self.root, "rev-parse", "--verify", "origin/master^{commit}"])
        if args.revision:
            if not re.fullmatch(r"[0-9a-fA-F]{40}", args.revision):
                raise UpdateError("--revision requires an exact 40-character commit SHA.")
            revision = self.execute(["git", "-C", self.root, "rev-parse", "--verify", args.revision + "^{commit}"])
        if self.execute(["git", "-C", self.root, "rev-parse", "--is-shallow-repository"]) != "false":
            raise UpdateError("A complete Git history is required for stable build numbers.")
        build_number = self.execute(["git", "-C", self.root, "rev-list", "--count", revision])
        if not re.fullmatch(r"[1-9][0-9]*", build_number):
            raise UpdateError("Could not derive a build number from the source history.")
        # Keep operator candidates distinct from merged master even when two
        # branches have the same commit count. Master builds have no suffix.
        if args.revision:
            build_number += ".1"
        self.phase("checking", revision=revision, buildNumber=build_number,
                   source="explicit revision" if args.revision else "merged master")
        devices, udids = {}, {}
        if not args.build_only:
            listed = self.device_result(["list", "devices"], "devices")["devices"]
            selectors = {"iOS": args.phone, "watchOS": args.watch}
            devices = {platform: select_device(listed, platform, selectors[platform]) for platform in platforms}
            for platform, identifier in devices.items():
                record = next(device for device in listed if device["identifier"] == identifier)
                udid = record.get("hardwareProperties", {}).get("udid")
                if not isinstance(udid, str) or not udid:
                    raise UpdateError(f"The {DEVICE_NAMES[platform]} hardware UDID is unavailable; cannot validate provisioning.")
                udids[platform] = udid
        self.status["devices"] = {platform: {"state": "pending", "identifier": identifier}
                                  for platform, identifier in devices.items()}
        if args.check:
            for platform, identifier in devices.items():
                installed = self.installed(platform, identifier, f"{platform}-check")
                self.status["devices"][platform].update(installed or {})
                if installed:
                    state = "matches target build" if installed["build"] == build_number else "update available"
                elif self.app_list_available(platform, identifier, f"{platform}-check-all-apps") is False:
                    state = "installed version unknown: the device listed no apps"
                else:
                    state = "update available"
                self.status["devices"][platform]["state"] = state
            self.phase("checked")
            return
        self.phase("preparing")
        source = self.prepare_checkout(revision)
        self.execute([source / "tools/scripts/regenerate-project.sh", "--check"], cwd=source)
        self.release_log_notice(source, revision)
        try:
            app_version = str(release_number(source))
        except VersionError as error:
            raise UpdateError(str(error)) from error
        self.phase("building")
        logger.info("Devices can stay locked while the apps build; any unlock request comes just before installation.")
        derived = self.directory / "build"
        # Building does not need a debugger-ready device. Xcode's physical Watch
        # destination can stay unavailable even when devicectl can install and
        # its developer disk image is usable. Verify actual device membership
        # in every selected app/extension profile below, before any install.
        watch_only = args.only == "watch"
        platform = "watchOS" if watch_only else "iOS"
        self.execute(["xcodebuild", "-project", "app/Ironroad.xcodeproj", "-scheme",
                      "IronroadWatch" if watch_only else "Ironroad",
                      "-configuration", "Debug", "-destination", f"generic/platform={platform}",
                      "-derivedDataPath", derived, "-clonedSourcePackagesDirPath", self.directory / "packages",
                      "-allowProvisioningUpdates", "-allowProvisioningDeviceRegistration",
                      "-disableAutomaticPackageResolution", "-onlyUsePackageVersionsFromResolvedFile",
                      f"MARKETING_VERSION={app_version}",
                      f"CURRENT_PROJECT_VERSION={build_number}", f"IRONROAD_SOURCE_REVISION={revision}",
                      "build"], cwd=source, timeout=3600, build=True)
        self.phase("verifying")
        app = derived / ("Build/Products/Debug-watchos/Ironroad.app" if watch_only else
                         "Build/Products/Debug-iphoneos/Ironroad.app")
        products, version = audit_products(app, revision, build_number, watch_only=watch_only)
        self.execute([sys.executable, source / "tools/scripts/verify-push-build-metadata.py", "--watch-app" if watch_only else "--app", app,
                      "--expected-environment", "development"], cwd=source)
        for extension in app.rglob("*.appex"):
            self.execute(["codesign", "--verify", "--strict", extension])
        self.status["provisioning"] = audit_device_profiles(products, udids)
        self.status["version"] = version
        if args.build_only:
            self.phase("built", product=str(app), deviceEligibility="not checked (build-only has no selected hardware)")
            return
        # Branch commit counts can coincide; an explicit candidate always installs.
        self.install_pair(devices, products, version, build_number, force=bool(args.revision))
        self.phase("complete")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--background", action="store_true", help="Start a detached update with a persistent log.")
    mode.add_argument("--status", action="store_true", help="Show the last run, without contacting devices.")
    mode.add_argument("--check", action="store_true", help="Fetch master and compare installed build numbers; do not install.")
    parser.add_argument("--phone", help="Select a paired iPhone, or an iPad, by name or identifier.")
    parser.add_argument("--watch", help="Select a paired Watch by name or identifier if several are paired.")
    parser.add_argument("--only", choices=("phone", "watch"), help="Update/check only this device; defaults to both.")
    parser.add_argument("--revision", help="Developer verification only: build an explicit committed SHA instead of master.")
    parser.add_argument("--build-only", action="store_true", help="Build/audit selected apps without device eligibility checks or installation.")
    parser.add_argument("--watch-delivery-wait", type=int, default=300, metavar="SECONDS",
                        help="Seconds to wait for the iPhone to deliver its embedded Watch app before "
                             "falling back to a direct install; 0 disables the wait (default: 300).")
    parser.add_argument("--worker-directory", type=Path, help=argparse.SUPPRESS)
    parser.add_argument("--lock-fd", type=int, help=argparse.SUPPRESS)
    args = parser.parse_args(argv)
    if args.build_only and (args.check or args.status):
        parser.error("--build-only cannot be combined with --check or --status")
    if args.check and args.revision:
        parser.error("--check compares installed builds with merged master only")
    os.umask(0o077)
    directory = state_directory()
    if args.status:
        show_status(directory)
        return 0
    try:
        if args.lock_fd is None:
            with update_lock(directory) as lock:
                run_directory = directory / "runs" / (datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ") + "-" + uuid.uuid4().hex[:8])
                run_directory.mkdir(mode=0o700, parents=True)
                status = {"phase": "starting", "startedAt": now(), "log": str(run_directory / "update.log"), "devices": {}}
                atomic_json(directory / "status.json", status)
                if args.background:
                    child_args = [sys.executable, str(Path(__file__).resolve()), "--worker-directory", str(run_directory),
                                  "--lock-fd", str(lock.fileno())]
                    for flag, value in (("--phone", args.phone), ("--watch", args.watch), ("--only", args.only),
                                        ("--revision", args.revision)):
                        if value:
                            child_args.extend([flag, value])
                    if args.build_only:
                        child_args.append("--build-only")
                    if args.watch_delivery_wait != 300:
                        child_args.extend(["--watch-delivery-wait", str(args.watch_delivery_wait)])
                    with (run_directory / "update.log").open("a") as log:
                        subprocess.Popen(child_args, cwd=ROOT, stdin=subprocess.DEVNULL, stdout=log, stderr=log,
                                         start_new_session=True, pass_fds=(lock.fileno(),))
                    print("Ironroad app update started in the background.")
                    print(f"Log: {run_directory / 'update.log'}")
                    print(f"Check progress: make -C {shlex.quote(str(ROOT))} update-status")
                    return 0
                with (run_directory / "update.log").open("a", buffering=1) as log:
                    with redirect_stdout(RunOutput(sys.stdout, log)), redirect_stderr(RunOutput(sys.stderr, log)):
                        return foreground(directory, run_directory, status, args)
        # The parent's open-file-description lock remains held by this child.
        os.fstat(args.lock_fd)
        run_directory = args.worker_directory.resolve()
        if run_directory.parent != (directory / "runs").resolve():
            raise UpdateError("Invalid worker directory.")
        with (run_directory / "update.log").open("a", buffering=1) as log:
            with redirect_stdout(RunOutput(None, log)), redirect_stderr(RunOutput(None, log)):
                return foreground(directory, run_directory, read_status(directory), args)
    except (UpdateError, OSError, ValueError, subprocess.SubprocessError) as error:
        print(f"Ironroad update: {error}", file=sys.stderr)
        return 1


def foreground(directory, run_directory, status, args):
    updater = Updater(directory, run_directory, status)
    status["pid"] = os.getpid()
    try:
        updater.run(args)
        return 0
    except KeyboardInterrupt:
        updater.phase("interrupted", error="Update interrupted. Verified installs are retained; run make -C tools update-local to retry.")
        return 130
    except (UpdateError, OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
        updater.phase("failed", error=str(error))
        return 1
    finally:
        print(f"\nUpdate result: {status['phase']}", flush=True)
        show_device_results(status)
        if status.get("error"):
            print(status["error"], flush=True)
        print("Full log: " + str(status['log']), flush=True)
        print("Saved receipt: " + str(run_directory / "receipt.json"), flush=True)


if __name__ == "__main__":
    raise SystemExit(main())
