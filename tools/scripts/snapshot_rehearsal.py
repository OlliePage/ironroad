#!/usr/bin/env python3
"""Snapshot-backed migration rehearsal for a production release.

Runs sections 2 and 3 of docs/operations/production-runbook.md from the
operator's Mac, which needs `fly` signed in to the ironroad app plus `sqlite3`
and Docker. Every command is printed before it
runs, and long output streams as it arrives. Each production mutation (a
snapshot, a restored volume, an isolated Machine, starting or stopping that
Machine, pushing the release image) asks for a typed "yes" first. Nothing is
ever deleted: the rehearsal volume and Machine are kept until the drill is
signed off, as the runbook requires, and cleanup is a separate reviewed action.

The copy holds every player's records. So while anybody but the owner has an
account, the steps that make or use it refuse to run for an AI assistant, and
Ollie runs them himself. tools/scripts/rehearse_on_fly.py makes no copy; it is
not in use yet.

Private database copies stay under this checkout's shared Git directory in
ironroad-rehearsals/<label>/, mode 0700 directories and 0600 files, never in
the working tree. Every download, rehearsal attempt and boot check gets its
own numbered folder, copy and log; an earlier attempt's copy is never reused.

The release image applies the migrations itself, on a copy of the snapshot, so
nothing is compiled on this Mac: a release must take 20 minutes at most.
`--local-build` also compiles this checkout and runs its migrations here first,
as every release did before 23 December 2026.

The boot check starts the release image twice on a copy of the snapshot, then
starts the image production runs now on a copy of the result, to show whether
the release could be undone. `report` and `predeploy` say how that went. It
never stops a deploy, and the command to go back is only ever printed.

    python3 tools/scripts/snapshot_rehearsal.py all            # every rehearsal step, in order
    python3 tools/scripts/snapshot_rehearsal.py status         # what has been done
    python3 tools/scripts/snapshot_rehearsal.py <step>         # inventory | snapshot | restore |
                                                         # fetch | stop | rehearse |
                                                         # bootcheck | report
    python3 tools/scripts/snapshot_rehearsal.py predeploy      # before AND after `fly deploy`
    python3 tools/scripts/snapshot_rehearsal.py freshsnapshot  # a new snapshot just before deploy

With --local-build, the Swift builds default to this Mac's external SSD. On the laptop,
name a local build/cache root once, from ~/Developer/ironroad; it is saved and
reused:

    python3 tools/scripts/snapshot_rehearsal.py all --local-build --build-work-root "$PWD/.git/snapshot-rehearsal-build"
"""

import argparse
import contextlib
import datetime
import json
import os
from pathlib import Path
import plistlib
import re
import secrets
import shlex
import shutil
import sqlite3
import subprocess
import sys
import threading
import time
import tomllib

from approved_ssd import approved_volume
from slow_mac import time_limit


ROOT = Path(__file__).resolve().parents[2]
BUILD_SSD, BUILD_SSD_UUID = approved_volume()
DEFAULT_BUILD_ROOT = (
    BUILD_SSD / "MacOffload/Development/Scratch/ironroad/snapshot-rehearsal"
)
APP = "ironroad"
REGION = "lhr"
CANONICAL_VOLUME_NAME = "ironroad_data"
DATABASE = "ironroad.sqlite"
DATABASE_FILES = (DATABASE, DATABASE + "-wal", DATABASE + "-shm")
FLY = os.environ.get("IRONROAD_FLY", "fly")
DOCKER = os.environ.get("IRONROAD_DOCKER", "docker")
STEPS = (
    "inventory",
    "snapshot",
    "restore",
    "fetch",
    "stop",
    "rehearse",
    "bootcheck",
    "report",
)
EXTRA_STEPS = ("predeploy", "freshsnapshot", "status")
# The steps that bring the live data to this Mac, or work on it here.
COPY_STEPS = ("restore", "fetch", "rehearse", "bootcheck")
LABEL_PATTERN = r"[a-z0-9-]{1,10}"
POLL_SECONDS = float(os.environ.get("IRONROAD_POLL_SECONDS", "5"))
SNAPSHOT_WAIT_SECONDS = 900
# The Mac's clock and Fly's can disagree by a few seconds. A snapshot missing
# from the pre-request listing and stamped no earlier than this before the
# request is accepted as the one this run asked for.
CLOCK_ALLOWANCE = datetime.timedelta(seconds=60)
# No document in this repository pins down Fly's snapshot status words, so
# they are grouped by meaning. A status in none of these groups is shown to
# the operator rather than guessed at.
SNAPSHOT_DONE = {
    "created",
    "complete",
    "completed",
    "succeeded",
    "success",
    "ready",
    "available",
}
SNAPSHOT_WAITING = {
    "pending",
    "running",
    "scheduled",
    "creating",
    "in_progress",
    "queued",
    "started",
}
SNAPSHOT_FAILED = {"failed", "error", "errored", "cancelled", "canceled"}
GONE = {"destroyed", "destroying", "pending_destroy", "deleted"}
# Untracked files under these paths change what is built and rehearsed.
BUILD_INPUTS = (
    "game/sources",
    "game/tests",
    "app/sources/Shared",
    "game/Package.swift",
    "game/Package.resolved",
    "tools/scripts",
    "tools/qa",
    "game/deploy",
)
# What the server program is compiled from, as the Dockerfile copies it. A test or
# fly.toml changes none of it.
SERVER_SOURCE = ("game/sources", "app/sources/Shared/Orchestration", "game/Package.swift", "game/Package.resolved",
                 "game/deploy/Dockerfile", "game/deploy/Dockerfile.dockerignore")
# What gives the server its settings, and where a release from before 29 December 2026 has it.
FLY_TOML = "game/deploy/fly.toml"
OLD_FLY_TOML = "fly.toml"
RELEASE_LIMIT_MINUTES = 20
LISTENING = "Server started and listening"
# Said once each account's two XP logs have been set side by side.
COMPARED = "Compared the XP logs"
XP_HISTORY = "v121-xp-history"
CLEAN_SHUTDOWN = "Shut down cleanly"
# How the Swift runtime begins its report of a crash. Under an emulator the
# process can then stay there for good.
CRASH = re.compile(r"\*\*\* (Signal \d+|Program crashed)")
GAVE_UP = " failed ***"
# What the live server answers to someone without a key: section 5 of the
# production runbook. The summary says 503 while Fly holds no operator's key.
KEYLESS_READS = (
    ("/health", ("200",)),
    ("/skills", ("401",)),
    ("/equipment", ("401",)),
    ("/energy/workout-debits?after=0&limit=1", ("401",)),
    ("/operator/summary", ("401", "503")),
)


class RehearsalError(Exception):
    pass


class Result:
    def __init__(self, returncode, stdout, stderr):
        self.returncode = returncode
        self.stdout = stdout
        self.stderr = stderr


class CommandFailed(RehearsalError):
    def __init__(self, arguments, result):
        super().__init__(f"`{shlex.join(arguments[:3])} …` exited {result.returncode}.")
        self.result = result


class CommandTimedOut(RehearsalError):
    def __init__(self, arguments, seconds, result):
        super().__init__(
            f"`{shlex.join(arguments[:3])} …` did not finish within {seconds} seconds."
        )
        self.result = result


def local_limit(seconds):
    """A time limit for something this Mac does, longer on one called slow."""
    try:
        return time_limit(seconds)
    except ValueError as error:
        raise RehearsalError(str(error)) from error


def fly_environment():
    """The environment for a Fly command: it runs a background helper of its own
    (FLY_AGENT_ISOLATED, flyctl v0.5). The shared one can hold a dead tunnel, and
    then every connection waits on it. The private one puts its socket in the
    temporary folder, so it is left out where that path would be too long."""
    socket = os.path.join(os.environ.get("TMPDIR", "/tmp"), "fly-agent-0123456789/agent.sock")
    if len(socket) > 100:
        return None
    return {"FLY_AGENT_ISOLATED": "1", **os.environ}


def run(
    arguments,
    *,
    echo=True,
    check=True,
    timeout=600,
    cwd=None,
    log=None,
    show_stderr=True,
):
    """Print the command, then stream its output while it runs.

    stdout is shown unless `echo` is false (JSON listings are summarised
    instead, and the /data listing is filtered); stderr is always shown. stdin
    is closed, so a tool that wants to prompt fails at once instead of waiting
    on a question nobody can see.
    """
    arguments = [str(argument) for argument in arguments]
    timeout = local_limit(timeout)
    print("$ " + shlex.join(arguments), flush=True)
    lock = threading.Lock()
    if log is not None:
        log.write("$ " + shlex.join(arguments) + "\n")
        log.flush()
    try:
        process = subprocess.Popen(
            arguments,
            text=True,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            cwd=cwd,
            env=fly_environment() if arguments[0] == FLY else None,
            bufsize=1,
        )
    except FileNotFoundError as error:
        raise RehearsalError(
            f"`{arguments[0]}` is not installed or not on PATH."
        ) from error
    collected = {"out": [], "err": []}

    def pump(stream, key, terminal, show):
        for line in stream:
            collected[key].append(line)
            with lock:
                if show:
                    terminal.write(line)
                    terminal.flush()
                if log is not None:
                    log.write(line)
                    log.flush()

    threads = [
        threading.Thread(
            target=pump, args=(process.stdout, "out", sys.stdout, echo), daemon=True
        ),
        threading.Thread(
            target=pump,
            args=(process.stderr, "err", sys.stderr, show_stderr),
            daemon=True,
        ),
    ]
    for thread in threads:
        thread.start()
    timed_out = False
    try:
        process.wait(timeout=timeout)
    except subprocess.TimeoutExpired:
        timed_out = True
        process.kill()
        process.wait()
    for thread in threads:
        thread.join(timeout=10)
    result = Result(
        process.returncode, "".join(collected["out"]), "".join(collected["err"])
    )
    if timed_out:
        raise CommandTimedOut(arguments, timeout, result)
    if check and result.returncode:
        raise CommandFailed(arguments, result)
    return result


def parse_json(text):
    try:
        return json.loads(text)
    except json.JSONDecodeError:
        # Tolerate a notice printed ahead of the document (a flyctl update
        # hint, say): parse from the first line that opens JSON.
        lines = text.splitlines()
        for index, line in enumerate(lines):
            if line.lstrip().startswith(("[", "{")):
                try:
                    return json.loads("\n".join(lines[index:]))
                except json.JSONDecodeError:
                    continue
        raise


def json_output(arguments, *, timeout=300):
    result = run(arguments, echo=False, timeout=timeout)
    try:
        value = parse_json(result.stdout)
    except json.JSONDecodeError as error:
        print(result.stdout.rstrip())
        raise RehearsalError(
            f"`{shlex.join(str(a) for a in arguments)}` did not return JSON."
        ) from error
    count = len(value) if isinstance(value, list) else 1
    print(f"  ({count} JSON record{'' if count == 1 else 's'})")
    return value


def answer(prompt):
    try:
        return input(prompt).strip()
    except EOFError:
        return ""


def confirm(
    action,
    kind="PRODUCTION MUTATION",
    *,
    state=None,
    preapprove=False,
    preapprovable=False,
):
    print(f"\n{kind}: {action}")
    if preapprove and preapprovable:
        print("Pre-approved at start (--preapprove-rehearsal): yes")
        if state is not None:
            with getattr(state, "lock", contextlib.nullcontext()):
                record = list(state["preapproved"] or [])
                record.append({"action": action, "kind": kind, "at": now()})
                state.update(preapproved=record)
        return
    if answer('Type "yes" to continue, anything else to stop: ') != "yes":
        raise RehearsalError(
            "Stopped at your answer, before the change; nothing was changed by this step."
        )


def ask_id(prompt, pattern):
    """IDs are read from stdin, never from arguments, and checked for shape."""
    value = answer(prompt).strip("'\"").replace("\\", "")
    if not re.fullmatch(pattern, value):
        raise RehearsalError(f"{value!r} does not look like the expected identifier.")
    return value


def now():
    return datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds")


def parse_time(value):
    """Fly prints RFC 3339 with up to nine fractional digits; Python 3.9 takes six."""
    if not isinstance(value, str) or not value.strip():
        return None
    text = value.strip().replace("Z", "+00:00")
    text = re.sub(r"^(\d{4}-\d\d-\d\d) ", r"\1T", text)
    text = re.sub(r"(\.\d{6})\d+", r"\1", text)
    try:
        parsed = datetime.datetime.fromisoformat(text)
    except ValueError:
        return None
    if parsed.tzinfo is None:
        parsed = parsed.replace(tzinfo=datetime.timezone.utc)
    return parsed


def field(record, *names):
    """Case-insensitive lookup: `fly releases --json` keys are capitalised."""
    if not isinstance(record, dict):
        return None
    lowered = {key.lower(): value for key, value in record.items()}
    for name in names:
        if name.lower() in lowered:
            return lowered[name.lower()]
    return None


def rehearsal_base():
    common = subprocess.run(
        ["git", "-C", str(ROOT), "rev-parse", "--git-common-dir"],
        text=True,
        capture_output=True,
        check=True,
    ).stdout.strip()
    return (ROOT / common).resolve() / "ironroad-rehearsals"


def unfinished_labels(base, verified_too=False):
    """Rehearsal folders whose release has not been verified after deploy, or
    with `verified_too` every one, most recently touched first."""
    if not base.exists():
        return []
    found = []
    for path in base.iterdir():
        receipt = path / "state.json"
        if not path.is_dir() or not receipt.exists():
            continue
        try:
            values = json.loads(receipt.read_text())
        except (OSError, json.JSONDecodeError):
            continue
        if verified_too or not values.get("post_deploy_verified_at"):
            found.append((receipt.stat().st_mtime, path.name))
    return [name for _, name in sorted(found, reverse=True)]


def is_live(base, label):
    """Whether the release rehearsed under this name went live and passed its check."""
    try:
        values = json.loads((base / label / "state.json").read_text())
    except (OSError, json.JSONDecodeError):
        return False
    return bool(values.get("post_deploy_verified_at"))


STALE_REHEARSAL = datetime.timedelta(hours=48)


def rehearsal_age(directory):
    """How long ago a rehearsal began: its inventory time, else the receipt's."""
    receipt = directory / "state.json"
    started = None
    try:
        started = parse_time(json.loads(receipt.read_text()).get("inventory_at"))
    except (OSError, json.JSONDecodeError):
        pass
    if started is None:
        started = datetime.datetime.fromtimestamp(
            receipt.stat().st_mtime, datetime.timezone.utc
        )
    return datetime.datetime.now(datetime.timezone.utc) - started


def format_age(age):
    hours = int(age.total_seconds() // 3600)
    return f"{hours // 24} days {hours % 24} hours" if hours >= 24 else f"{hours} hours"


def command(state, step, *extra):
    """Every follow-up command names its --label, so it survives midnight."""
    return shlex.join(
        [
            "python3",
            "tools/scripts/snapshot_rehearsal.py",
            step,
            "--label",
            state["label"],
            *extra,
        ]
    )


class State:
    def __init__(self, label):
        self.base = rehearsal_base()
        self.directory = self.base / label
        self.directory.mkdir(mode=0o700, parents=True, exist_ok=True)
        os.chmod(self.base, 0o700)
        os.chmod(self.directory, 0o700)
        self.path = self.directory / "state.json"
        self.values = (
            json.loads(self.path.read_text())
            if self.path.exists()
            else {"label": label}
        )
        # The early image build writes its notes beside the other steps.
        self.lock = threading.RLock()

    def __getitem__(self, key):
        return self.values.get(key)

    def update(self, **values):
        with self.lock:
            self.values.update(values)
            # Write beside, then replace: an interrupted write never leaves a
            # half-written receipt where the last good one was.
            temporary = self.path.with_name("state.json.writing")
            temporary.write_text(
                json.dumps(self.values, indent=2, sort_keys=True) + "\n"
            )
            os.chmod(temporary, 0o600)
            os.replace(temporary, self.path)

    def require(self, *keys):
        missing = [key for key in keys if not self.values.get(key)]
        if missing:
            raise RehearsalError(
                "Run the earlier steps first; missing: " + ", ".join(missing)
            )


def private_directory(path):
    path.mkdir(mode=0o700, parents=True, exist_ok=False)
    os.chmod(path, 0o700)
    return path


def next_numbered(parent, prefix):
    number = 1
    while (parent / f"{prefix}-{number}").exists():
        number += 1
    return number


def private_file(path, text):
    descriptor = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(descriptor, "w") as handle:
        handle.write(text)


# ---------------------------------------------------------------- Fly reads


def mount_volumes(machine):
    config = machine.get("config") or {}
    return [
        mount.get("volume")
        for mount in config.get("mounts") or []
        if mount.get("volume")
    ]


def lifecycle(record):
    return str(record.get("state") or "").lower()


def describe(machine):
    config = machine.get("config") or {}
    metadata = config.get("metadata") or {}
    flags = [
        key for key in ("fly_process_group", "fly_platform_version") if key in metadata
    ]
    image_ref = machine.get("image_ref") or {}
    return (
        f"{machine.get('id')}  {machine.get('state')}  image={config.get('image')}"
        f"  digest={image_ref.get('digest') or '-'}  volumes={','.join(mount_volumes(machine)) or '-'}"
        f"  services={len(config.get('services') or [])}  deploy-metadata={','.join(flags) or 'none'}"
    )


def read_machines():
    machines = json_output([FLY, "machine", "list", "-a", APP, "--json"])
    if not isinstance(machines, list):
        raise RehearsalError("`fly machine list --json` did not return a list.")
    return machines


def read_volumes():
    volumes = json_output([FLY, "volumes", "list", "-a", APP, "--json"])
    if not isinstance(volumes, list):
        raise RehearsalError("`fly volumes list --json` did not return a list.")
    return volumes


def serving_identity(machines, volumes):
    """The serving Machine is the one the ironroad_data volume is attached to.

    Deriving it from the volume rather than from "the started Machine" means a
    started rehearsal Machine can never be mistaken for it.
    """
    canonical = [
        v
        for v in volumes
        if v.get("name") == CANONICAL_VOLUME_NAME and lifecycle(v) not in GONE
    ]
    if len(canonical) != 1:
        raise RehearsalError(
            f"Expected exactly one {CANONICAL_VOLUME_NAME} volume, found {len(canonical)}; "
            "the runbook's topology does not hold, so nothing more is done."
        )
    volume = canonical[0]
    attached = volume.get("attached_machine_id") or ""
    mounting = [m for m in machines if volume.get("id") in mount_volumes(m)]
    if attached:
        if any(m.get("id") != attached for m in mounting):
            raise RehearsalError(
                f"{volume.get('id')} says it is attached to {attached}, but another Machine lists it as a mount."
            )
        matches = [m for m in machines if m.get("id") == attached]
        if len(matches) != 1:
            raise RehearsalError(
                f"The attached Machine {attached} is not in `fly machine list`."
            )
        machine = matches[0]
    else:
        if len(mounting) != 1:
            raise RehearsalError(
                f"{volume.get('id')} has no attached_machine_id in the listing, and {len(mounting)} Machines mount it."
            )
        machine = mounting[0]
        print(
            "  (the volume listing has no attached_machine_id; used the one Machine that mounts it)"
        )
    return machine, volume


def read_topology(state=None):
    """Read Machines and volumes; once inventory is recorded, insist it still holds."""
    machines = read_machines()
    volumes = read_volumes()
    serving, canonical = serving_identity(machines, volumes)
    if state is not None and state["serving_machine"]:
        if (
            serving.get("id") != state["serving_machine"]
            or canonical.get("id") != state["canonical_volume"]
        ):
            raise RehearsalError(
                f"The serving Machine or canonical volume changed since inventory "
                f"(recorded {state['serving_machine']} / {state['canonical_volume']}, now "
                f"{serving.get('id')} / {canonical.get('id')}). Stop and start again with a new --label."
            )
    return machines, volumes, serving, canonical


def rehearsal_run_image(state):
    """The reference `fly machine run` is given for the rehearsal Machine.

    flyctl appends the digest Fly resolves to whatever reference the API hands
    back. Since at least flyctl v0.4.107 (25 Sep 2026) that is the reference as
    given, so a digest reference comes out as `repo@sha256:X@sha256:X`, which
    Fly rejects as an invalid image identifier. The serving image's tag avoids
    that; `verify_rehearsal_machine` then proves the Machine got the inventoried
    digest, so a tag that had moved is refused rather than trusted.
    """
    image_ref = state["image_ref"] or {}
    tag = image_ref.get("tag")
    if not tag:
        return state["image_digest_ref"]
    registry = image_ref.get("registry") or "registry.fly.io"
    repository = image_ref.get("repository") or APP
    return f"{registry}/{repository}:{tag}"


def verify_rehearsal_machine(state, machines, serving):
    """The rehearsal Machine must be the isolated one this run made or adopted."""
    matches = [m for m in machines if m.get("id") == state["rehearsal_machine"]]
    if len(matches) != 1:
        raise RehearsalError(
            f"The rehearsal Machine {state['rehearsal_machine']} is not listed."
        )
    machine = matches[0]
    config = machine.get("config") or {}
    problems = []
    if machine.get("id") == serving.get("id"):
        problems.append("it is the Machine attached to ironroad_data")
    volumes = mount_volumes(machine)
    if volumes != [state["rehearsal_volume"]]:
        problems.append(
            f"it mounts {volumes or 'nothing'}, not only {state['rehearsal_volume']}"
        )
    if state["canonical_volume"] in volumes:
        problems.append("it mounts the canonical volume")
    if config.get("services"):
        problems.append(
            f"it has {len(config['services'])} service(s), so the proxy could route to it"
        )
    metadata = config.get("metadata") or {}
    for key in ("fly_process_group", "fly_platform_version"):
        if key in metadata:
            problems.append(
                f"its metadata has {key}={metadata[key]!r}, so `fly deploy` would manage it"
            )
    digest = (machine.get("image_ref") or {}).get("digest")
    if digest != inventory_digest(state):
        problems.append(
            f"it runs image {digest or 'with no digest'}, not the serving image {inventory_digest(state)}"
        )
    command = (config.get("init") or {}).get("cmd")
    if command and list(command) != ["sleep", "infinity"]:
        problems.append(f"its command is {command}, not sleep infinity")
    if lifecycle(machine) in GONE:
        problems.append(f"it is {machine.get('state')}")
    print("  rehearsal Machine: " + describe(machine))
    if problems:
        raise RehearsalError(
            f"Refusing to use {machine.get('id')}: " + "; ".join(problems) + "."
        )
    return machine


def wait_for_machine(state, wanted, timeout=300):
    """Poll `fly machine list` until the rehearsal Machine is in a wanted state,
    re-checking its isolation on every read."""
    deadline = time.monotonic() + timeout
    last = None
    while True:
        machines, _, serving, _ = read_topology(state)
        machine = verify_rehearsal_machine(state, machines, serving)
        current = lifecycle(machine)
        if current != last:
            print(f"  {machine.get('id')} is {current}.")
            last = current
        if current in wanted:
            return machine
        if current in GONE or current == "failed":
            raise RehearsalError(
                f"The rehearsal Machine is {current}; it cannot be used."
            )
        if time.monotonic() > deadline:
            raise RehearsalError(
                f"The rehearsal Machine is still {current} after {timeout} seconds "
                f"(wanted {', '.join(sorted(wanted))}). Re-run the same command to keep waiting."
            )
        time.sleep(POLL_SECONDS)


def releases():
    # --image asks flyctl to include each release's image reference.
    listed = json_output([FLY, "releases", "-a", APP, "--image", "--json"])
    if not isinstance(listed, list) or not listed:
        raise RehearsalError("`fly releases --json` returned no releases.")

    def version(release):
        try:
            return int(str(field(release, "version")).lstrip("v"))
        except ValueError:
            return -1

    return max(listed, key=version), listed


def release_image(release):
    image = field(release, "imageref", "image_ref", "image")
    if isinstance(image, dict):
        return json.dumps(image, sort_keys=True)
    return str(image or "")


def release_version_of(release):
    """A missing version must never compare equal to another missing one."""
    raw = field(release, "version")
    try:
        return int(str(raw).lstrip("v"))
    except ValueError:
        raise RehearsalError(
            f"`fly releases --json` shows no usable version for the newest release (got {raw!r}). "
            "Without it the script cannot tell whether a deploy has happened, so it stops."
        ) from None


def serving_digest_of(serving):
    """A missing digest must never compare equal to another missing one."""
    digest = (serving.get("image_ref") or {}).get("digest") or ""
    if not re.fullmatch(r"sha256:[0-9a-f]{64}", digest):
        raise RehearsalError(
            f"`fly machine list --json` shows no image digest for the serving Machine "
            f"{serving.get('id')} (got {digest!r}). Without it the script cannot tell which image "
            "production runs, so it stops."
        )
    return digest


def other_settings(serving, settings):
    """The names of the settings in which the live server differs from these. Fly adds
    a few of its own."""
    running = (serving.get("config") or {}).get("env") or {}
    asked_for = {name for name in running if name != "PRIMARY_REGION" and not name.startswith("FLY_")}
    return sorted(name for name in settings.keys() | asked_for if running.get(name) != settings.get(name))


def settings_path(commit):
    """Where fly.toml is in a commit, or None when it is not known here."""
    return next((path for path in (FLY_TOML, OLD_FLY_TOML)
                 if not git("cat-file", "-e", f"{commit}:{path}", check=False).returncode), None)


def committed_settings(commit):
    return git("show", f"{commit}:{settings_path(commit) or FLY_TOML}", echo=False).stdout


def settings_commit(serving):
    """The commit whose fly.toml the live server has its settings from, or None. An
    image built here has its commit in its tag. It is believed only when the Machine
    has exactly the settings of that commit."""
    named = re.fullmatch(r"rehearsed-([0-9a-f]{12})", (serving.get("image_ref") or {}).get("tag") or "")
    if not named or not settings_path(named[1]):
        return None
    return None if other_settings(serving, server_settings(named[1])) else named[1]


def inventory_digest(state):
    reference = state["image_digest_ref"] or ""
    if "@sha256:" not in reference:
        raise RehearsalError("The receipt has no serving image digest from inventory.")
    return reference.split("@", 1)[1]


def production_marker(state):
    """READ-ONLY: what a deploy would change — the newest release and the
    serving Machine's image digest. Both must be present."""
    _, _, serving, _ = read_topology(state)
    newest, _ = releases()
    return {
        "release_version": release_version_of(newest),
        "serving_digest": serving_digest_of(serving),
    }


def require_unchanged_production(state):
    """What production runs now, which must still be what the inventory saw:
    after any deploy, this rehearsal's snapshot, copy and answers are out of date."""
    found = production_marker(state)
    recorded = {
        "release_version": release_version_of({"version": state["release_version"]}),
        "serving_digest": inventory_digest(state),
    }
    if found != recorded:
        raise RehearsalError(
            f"Production has changed since the inventory of rehearsal {state['label']} (release "
            f"v{recorded['release_version']} then, v{found['release_version']} now), so this rehearsal is "
            "over. Start a new one with --label <new name>."
        )
    return found


# ------------------------------------------------- whose records a copy holds


def run_by_an_assistant():
    """Whether an AI assistant started this. Claude Code and Codex mark every command
    they run. Without a mark there must still be a person at a terminal."""
    marked = any(name in ("CLAUDECODE", "AI_AGENT") or name.startswith("CODEX_") for name in os.environ)
    return marked or not sys.stdin.isatty()


def other_accounts(state):
    """READ-ONLY: how many people besides the owner have an account on the live
    server, or None if that cannot be told. Their names stay in this program."""
    asked = ["setpriv", "--reuid=10001", "--regid=10001", "--clear-groups", "/app/ironroad-server", "list-users"]
    try:
        _, _, serving, _ = read_topology()
        listed = run(
            [FLY, "ssh", "console", "-q", "-a", APP, "--machine", serving["id"], "-C", shlex.join(asked)],
            echo=False, show_stderr=False, check=False, timeout=120,
        )
    except RehearsalError:
        return None
    players = re.findall(r"^(\S+)\tbag items: \d+\ttables: \d+\s*$", listed.stdout, re.M)
    if listed.returncode or "owner" not in players:
        return None
    return len(players) - 1


def refuse_a_copy_to_an_assistant(state):
    """Decision D9 of 22 December 2026: AI assistants never see other players'
    records, or a copy of the live database once one is on it. Asked again
    right before the download, because anybody may sign up in between."""
    if not run_by_an_assistant():
        return
    others = other_accounts(state)
    if others == 0:
        return
    who = (
        "how many people have an account could not be read"
        if others is None
        else f"{others} {'person besides Ollie has an account' if others == 1 else 'people besides Ollie have accounts'}"
    )
    raise RehearsalError(
        f"An AI assistant may not do this step: it puts a copy of the live database on this Mac, and {who}. "
        "Decision D9 (docs/product/2026-12-22-decisions-made-for-ollie.md) keeps other players' records from "
        "assistants. Nothing was downloaded or opened. Do not work round this. Ollie runs the command below himself, "
        "in a terminal of his own. The rehearsal that makes no copy is tools/scripts/rehearse_on_fly.py, for when "
        "Ollie has said that it may be used."
    )


# -------------------------------------------------------------------- steps


def inventory(state, options):
    """READ-ONLY: the serving Machine, its exact image, its volume and release."""
    if state["inventory_at"]:
        print(
            f"Inventory recorded at {state['inventory_at']}: serving Machine "
            f"{state['serving_machine']}, volume {state['canonical_volume']}. Checking it still holds."
        )
        require_unchanged_production(state)
        return
    machines, volumes, serving, canonical = read_topology()
    for machine in machines:
        print("  " + describe(machine))
    if lifecycle(serving) != "started":
        raise RehearsalError(
            f"The Machine attached to {CANONICAL_VOLUME_NAME}, {serving.get('id')}, is {serving.get('state')}, not started."
        )
    config = serving.get("config") or {}
    image_ref = serving.get("image_ref") or {}
    # Both are what later steps compare to detect a deploy; a missing value
    # would compare equal to itself, so it stops the rehearsal here.
    digest = serving_digest_of(serving)
    newest, _ = releases()
    version = release_version_of(newest)
    newest_image = release_image(newest)
    registry = image_ref.get("registry") or "registry.fly.io"
    repository = image_ref.get("repository") or APP
    digest_ref = f"{registry}/{repository}@{digest}"
    retention = canonical.get("snapshot_retention")
    state.update(
        serving_machine=serving["id"],
        canonical_volume=canonical["id"],
        image=config.get("image"),
        image_ref=image_ref,
        image_digest_ref=digest_ref,
        release_version=version,
        release_status=field(newest, "status"),
        release_created_at=field(newest, "createdat", "created_at"),
        release_image=newest_image,
        release_image_matches_serving=(digest in newest_image)
        if newest_image
        else None,
        canonical_snapshot_retention=retention,
        canonical_auto_backup_enabled=canonical.get("auto_backup_enabled"),
        settings_commit=settings_commit(serving),
        other_machines_at_inventory=[
            describe(m) for m in machines if m.get("id") != serving.get("id")
        ],
        inventory_at=now(),
    )
    print(
        f"\nServing Machine {serving['id']} (attached to {canonical['id']}), image {digest_ref}, "
        f"release v{state['release_version']} ({state['release_status']}). "
        + (
            f"Its settings are those of commit {state['settings_commit']}."
            if state["settings_commit"]
            else "Which commit its settings are from is not known here."
        )
    )
    if newest_image and digest not in newest_image:
        print(
            "NOTE: the newest release's image reference does not show this digest; the receipt records both."
        )
    if isinstance(retention, int) and retention < 14:
        print(
            f"WARNING: the canonical volume keeps snapshots for {retention} days; section 2 of the "
            "runbook asks for at least 14. Changing it is a separate production mutation (runbook section 2)."
        )
    elif retention is None:
        print(
            "NOTE: the listing does not show the volume's snapshot retention; check `fly volumes show`."
        )


def snapshot_list(state):
    listed = json_output(
        [
            FLY,
            "volumes",
            "snapshots",
            "list",
            state["canonical_volume"],
            "-a",
            APP,
            "--json",
        ]
    )
    if not isinstance(listed, list):
        raise RehearsalError(
            "`fly volumes snapshots list --json` did not return a list."
        )
    # Read each field whatever its key casing; "status" stays absent, rather
    # than empty, when the listing has no status at all.
    snapshots = []
    for item in listed:
        record = {
            "id": field(item, "id"),
            "created_at": field(item, "created_at", "createdat"),
            "size": field(item, "size"),
            "retention_days": field(item, "retention_days", "retentiondays"),
        }
        if field(item, "status") is not None:
            record["status"] = field(item, "status")
        snapshots.append(record)
    return snapshots


def find_new_snapshot(state, key, timeout):
    """Accept exactly one snapshot that was absent before the request and was
    stamped at or after it, then wait until Fly reports it complete.

    Returns the snapshot, None when no new snapshot appeared, or False when it
    appeared but is not complete yet.
    """
    before = set(state[key + "_before_ids"] or [])
    requested = parse_time(state[key + "_requested_at"])
    earliest = requested - CLOCK_ALLOWANCE if requested else None
    deadline = time.monotonic() + timeout
    chosen = None
    last_status = None
    ignored = set()
    while True:
        listed = snapshot_list(state)
        eligible = []
        for item in listed:
            if not item.get("id") or item.get("id") in before:
                continue
            created = parse_time(item.get("created_at"))
            if created is not None and earliest is not None and created < earliest:
                if item.get("id") not in ignored:
                    print(
                        f"  ignoring {item.get('id')}: created {item.get('created_at')}, before the request"
                    )
                    ignored.add(item.get("id"))
                continue
            eligible.append(item)
        if chosen is None and len(eligible) > 1:
            print("More than one new snapshot appeared after the request:")
            for item in eligible:
                print(
                    f"  {item.get('id')}  created {item.get('created_at')}  status {item.get('status')}"
                )
            picked = ask_id(
                "Paste the ID of the snapshot this run requested: ", r"vs_[A-Za-z0-9]+"
            )
            if picked not in {item.get("id") for item in eligible}:
                raise RehearsalError(
                    f"{picked} is not one of the new snapshots listed above."
                )
            chosen = picked
        elif chosen is None and len(eligible) == 1:
            chosen = eligible[0].get("id")
            print(f"  new snapshot {chosen}, created {eligible[0].get('created_at')}")
        current = next((item for item in eligible if item.get("id") == chosen), None)
        if current is not None:
            if "status" not in current:
                print(
                    f"The listing shows no status for {chosen}. Check `fly volumes snapshots list "
                    f"{state['canonical_volume']} -a {APP}` in another terminal."
                )
                if (
                    answer(
                        'Type "complete" once it shows the snapshot complete, anything else to stop: '
                    )
                    != "complete"
                ):
                    raise RehearsalError(
                        "Stopped while the snapshot's completion is unconfirmed; re-run to resume."
                    )
                return current
            status = str(current.get("status") or "").lower()
            size = current.get("size")
            if status != last_status:
                print(f"  {chosen}: status {status}, size {size}")
                last_status = status
            if status in SNAPSHOT_FAILED:
                raise RehearsalError(
                    f"Snapshot {chosen} reports {status}; do not deploy."
                )
            if status in SNAPSHOT_DONE and (not isinstance(size, int) or size > 0):
                return current
        if time.monotonic() > deadline:
            if (
                current is not None
                and last_status not in SNAPSHOT_WAITING
                and last_status not in SNAPSHOT_DONE
            ):
                print(
                    f"Snapshot {chosen} reports status {last_status!r}, which this script does not recognise."
                )
                if (
                    answer(
                        'Type "complete" if `fly volumes snapshots list` shows it finished, anything else to stop: '
                    )
                    == "complete"
                ):
                    return current
            return None if current is None else False
        time.sleep(POLL_SECONDS)


def take_snapshot(state, options, key, purpose, always_new=False):
    """Shared by `snapshot` (for the rehearsal, taken once) and `freshsnapshot`
    (just before deploy, a new one on every run). Every completed snapshot is
    also appended to `snapshot_history`."""
    state.require("canonical_volume")
    if state[key + "_id"]:
        if not always_new:
            print(
                f"Snapshot {state[key + '_id']} already recorded at {state[key + '_at']}; skipping."
            )
            return
        print(
            f"The previous snapshot {state[key + '_id']} (created {state[key + '_created_at']}) stays "
            "in snapshot_history; taking a new one."
        )
        state.update(
            **{
                key + "_id": None,
                key + "_requested_at": None,
                key + "_before_ids": None,
                key + "_created_at": None,
                key + "_at": None,
            }
        )
    earlier = state[key + "_requested_at"]
    if earlier:
        print(
            f"An earlier run requested a snapshot at {earlier}. Looking for it before anything else."
        )
        found = find_new_snapshot(state, key, SNAPSHOT_WAIT_SECONDS)
        if found:
            return record_snapshot(state, key, found)
        if found is False:
            raise RehearsalError(
                "The requested snapshot is listed but not complete yet. Re-run the same command to keep waiting."
            )
        prompt = (
            f"create ANOTHER snapshot of the canonical volume {state['canonical_volume']} ({purpose}). "
            f"The request made at {earlier} produced no snapshot that can be seen now."
        )
    else:
        prompt = (
            f"create a snapshot of the canonical volume {state['canonical_volume']} ({purpose}). "
            "The serving database is not changed; Fly keeps the snapshot for the volume's retention period."
        )
    confirm(
        prompt,
        state=state,
        preapprove=options.preapprove_rehearsal,
        preapprovable=True,
    )
    before = [item.get("id") for item in snapshot_list(state) if item.get("id")]
    state.update(**{key + "_requested_at": now(), key + "_before_ids": before})
    # No --json: whether this command honours it is uncertain, and nothing
    # below reads its output. The listing decides which snapshot is ours.
    try:
        created = run(
            [
                FLY,
                "volumes",
                "snapshots",
                "create",
                state["canonical_volume"],
                "-a",
                APP,
            ],
            check=False,
        )
        if created.returncode:
            print(
                f"The create command exited {created.returncode}; checking whether a snapshot was made anyway."
            )
    except CommandTimedOut as error:
        print(f"{error} Checking whether a snapshot was made anyway.")
    found = find_new_snapshot(state, key, SNAPSHOT_WAIT_SECONDS)
    if found is None:
        raise RehearsalError(
            "No new snapshot is listed. Do not deploy. Re-run the same command: it looks again "
            "before it offers to create another."
        )
    if found is False:
        raise RehearsalError(
            "The new snapshot is listed but not complete yet. Re-run the same command to keep waiting."
        )
    record_snapshot(state, key, found)


def record_snapshot(state, key, found):
    state.update(
        **{
            key + "_id": found.get("id"),
            key + "_created_at": found.get("created_at"),
            key + "_status": found.get("status"),
            key + "_size": found.get("size"),
            key + "_retention_days": found.get("retention_days"),
            key + "_at": now(),
        }
    )
    history = list(state["snapshot_history"] or [])
    history.append(
        {
            "purpose": key,
            "id": found.get("id"),
            "created_at": found.get("created_at"),
            "status": found.get("status"),
            "size": found.get("size"),
            "retention_days": found.get("retention_days"),
            "recorded_at": now(),
        }
    )
    state.update(snapshot_history=history)
    print(
        f"\nSnapshot {found.get('id')} is complete (created {found.get('created_at')}, "
        f"retention {found.get('retention_days') or 'not shown'} days). "
        + (
            "It is the rollback point for a deploy made after it, not for one made before."
            if key == "predeploy_snapshot"
            else "It is not a tested backup until the rehearsal passes."
        )
    )


def snapshot(state, options):
    take_snapshot(state, options, "snapshot", "for the rehearsal")


def freshsnapshot(state, options):
    take_snapshot(
        state,
        options,
        "predeploy_snapshot",
        "immediately before `fly deploy`",
        always_new=True,
    )


def newest_snapshot(state):
    """The most recently created completed snapshot this receipt knows of."""
    candidates = list(state["snapshot_history"] or [])
    for key in ("snapshot", "predeploy_snapshot"):
        if state[key + "_id"]:
            candidates.append(
                {"id": state[key + "_id"], "created_at": state[key + "_created_at"]}
            )
    dated = [
        (parse_time(item.get("created_at")), item.get("id"))
        for item in candidates
        if parse_time(item.get("created_at"))
    ]
    return max(dated) if dated else (None, None)


def snapshot_before_deploy(state):
    """The snapshot to restore if the deploy cannot be undone any other way:
    the newest one `predeploy` saw while production was still on the old
    release. One taken since may already hold the upgraded database. Until
    `predeploy` has looked, the newest, or, if production has changed by then,
    the rehearsal's own: the only one sure to be from before."""
    seen = [
        check["snapshot"]["id"]
        for check in state["predeploy_checks"] or []
        if check.get("snapshot")
    ]
    if seen:
        return seen[-1]
    if production_has_changed(state):
        return state["snapshot_id"]
    return newest_snapshot(state)[1]


def rehearsal_volume_name(state):
    return "ironroad_rehearsal_" + state["label"].replace("-", "")


def rehearsal_volume_candidates(state, volumes, name):
    """Volumes this run may adopt: the rehearsal name, from this run's snapshot."""
    snapshot_created = parse_time(state["snapshot_created_at"])
    candidates = []
    for volume in volumes:
        if volume.get("name") != name or lifecycle(volume) in GONE:
            continue
        if volume.get("id") == state["canonical_volume"]:
            continue
        source = volume.get("snapshot_id")
        created = parse_time(volume.get("created_at"))
        if source:
            if source != state["snapshot_id"]:
                print(
                    f"  {volume.get('id')} is named {name} but came from {source}; not adopted."
                )
                continue
        elif (
            created is None
            or snapshot_created is None
            or created < snapshot_created - CLOCK_ALLOWANCE
        ):
            print(
                f"  {volume.get('id')} is named {name}, but the listing cannot show it came from "
                f"{state['snapshot_id']} (no snapshot_id; created {volume.get('created_at')}); not adopted."
            )
            continue
        candidates.append(volume)
    return candidates


def machines_on(volume_id, machines):
    return [
        m
        for m in machines
        if volume_id in mount_volumes(m) and lifecycle(m) not in GONE
    ]


def restore(state, options):
    state.require("snapshot_id", "image_digest_ref", "serving_machine")
    name = rehearsal_volume_name(state)
    if not state["rehearsal_volume"]:
        _, volumes, _, _ = read_topology(state)
        candidates = rehearsal_volume_candidates(state, volumes, name)
        if len(candidates) > 1:
            raise RehearsalError(
                f"{len(candidates)} volumes named {name} came from {state['snapshot_id']}: "
                + ", ".join(v.get("id") for v in candidates)
                + ". Decide which to keep before re-running; nothing was created."
            )
        if candidates:
            volume = candidates[0]
            print(
                f"Adopting existing volume {volume.get('id')} ({name}, from {state['snapshot_id']}) instead of creating one."
            )
            state.update(
                rehearsal_volume=volume["id"],
                rehearsal_volume_name=name,
                rehearsal_volume_adopted=True,
            )
        else:
            if state["volume_create_requested_at"]:
                print(
                    f"An earlier run asked Fly to create {name} at {state['volume_create_requested_at']}, "
                    "and no matching volume is listed now."
                )
            confirm(
                f"create a NEW volume {name} from snapshot {state['snapshot_id']} in {REGION} "
                f"(billable; the canonical volume is not touched). A check just now found no existing "
                f"volume named {name} from that snapshot, so this is not a second copy.",
                state=state,
                preapprove=options.preapprove_rehearsal,
                preapprovable=True,
            )
            state.update(volume_create_requested_at=now(), rehearsal_volume_name=name)
            reported = None
            try:
                created = run(
                    [
                        FLY,
                        "volumes",
                        "create",
                        name,
                        "--snapshot-id",
                        state["snapshot_id"],
                        "--region",
                        REGION,
                        "-a",
                        APP,
                        "--json",
                        "--yes",
                    ],
                    check=False,
                )
                try:
                    parsed = parse_json(created.stdout)
                    reported = parsed.get("id") if isinstance(parsed, dict) else None
                except json.JSONDecodeError:
                    print(
                        "  (the create output is not JSON; the volume listing decides)"
                    )
                if created.returncode:
                    print(
                        f"The create command exited {created.returncode}; checking whether the volume exists anyway."
                    )
            except CommandTimedOut as error:
                print(f"{error} Checking whether the volume exists anyway.")
            _, volumes, _, _ = read_topology(state)
            candidates = rehearsal_volume_candidates(state, volumes, name)
            if len(candidates) != 1:
                raise RehearsalError(
                    f"After the create, {len(candidates)} matching volumes named {name} are listed. "
                    "Re-run the same command: it adopts exactly one matching volume and never creates a second."
                )
            if reported and reported != candidates[0].get("id"):
                raise RehearsalError(
                    f"flyctl reported {reported}, but the listing shows {candidates[0].get('id')}; stopping so you can look."
                )
            state.update(
                rehearsal_volume=candidates[0]["id"], rehearsal_volume_adopted=False
            )
            print(f"Recorded rehearsal volume {candidates[0]['id']}.")
    if not state["rehearsal_machine"]:
        machines, _, _, _ = read_topology(state)
        mounting = machines_on(state["rehearsal_volume"], machines)
        if len(mounting) > 1:
            raise RehearsalError(
                f"{len(mounting)} Machines mount {state['rehearsal_volume']}; decide which to keep before re-running."
            )
        if mounting:
            print(
                f"Adopting existing Machine {mounting[0].get('id')}, which already mounts "
                f"{state['rehearsal_volume']}, instead of creating one."
            )
            state.update(
                rehearsal_machine=mounting[0]["id"],
                rehearsal_machine_adopted=True,
                restored_at=now(),
            )
        else:
            if state["machine_run_requested_at"]:
                print(
                    f"An earlier run asked Fly for a Machine at {state['machine_run_requested_at']}, "
                    "and no Machine mounts the rehearsal volume now."
                )
            confirm(
                f"start an ISOLATED Machine running only `sleep infinity` from the serving image "
                f"{rehearsal_run_image(state)} (digest {inventory_digest(state)}) with volume {state['rehearsal_volume']} at /data: no services, "
                "no DNS, restart policy no. A check just now found no Machine on that volume, so this is not a second one.",
                state=state,
                preapprove=options.preapprove_rehearsal,
                preapprovable=True,
            )
            state.update(machine_run_requested_at=now())
            output = ""
            try:
                result = run(
                    [
                        FLY,
                        "machine",
                        "run",
                        rehearsal_run_image(state),
                        "sleep",
                        "infinity",
                        "-a",
                        APP,
                        "-r",
                        REGION,
                        "--volume",
                        f"{state['rehearsal_volume']}:/data",
                        "--skip-dns-registration",
                        "--restart",
                        "no",
                        "--detach",
                    ],
                    check=False,
                )
                output = result.stdout + result.stderr
                if result.returncode:
                    print(
                        f"`fly machine run` exited {result.returncode}; checking whether the Machine exists anyway."
                    )
            except CommandTimedOut as error:
                output = error.result.stdout + error.result.stderr
                print(f"{error} Checking whether the Machine exists anyway.")
            machines, _, _, _ = read_topology(state)
            mounting = machines_on(state["rehearsal_volume"], machines)
            if len(mounting) != 1:
                raise RehearsalError(
                    f"After `fly machine run`, {len(mounting)} Machines mount {state['rehearsal_volume']}. "
                    "Re-run the same command: it adopts exactly one and never starts a second."
                )
            printed = set(re.findall(r"\b([0-9a-f]{14})\b", output))
            if len(printed) == 1 and printed != {mounting[0].get("id")}:
                raise RehearsalError(
                    f"flyctl printed {printed.pop()}, but the listing shows {mounting[0].get('id')}; stopping so you can look."
                )
            state.update(
                rehearsal_machine=mounting[0]["id"],
                rehearsal_machine_adopted=False,
                restored_at=now(),
            )
    machines, _, serving, _ = read_topology(state)
    machine = verify_rehearsal_machine(state, machines, serving)
    state.update(
        rehearsal_machine_verified_at=now(),
        rehearsal_machine_image=(machine.get("config") or {}).get("image"),
    )
    print(
        f"\nIsolated Machine {state['rehearsal_machine']} holds volume {state['rehearsal_volume']}; "
        "it has no services and no deploy metadata, and it is not the serving Machine."
    )


def fetch(state, options):
    """READ-ONLY on the isolated Machine: download the database and its sidecars."""
    state.require("rehearsal_machine", "rehearsal_volume")
    if state["fetched_at"] and state["download_dir"]:
        print(
            f"Already downloaded into {state['download_dir']} at {state['fetched_at']}; skipping."
        )
        return
    refuse_a_copy_to_an_assistant(state)
    machines, _, serving, _ = read_topology(state)
    machine = verify_rehearsal_machine(state, machines, serving)
    if lifecycle(machine) in ("stopped", "suspended"):
        confirm(
            f"start the isolated Machine {state['rehearsal_machine']} again to read its volume "
            "(it runs only sleep; the serving Machine is not touched).",
            state=state,
            preapprove=options.preapprove_rehearsal,
            preapprovable=True,
        )
        run([FLY, "machine", "start", state["rehearsal_machine"], "-a", APP])
    wait_for_machine(state, {"started"})
    number = next_numbered(state.directory, "download")
    download = private_directory(state.directory / f"download-{number}")
    target = ["-a", APP, "--machine", state["rehearsal_machine"]]
    listing = None
    for attempt in range(1, 7):
        # Not echoed: /data also holds the webhook archive, whose filenames
        # stay private. Only the three database filenames are shown.
        result = run(
            [FLY, "ssh", "sftp", "find", "/data", *target], echo=False, check=False
        )
        if result.returncode == 0:
            listing = result.stdout
            break
        print(
            f"  sftp is not ready yet (exit {result.returncode}); try {attempt} of 6."
        )
        time.sleep(max(POLL_SECONDS, 1) * 2)
    if listing is None:
        raise RehearsalError(
            "Could not list /data on the isolated Machine; re-run the same command to retry."
        )
    lines = [line.strip() for line in listing.splitlines() if line.strip()]
    present = [name for name in DATABASE_FILES if f"/data/{name}" in lines]
    for name in present:
        print(f"  /data/{name}")
    print(f"  ({len(lines) - len(present)} other entries under /data not shown)")
    if DATABASE not in present:
        raise RehearsalError(f"/data/{DATABASE} is not on the restored volume.")
    sizes = {}
    for name in present:
        run(
            [FLY, "ssh", "sftp", "get", f"/data/{name}", download / name, *target],
            timeout=1800,
        )
        os.chmod(download / name, 0o600)
        sizes[name] = (download / name).stat().st_size
    if not sizes.get(DATABASE):
        raise RehearsalError(
            f"The downloaded {DATABASE} is empty; re-run to download into a fresh folder."
        )
    state.update(
        download_dir=str(download),
        downloaded=present,
        downloaded_bytes=sizes,
        fetched_at=now(),
    )
    print(f"\nDownloaded {', '.join(present)} into {download}.")


def stop(state, options):
    state.require("rehearsal_machine", "rehearsal_volume")
    if state["stopped_at"]:
        print(
            f"Isolated Machine stopped at {state['stopped_at']}; skipping. `predeploy` re-checks it."
        )
        return
    machines, _, serving, _ = read_topology(state)
    machine = verify_rehearsal_machine(state, machines, serving)
    current = lifecycle(machine)
    if current == "stopped":
        print(
            f"{machine.get('id')} is already stopped; recording that without changing anything."
        )
        state.update(stopped_at=now())
        return
    if current != "stopping":
        confirm(
            f"stop the isolated Machine {state['rehearsal_machine']} (checked just now: it mounts only "
            f"{state['rehearsal_volume']}, has no services and is not the serving Machine; reversible, it is kept).",
            state=state,
            preapprove=options.preapprove_rehearsal,
            preapprovable=True,
        )
        try:
            run(
                [FLY, "machine", "stop", state["rehearsal_machine"], "-a", APP],
                check=False,
            )
        except CommandTimedOut as error:
            print(f"{error} Checking its state anyway.")
    wait_for_machine(state, {"stopped"})
    state.update(stopped_at=now())


def registered_migrations(text):
    # `\s*`: v9-user-scoping is registered with its name on the next line, and
    # a same-line-only pattern dropped it, so the 25 Sep 2026 boot check
    # refused an image that registered every migration.
    return re.findall(r'registerMigration\(\s*"([^"]+)"', text)


def git(*arguments, check=True, echo=False):
    return run(["git", "-C", ROOT, *arguments], check=check, echo=echo, timeout=300)


def is_tool_cache(path):
    parts = Path(path.rstrip("/")).parts
    return (
        "__pycache__" in parts
        or ".ruff_cache" in parts
        or path.endswith(".pyc")
        or (parts and parts[-1] == ".DS_Store")
    )


def check_git_tree():
    """The rehearsal must describe exactly what master will deploy."""
    tracked = git("status", "--porcelain", "--untracked-files=no").stdout.strip()
    if tracked:
        print(tracked)
        raise RehearsalError(
            "The checkout has uncommitted changes to tracked files, so the rehearsal would test code "
            "that is not on master. Commit or discard them (this script does neither) and re-run."
        )
    listed = git(
        "status",
        "--porcelain",
        "--untracked-files=all",
        "--ignored=matching",
        "--",
        *BUILD_INPUTS,
    ).stdout.splitlines()
    untracked = [line for line in listed if line.startswith("??")]
    if untracked:
        print("\n".join(untracked))
        raise RehearsalError(
            "Untracked files sit inside the build inputs listed above, so the build would differ from master."
        )
    # Ignored files can change a build too (a generated source, a stray
    # resource). Tool caches are the exception: Python bytecode, ruff's cache
    # and Finder's .DS_Store are neither compiled by SwiftPM nor copied by the
    # Dockerfile, and a normal checkout has scripts/__pycache__/.
    ignored = [
        line for line in listed if line.startswith("!!") and not is_tool_cache(line[3:])
    ]
    if ignored:
        print("\n".join(ignored))
        raise RehearsalError(
            "Ignored files sit inside the build inputs listed above, so the build could differ from "
            "master. Move them out of the checkout (this script deletes nothing) and re-run."
        )
    git("fetch", "origin", "master", echo=True)
    head = git("rev-parse", "HEAD").stdout.strip()
    origin = git("rev-parse", "origin/master").stdout.strip()
    contained = (
        git(
            "merge-base", "--is-ancestor", "HEAD", "origin/master", check=False
        ).returncode
        == 0
    )
    if not contained:
        raise RehearsalError(
            f"HEAD {head[:12]} is not on origin/master ({origin[:12]}). Production is deployed from "
            "master, so rehearsing a commit master does not contain proves nothing about the deploy. "
            "Check out an up-to-date master and re-run."
        )
    here = registered_migrations(
        (ROOT / "game/sources/IronroadPersistence/Database.swift").read_text()
    )
    there = registered_migrations(
        git("show", "origin/master:game/sources/IronroadPersistence/Database.swift").stdout
    )
    if head != origin:
        if here != there:
            raise RehearsalError(
                f"origin/master ({origin[:12]}) registers migrations this checkout ({head[:12]}) does not: "
                f"{', '.join(there[len(here) :]) or 'a different order'}. Update to master and re-run."
            )
        print(
            f"NOTE: HEAD {head[:12]} is behind origin/master {origin[:12]} but registers the same "
            "migrations. Deploy exactly the rehearsed commit (the boot check builds it), or rehearse again."
        )
    else:
        print(f"HEAD {head[:12]} equals origin/master.")
    return head, origin, here


def sqlite(database, *commands, check=True):
    # Closed WAL copies may need SQLite to recreate -wal/-shm bookkeeping.
    # Query-only forbids SQL writes; mode=rw preserves the old no-create rule.
    # Encode the path so spaces, '?' and '#' remain literal filename characters.
    database_uri = Path(database).resolve().as_uri() + "?mode=rw"
    return run(
        ["sqlite3", "-cmd", "PRAGMA query_only=ON;", database_uri, *commands],
        echo=False,
        check=check,
    ).stdout


def ledger(database):
    exists = sqlite(
        database,
        "SELECT COUNT(*) FROM sqlite_schema WHERE type='table' AND name='grdb_migrations';",
    ).strip()
    if exists != "1":
        return []
    rows = sqlite(database, "SELECT identifier FROM grdb_migrations ORDER BY rowid;")
    return [line for line in rows.splitlines() if line]


def docker_disk_location():
    """Where the running Docker engine keeps its disk, as well as can be told
    from the host. Returns (path or None, how it was found)."""
    inspected = run(
        [DOCKER, "context", "inspect", "--format", "{{.Endpoints.docker.Host}}"],
        echo=False,
        check=False,
        timeout=60,
    )
    host = inspected.stdout.strip()
    socket = host[len("unix://") :] if host.startswith("unix://") else ""
    home = Path.home()
    if socket.startswith(str(home / ".docker")) or "com.docker" in socket:
        # Docker Desktop's disk location lives in its own settings under
        # ~/Library/Group Containers, which macOS protects: reading it makes
        # the script wait on a permission prompt (seen in testing). So the
        # script does not look; it reports the default, which is internal.
        return (
            None,
            "Docker Desktop, whose disk image stays on the internal drive unless it was moved in "
            "Settings > Resources > Advanced > Disk image location. The script cannot read that "
            "setting without a macOS permission prompt, so it has not checked",
        )
    if socket:
        # Colima and other Lima-based engines keep the VM disk beside the socket's profile.
        return os.path.realpath(
            os.path.dirname(socket)
        ), f"the engine's socket folder ({socket})"
    return None, f"the Docker context endpoint ({host or 'unknown'})"


def check_docker(options):
    """Docker must run for the boot check. Its disk belongs on the external
    drive (the storage rule); an internal disk is warned about, not refused."""
    if options.skip_bootcheck:
        print("Docker is not checked: --skip-bootcheck was given.")
        return
    if run(
        [DOCKER, "version", "--format", "{{.Server.Version}}"], check=False, timeout=60
    ).returncode:
        raise RehearsalError(
            "Docker is not running here, and the boot check needs it. Start it (with its disk on the "
            "external drive), then re-run. Only if you accept deploying without the boot check, re-run "
            "with --skip-bootcheck; the report then says the boot check was not run."
        )
    location, how = docker_disk_location()
    if location is None and how.startswith("Docker Desktop"):
        print(
            f"WARNING: Docker's disk is probably on the INTERNAL drive. This is {how}. Your storage "
            f"rule puts it on {BUILD_SSD}. The pull and boot check add a few hundred MB there. "
            "Continuing."
        )
    elif location is None:
        print(
            f"NOTE: could not tell where Docker keeps its disk from {how}; check it is on the SSD."
        )
    elif location.startswith("/Volumes/"):
        print(f"Docker's disk appears to be on an external drive: {location} ({how}).")
    else:
        print(
            f"WARNING: Docker's disk appears to be on the INTERNAL drive: {location} ({how}). "
            f"Your storage rule puts it on {BUILD_SSD}. The pull and boot check add a few hundred MB "
            "there. Continuing; move Docker's disk before the next release."
        )


def preflight(state, options, docker=True):
    """Everything local that could stop a later step, checked before any Fly
    resource is created: the path, the git tree, a local build's
    build/cache root and Docker. The build root is not checked once this
    commit's rehearsal has passed, nor Docker once the boot check is behind
    this rehearsal."""
    print("Checking this Mac before anything is created on Fly:")
    local_build = builds_locally(options)
    tools = [("sqlite3", "every copy is made and checked with it")]
    if local_build:
        tools.insert(
            0, ("swift", "the rehearse step builds and runs the migrations with it")
        )
    for tool, purpose in tools:
        try:
            run([tool, "--version"], timeout=120)
        except RehearsalError as error:
            raise RehearsalError(f"{error} It is needed because {purpose}.") from error
    head, _, _ = check_git_tree()
    if local_build and not (
        state["rehearsal_passed_attempt"] and state["rehearsal_source"] == head
    ):
        # A laptop without the SSD must stop here, not after the snapshot,
        # volume and Machine exist. rehearse() checks the saved root again.
        print(
            f"Build/cache root for the rehearse step: {select_build_work_root(state, options)}"
        )
    if docker:
        check_docker(options)
    print("Local checks passed.")


def select_build_work_root(state, options):
    """Choose storage explicitly; a missing SSD never means this is a laptop.

    `--build-work-root PATH` names the root, a bare `--build-work-root`
    prompts for it, and without the switch the saved root or the SSD default
    is used. Whatever is chosen passes the same checks before it is saved."""
    given = getattr(options, "build_work_root", False)
    if given is True:
        value = answer(
            "Absolute build/cache root (local storage only for the laptop exception): "
        )
    elif given:
        value = given
    else:
        value = state["build_work_root"] or str(DEFAULT_BUILD_ROOT)
    requested = Path(value)
    if not requested.is_absolute() or requested.resolve() == Path("/"):
        raise RehearsalError(
            "Build/cache root must be an absolute directory other than /. Nothing was created."
        )
    root = requested.resolve()
    if requested.is_relative_to(BUILD_SSD) or root.is_relative_to(BUILD_SSD):
        try:
            result = run(
                ["diskutil", "info", "-plist", BUILD_SSD], echo=False, timeout=30
            )
            info = plistlib.loads(result.stdout.encode())
            if not isinstance(info, dict):
                raise ValueError("diskutil did not return a volume record")
            valid = (
                info.get("MountPoint") == str(BUILD_SSD)
                and info.get("VolumeUUID") == BUILD_SSD_UUID
                and os.path.ismount(BUILD_SSD)
                and os.access(BUILD_SSD, os.W_OK)
                and root.is_relative_to(BUILD_SSD)
                and all(
                    info.get(key) is True
                    for key in ("Writable", "WritableMedia", "WritableVolume")
                )
                and info.get("FreeSpace", 0) >= 6 * 1024**3
            )
            if not valid:
                raise ValueError("mount, UUID, or writable volume does not match")
        except (
            RehearsalError,
            OSError,
            ValueError,
            TypeError,
            plistlib.InvalidFileException,
        ) as error:
            raise RehearsalError(
                "The required build SSD is unavailable or incorrect; no internal fallback. "
                "On the laptop, pass --build-work-root /absolute/local/path "
                "(or --build-work-root alone to be asked for one)."
            ) from error
    existing = root
    while not existing.exists():
        existing = existing.parent
    if not existing.is_dir() or not os.access(existing, os.W_OK):
        raise RehearsalError(f"Build/cache root is not writable: {root}")
    if shutil.disk_usage(existing).free < 6 * 1024**3:
        raise RehearsalError(f"Build/cache root needs at least 6 GiB free: {root}")
    state.update(build_work_root=str(root))
    if given:
        # preflight and rehearse both select in one run; answer the prompt once.
        options.build_work_root = str(root)
    return root


RELEASE_IMAGE = "release image"


def builds_locally(options):
    return getattr(options, "local_build", False)


def plan_for_release_image(state, head, origin, registered):
    """LOCAL: work out, from a checked copy of the download, exactly which
    migrations the release image must append. The boot check then has that
    image apply them, on a copy of the same download, with the container's own
    SQLite, and compares. Compiling this checkout to do it here first took 4
    to 14 minutes, and used macOS's SQLite, which production never does."""
    sys.path.insert(0, str(ROOT / "tools/qa"))
    from migration_ledger import expected_applied_identifiers

    attempts_root = state.directory / "attempts"
    attempts_root.mkdir(mode=0o700, exist_ok=True)
    number = next_numbered(attempts_root, "attempt")
    directory = private_directory(attempts_root / f"attempt-{number}")
    copy = directory / f"ironroad-{state['label']}.attempt-{number}.rehearsal.sqlite"
    run(
        [
            ROOT / "tools/scripts/verify-sqlite-backup.sh",
            Path(state["download_dir"]) / DATABASE,
            copy,
        ]
    )
    before = ledger(copy)
    try:
        after = expected_applied_identifiers(before, registered)
    except ValueError as error:
        raise RehearsalError(
            f"The live database and commit {head[:12]} disagree about their migrations; do not deploy it. {error}"
        ) from error
    appended = after[len(before) :]
    record = {
        "attempt": number,
        "source": head,
        "origin_master": origin,
        "head_equals_origin_master": head == origin,
        "download": state["download_dir"],
        "copy": str(copy),
        "method": RELEASE_IMAGE,
        "ledger_before": before,
        "ledger_after": after,
        "exit": 0,
        "finished_at": now(),
    }
    state.update(
        rehearsal_attempts=list(state["rehearsal_attempts"] or []) + [record],
        rehearsal_method=RELEASE_IMAGE,
        rehearsal_passed_attempt=number,
        rehearsal_exit=0,
        rehearsal_source=head,
        newest_migration=registered[-1],
        rehearsed_ledger=after,
        appended_migrations=appended,
        rehearsed_at=now(),
    )
    print(
        f"Attempt {number}, commit {head[:12]}. The boot check must see the release image append: "
        f"{', '.join(appended) or 'nothing'}."
    )


def rehearse(state, options):
    """LOCAL: a fresh copy of the download per attempt. The release image
    migrates one in the boot check; with --local-build this checkout migrates
    one here as well."""
    state.require("downloaded", "download_dir")
    head, origin, registered = check_git_tree()
    if state["rehearsal_passed_attempt"] and state["rehearsal_source"] == head:
        print(
            f"Attempt {state['rehearsal_passed_attempt']} already passed from {head[:12]}; skipping."
        )
        return
    if not builds_locally(options):
        plan_for_release_image(state, head, origin, registered)
        return
    build_root = select_build_work_root(state, options)
    attempts_root = state.directory / "attempts"
    attempts_root.mkdir(mode=0o700, exist_ok=True)
    number = next_numbered(attempts_root, "attempt")
    work_dir = build_root / state["label"] / f"attempt-{number}"
    # Downloads only: compiled output stays per attempt (a stale build once
    # crashed after a struct layout change), but package clones persist.
    package_cache = build_root / "package-cache"
    directory = private_directory(attempts_root / f"attempt-{number}")
    copy = directory / f"ironroad-{state['label']}.attempt-{number}.rehearsal.sqlite"
    log_path = directory / "rehearsal.log"
    record = {
        "attempt": number,
        "source": head,
        "origin_master": origin,
        "head_equals_origin_master": head == origin,
        "download": state["download_dir"],
        "copy": str(copy),
        "work_dir": str(work_dir),
        "package_cache": str(package_cache),
        "log": str(log_path),
        "started_at": now(),
        "exit": None,
    }
    attempts = list(state["rehearsal_attempts"] or []) + [record]
    # A new attempt supersedes any earlier result until it finishes.
    state.update(
        rehearsal_attempts=attempts,
        rehearsal_method="local build",
        rehearsal_passed_attempt=None,
        rehearsed_at=None,
        rehearsal_exit=None,
    )
    print(
        f"Attempt {number}: migrations from {head[:12]}, newest registered {registered[-1]}.\n"
        f"Fresh copy: {copy}\nLog: {log_path}"
    )
    with open(log_path, "w") as log:
        os.chmod(log_path, 0o600)
        run(
            [
                ROOT / "tools/scripts/verify-sqlite-backup.sh",
                Path(state["download_dir"]) / DATABASE,
                copy,
            ],
            log=log,
        )
        before = ledger(copy)
        result = run(
            [
                ROOT / "tools/scripts/rehearse-sqlite-migrations.sh",
                copy,
                "--confirm-disposable-copy",
                "--work-dir",
                work_dir,
                "--package-cache",
                package_cache,
            ],
            check=False,
            timeout=3600,
            log=log,
        )
    after = ledger(copy)
    record.update(
        exit=result.returncode,
        finished_at=now(),
        ledger_before=before,
        ledger_after=after,
    )
    state.update(
        rehearsal_attempts=attempts,
        rehearsal_exit=result.returncode,
        rehearsal_log=str(log_path),
    )
    if result.returncode:
        raise RehearsalError(
            f"Attempt {number} failed (exit {result.returncode}); do not deploy. Its copy and log stay in "
            f"{directory}. Re-running starts attempt {number + 1} from a fresh copy of the download."
        )
    state.update(
        rehearsal_passed_attempt=number,
        rehearsal_source=head,
        newest_migration=registered[-1],
        rehearsed_ledger=after,
        appended_migrations=after[len(before) :],
        rehearsed_at=now(),
    )
    print(
        f"\nAttempt {number} passed. Appended: {', '.join(after[len(before) :]) or 'nothing'}."
    )


def protected_tables(database):
    """The migration helper's protected list plus every table with a foreign
    key to game_event, read from the helper so the two cannot drift."""
    text = (ROOT / "tools/scripts/rehearse-sqlite-migrations.sh").read_text()
    block = re.search(r"^protected_tables=\(\n(.*?)^\)", text, re.S | re.M)
    if not block:
        raise RehearsalError(
            "Could not read protected_tables from the migration helper."
        )
    names = re.findall(r"^\s+([a-z_0-9]+)\s*$", block.group(1), re.M)
    children = sqlite(
        database,
        "SELECT DISTINCT m.name FROM sqlite_schema m JOIN pragma_foreign_key_list(m.name) f "
        "WHERE m.type='table' AND lower(f.\"table\")='game_event' ORDER BY m.name;",
    ).split()
    return names + [name for name in children if name not in names]


def fingerprints(database, tables):
    """Mirrors table_fingerprint in rehearse-sqlite-migrations.sh. Of the
    exercises this is only the count: `exercise_faults` judges them."""
    existing = set(
        sqlite(database, "SELECT name FROM sqlite_schema WHERE type='table';").split()
    )
    values = {}
    for table in tables:
        if table not in existing:
            values[table] = "absent"
        elif table == "xp_event":
            values[table] = sqlite(
                database,
                "SELECT COUNT(*) || ':' || printf('%.17g', COALESCE(SUM(xp), 0)) FROM xp_event;",
            ).strip()
        elif table == "game_event":
            count = sqlite(database, "SELECT COUNT(*) FROM game_event;").strip()
            digest = sqlite(database, ".sha3sum game_event", check=False).strip()
            # An empty or malformed hash would make the comparison vacuous.
            if not re.fullmatch(r"[0-9a-f]{56,128}\|game_event", digest):
                raise RehearsalError(
                    f"sqlite3 did not return a content hash for game_event (got {digest!r}); "
                    "the protected-table check cannot run."
                )
            values[table] = f"{count}:{digest}"
        else:
            values[table] = sqlite(database, f"SELECT COUNT(*) FROM {table};").strip()
    return values


EXERCISES = "exercise_template"
# The list the server is built with. It writes it into that table at every start.
EXERCISE_LIST = "game/sources/IronroadCore/Content/ExerciseLibrary.swift"


def quoted(text):
    """A text as SQLite's quote() writes it."""
    return "'" + text.replace("'", "''") + "'"


def own_exercises(commit=None):
    """Ironroad's own exercises as the server writes them, by ID: this
    checkout's, or those of a commit. Nothing before there was a list."""
    if commit:
        text = git("show", f"{commit}:{EXERCISE_LIST}", check=False).stdout
    else:
        path = ROOT / EXERCISE_LIST
        text = path.read_text(encoding="utf-8") if path.exists() else ""
    if not text:
        return {}
    table = re.search(r'let rows = """\n(.*?)\n *"""', text, re.S)
    found = {}
    # Read as strictly as ExerciseLibrary itself does, so that nothing is let
    # through because a line could not be read.
    for line in table[1].splitlines() if table else [""]:
        cells = [cell.strip() for cell in line.split("|")]
        if not 4 <= len(cells) <= 6 or not all(cells[:4]) or quoted(cells[0]) in found:
            raise RehearsalError(f"{EXERCISE_LIST} cannot be read, at the line {line.strip()!r}.")
        others = cells[4].split() if len(cells) > 4 else []
        found[quoted(cells[0])] = {
            "title": quoted(cells[1]),
            "type": quoted(cells[2]),
            "primary_muscle_group": quoted(cells[3]),
            "secondary_muscle_groups": quoted(json.dumps(others, separators=(",", ":"))),
            "is_custom": "0",
            # No date, so that what Hevy says of the exercise takes its place.
            "fetched_at": "0.0",
        }
    return found


def exercise_rows(database):
    """Every row of the exercise table by its ID, each value as quote() writes
    it, so that nothing is rounded. None if there is no such table."""
    columns = sqlite(database, f"SELECT name FROM pragma_table_info('{EXERCISES}');").splitlines()
    if not columns:
        return None
    values = ", ".join(f'quote("{column}") AS "{column}"' for column in columns)
    rows = json.loads(
        sqlite(database, ".mode json", f"SELECT {values} FROM {EXERCISES};") or "[]", strict=False
    )
    found = {row["id"]: row for row in rows}
    if len(found) != len(rows):
        raise RehearsalError("Two exercises in the database have the same ID.")
    return found


def exercise_faults(before, after, own):
    """What one start of a server did to the exercises that it should not have.
    All that were there must read the same in every column they had. New ones
    must be Ironroad's `own`, as the list has them, and none of those may be
    missing afterwards; so a second start has nothing left to add. Says how
    many and never which, because players name exercises too."""
    if before is None:
        return []
    if after is None:
        return ["the table is gone"]
    faults = []
    gone = before.keys() - after.keys()
    if gone:
        faults.append(f"{len(gone)} of {len(before)} exercises are gone")
    changed = {
        key: [column for column in row if after[key].get(column) != row[column]]
        for key, row in before.items()
        if key in after
    }
    columns = sorted({column for names in changed.values() for column in names})
    if columns:
        faults.append(f"{sum(map(bool, changed.values()))} exercises read differently ({', '.join(columns)})")
    new = after.keys() - before.keys()
    strange = new - own.keys()
    if strange:
        faults.append(f"{len(strange)} new exercises are not in Ironroad's own list")
    wrong = [key for key in new & own.keys() if any(after[key].get(c) != v for c, v in own[key].items())]
    if wrong:
        faults.append(f"{len(wrong)} new exercises are not as Ironroad's own list has them")
    missing = own.keys() - after.keys()
    if missing:
        faults.append(f"only {len(own) - len(missing)} of the {len(own)} in Ironroad's own list are there")
    return faults


def pending_outcome_count(database):
    """Read pending rows in the disposable copy without changing its state."""
    return int(sqlite(database,
        "SELECT COUNT(*) FROM recovery_energy_xp_outcome WHERE status = 'pending';").strip())


def recorded_body_mass(database):
    """The BODY_MASS_KG the live server scored this copy's workouts with, or
    None if it holds none. That setting stands for the owner's weight before
    their first weigh-in, and /skills scores those workouts again on every read:
    a made-up 80 gave 84,314 XP too much on 29 December 2026."""
    if not sqlite(database, "SELECT 1 FROM sqlite_schema WHERE name = 'workout_scoring_input';").strip():
        return None
    return sqlite(database, """
        SELECT json_extract(input.input_json, '$.bodyMassAtIngestKilograms')
        FROM workout_scoring_input input
        JOIN workout_log log ON log.user_id = input.user_id AND log.workout_id = input.workout_id
        WHERE input.user_id = 'owner' AND log.ended_at < COALESCE(
            (SELECT MIN(measured_at) FROM body_mass_reading WHERE user_id = 'owner'), 9e99)
        ORDER BY log.ended_at DESC LIMIT 1;
        """).strip() or None


def fly_settings(commit=None):
    """fly.toml, which `fly deploy` reads: this checkout's, or that of a commit."""
    if commit:
        return tomllib.loads(committed_settings(commit))
    return tomllib.loads((ROOT / FLY_TOML).read_text())


def server_settings(commit=None):
    """What the server itself gets from it."""
    return {key: str(value) for key, value in fly_settings(commit).get("env", {}).items()}


PRACTICE_KEYS = (
    "HEVY_API_KEY",
    "HEVY_WEBHOOK_SECRET",
    "READ_API_KEY",
    "APP_WRITE_API_KEY",
    "NOTIFICATION_WRITE_API_KEY",
)


def boot_environment(path, commit=None, keys_from=None, database=None):
    """Disposable credentials, and every outbound or background path disabled.
    `commit` takes the settings of that commit instead of this checkout's, and
    `keys_from` the practice keys and body mass that another such file has
    already. `database` is the copy, which knows the body mass it was scored with.

    PUSH_ENABLED=false builds no APNs client. IRONROAD_IMPORT_INTERVAL_SECONDS=0
    and IRONROAD_RECONCILE_INTERVAL_SECONDS=0 build no Hevy discovery or
    reconciliation service (ServerComposition.swift). The failed-ingest retry
    waits its full, maximum interval before a first pass. With `--network
    none` nothing could leave the container regardless. The Energy timeout
    sweep and decay evaluator still run at boot, as they do in production;
    the future Energy-check sweep is disabled to keep the copy observational.
    The protected-table comparison would show any row they changed.

    fly.toml's [env] comes first, so the image boots with the feature switches
    it will have on Fly: on 2 Oct 2026 a v6 scoring image refused to boot here
    (activityScoringVersionAheadOfFlag) only because ACTIVITY_SCORING_ENABLED
    was missing. The overrides below still win.
    """

    def token():
        return secrets.token_urlsafe(36)

    # Preserve the deployed Workout XP policy, including the server default
    # when fly.toml omits it; rehearsal must never silently choose another.
    values = server_settings(commit) | {
        "HEVY_API_KEY": token(),
        "HEVY_WEBHOOK_SECRET": "Bearer " + token(),
        "BODY_MASS_KG": (recorded_body_mass(database) if database else None) or "80",
        "READ_API_KEY": token(),
        "APP_WRITE_API_KEY": token(),
        "NOTIFICATION_WRITE_API_KEY": token(),
        # The checks ask with the three keys above, on this copy alone, also once
        # the live server has retired its own.
        "IRONROAD_SHARED_KEYS": "true",
        "PUSH_ENABLED": "false",
        "IRONROAD_IMPORT_INTERVAL_SECONDS": "0",
        "IRONROAD_RECONCILE_INTERVAL_SECONDS": "0",
        # With ACTIVITY_SCORING_ENABLED on, the settlement sweep would settle
        # any activity past its deadline at boot and write protected rows.
        "ACTIVITY_SETTLEMENT_INTERVAL_SECONDS": "0",
        "FAILED_INGEST_RETRY_INTERVAL_SECONDS": "86400",
        "ENERGY_CHECK_INTERVAL_SECONDS": "0",
        "PORT": "8080",
        "DATABASE_PATH": "/data/ironroad.sqlite",
        "WEBHOOK_ARCHIVE_DIR": "/data/webhook-archive",
    }
    if values.get("IRONROAD_SIGN_IN", "").lower() in ("friends", "open"):
        # The server refuses to start with either and the shared keys together.
        values["IRONROAD_SIGN_IN"] = "owner"
    if keys_from:
        # The copy it will start on belongs to these.
        had = dict(line.split("=", 1) for line in Path(keys_from).read_text().splitlines())
        values |= {name: had[name] for name in (*PRACTICE_KEYS, "BODY_MASS_KG")}
    private_file(path, "".join(f"{key}={value}\n" for key, value in values.items()))
    return sorted(values)


def refuse_after_production_change(state):
    if state["build_changed_production"]:
        raise RehearsalError(
            "An earlier build-only push was followed by a change to production (see "
            "production_before_build and production_after_build in the receipt). This rehearsal "
            "cannot vouch for what is now deployed. Investigate first; a new rehearsal needs a new --label."
        )


def pull_for_amd64(state, options, tag_ref, which):
    """Log Docker in and pull one image for production's platform. Returns the
    registry digests Docker then knows it by."""
    confirm(
        f"log Docker in to registry.fly.io and pull {which} for linux/amd64. This writes a "
        "registry credential to ~/.docker/config.json and downloads the image into Docker's disk:\n"
        f"  {FLY} auth docker\n  {DOCKER} pull --platform linux/amd64 {tag_ref}",
        kind="LOCAL CHANGE",
        state=state,
        preapprove=options.preapprove_rehearsal,
        preapprovable=True,
    )
    run([FLY, "auth", "docker"])
    run([DOCKER, "pull", "--platform", "linux/amd64", tag_ref], timeout=1800)
    info = {}
    # Docker 29 keeps its images in containerd's store, and on an Apple Silicon
    # Mac it then names no platform for an Intel image unless asked for that one.
    # Older ones always name it, and may not know the question.
    for asked in ((), ("--platform", "linux/amd64")):
        inspected = json_output([DOCKER, "image", "inspect", *asked, tag_ref])
        info = inspected[0] if isinstance(inspected, list) and inspected else {}
        if info.get("Architecture"):
            break
    if info.get("Architecture") != "amd64" or info.get("Os") != "linux":
        raise RehearsalError(
            f"The pulled image is {info.get('Os')}/{info.get('Architecture')}, not linux/amd64 like production."
        )
    return sorted(
        {
            d
            for d in info.get("RepoDigests") or []
            if d.startswith(f"registry.fly.io/{APP}@sha256:")
        }
    )


# No network, and only an image already pulled for production's platform.
ISOLATED = ("--platform", "linux/amd64", "--pull", "never", "--network", "none")


def says_damaged(result):
    """Whether sqlite3 failed because the file itself is damaged (CORRUPT or
    NOTADB). Older versions exit with SQLite's own code. Newer ones, a Mac's
    among them, exit with 1 whatever went wrong and say it only in words."""
    return result.returncode in (11, 26) or any(
        words in result.stderr
        for words in ("database disk image is malformed", "file is not a database")
    )


def crash_words(crash):
    """A crash here need not be the server's own: Docker on an Apple Silicon
    Mac runs an Intel image through an emulator that has faults of its own."""
    return (
        f'The server crashed ("{crash}"); where Docker emulates Intel, section 3 of the production '
        "runbook says how to tell the emulator's fault from the server's"
    )


# A practice server has no network, and its image no curl. The key is in the
# container's own settings, so no command line shows it.
ASK = (
    "exec 3<>/dev/tcp/127.0.0.1/8080 && "
    r"printf 'GET /%s HTTP/1.1\r\nHost: localhost\r\nAuthorization: %s\r\nConnection: close\r\n\r\n' "
    '"$1" "$READ_API_KEY" >&3 && cat <&3'
)


def ask_server(name, questions):
    """What a practice server answers to each path: its status and the JSON."""
    answers = {}
    for path in questions:
        said = run(
            [DOCKER, "exec", name, "bash", "-c", ASK, "ask", path],
            echo=False,
            check=False,
            timeout=300,
        ).stdout.replace("\r\n", "\n")
        head, _, body = said.partition("\n\n")
        status = re.match(r"HTTP/1\.1 (\d{3})", head)
        try:
            answers[path.split("?")[0]] = [int(status.group(1)) if status else 0, json.loads(body)]
        except json.JSONDecodeError:
            answers[path.split("?")[0]] = [0, None]
    return answers


def routine_questions():
    """What a phone asks for its routines and plans. One fixed day and week, so
    that every server is asked the same."""
    today = datetime.datetime.now(datetime.timezone.utc).replace(hour=0, minute=0, second=0, microsecond=0)
    monday = today - datetime.timedelta(days=today.weekday())

    def stamp(date):
        return date.strftime("%Y-%m-%dT%H:%M:%SZ")

    query = {
        "plannedAt": stamp(today + datetime.timedelta(days=1, hours=12)),
        "weekStart": stamp(monday),
        "weekEnd": stamp(monday + datetime.timedelta(days=7)),
        "timeZone": "UTC",
    }
    library = "&".join(f"{key}={value}" for key, value in query.items())
    return ["train", "forecast/plans", f"forecast/routines?{library}"]


def connection_tag(key):
    """`XPForecastService.connectionTag`: what ties the copy of Hevy's routines
    to the key that read it."""
    tag = 0xCBF29CE484222325
    for byte in key.encode():
        tag = ((tag ^ byte) * 0x100000001B3) % 2**64
    return f"{tag:x}"


def tie_routines_to_practice_key(database, environment):
    """A practice server has a made-up Hevy key, and would take the copy of
    Hevy's routines for somebody else's. The server goes by the connection inside
    the body, and the column only repeats it. Only ever a private copy of a copy."""
    settings = dict(line.split("=", 1) for line in Path(environment).read_text().splitlines())
    tag = connection_tag(settings["HEVY_API_KEY"])
    with contextlib.closing(sqlite3.connect(database)) as connection, connection:
        connection.execute(
            "UPDATE xp_forecast_library SET connection = ?, body_json = json_set(body_json, '$.connection', ?)", (tag, tag)
        )


def hevys_routines_kept(database):
    """How many of Hevy's routines a server that starts on this copy has to list.
    None have to once Ironroad has a library of its own, which it reads instead."""
    with contextlib.closing(sqlite3.connect(database)) as connection:
        tables = {name for (name,) in connection.execute("SELECT name FROM sqlite_schema WHERE type = 'table'")}
        if "train_library" in tables and connection.execute("SELECT COUNT(*) FROM train_library").fetchone()[0]:
            return 0
        return connection.execute(
            "SELECT COALESCE(MAX(json_array_length(body_json, '$.routines')), 0) FROM xp_forecast_library"
        ).fetchone()[0]


def routine_differences(old, new):
    """What a player would find changed or gone, as counts and never a title,
    and how many estimates moved, which is no fault."""
    found = []
    for path in old:
        if old[path][0] != 200 or not isinstance(old[path][1], dict):
            raise RehearsalError(f"Today's server did not answer /{path} ({old[path][0]}), so there is nothing to compare with.")
        if new[path][0] != 200 or not isinstance(new[path][1], dict):
            found.append(f"the new server did not answer /{path} ({new[path][0]})")
    if found:
        return found, 0

    def compare(what, before, after):
        if len(before) != len(after):
            found.append(f"{what}: {len(before)} before, {len(after)} after")
        elif before != after:
            found.append(f"{what}: {sum(a != b for a, b in zip(before, after))} of {len(before)} differ")

    def cards(answers):
        return answers["train"][1]["routines"]

    def folders(answers):
        return answers["forecast/routines"][1]["folders"]

    if not cards(old) or not any(folder["routines"] for folder in folders(old)):
        raise RehearsalError("Today's server lists no routines on the copy, so there is nothing to compare with.")
    compare("TRAIN's routines, their folders and order", *([(c["title"], c.get("folderTitle")) for c in cards(a)] for a in (old, new)))
    if not found:
        compare("when each was last done", *([c.get("lastDoneAt") for c in cards(a)] for a in (old, new)))
        compare("what each last earned", *([c.get("lastXP") for c in cards(a)] for a in (old, new)))
    compare(
        "planning's folders, their routines and order",
        *([(f["title"], [r["title"] for r in f["routines"]]) for f in folders(a)] for a in (old, new)),
    )
    keys = ("id", "routineTitle", "folderTitle", "day", "source", "overrides")
    compare(
        "saved plans",
        *([[plan.get(key) for key in keys] for plan in sorted(a["forecast/plans"][1]["plans"], key=lambda plan: plan["id"])] for a in (old, new)),
    )
    week = [a["forecast/routines"][1].get("weekXP") for a in (old, new)]
    # A minute passes between the two, so not to the last decimal.
    if (week[0] is None) != (week[1] is None) or week[0] is not None and abs(week[0] - week[1]) > max(1, abs(week[0]) * 0.001):
        found.append("the week's XP with nothing ticked")

    def estimates(answers):
        return {r["id"]: (r.get("estimate") or {}).get("xp", 0) for f in folders(answers) for r in f["routines"]}

    before, after = estimates(old), estimates(new)
    return found, sum(abs(xp - after.get(name, xp)) >= 1 for name, xp in before.items())


def routines_lost(old, back):
    """How many routines today's server no longer lists once the new one has
    been, and it is put back."""
    if back["train"][0] != 200 or not isinstance(back["train"][1], dict):
        return len(old["train"][1]["routines"])
    listed = [card["title"] for card in back["train"][1]["routines"]]
    missing = 0
    for card in old["train"][1]["routines"]:
        if card["title"] in listed:
            listed.remove(card["title"])
        else:
            missing += 1
    return missing


def start_on_copy(image, name, data, record, *command):
    """Start one server image on a copy of the snapshot, with no network. With
    a command, that instead of the server."""
    run(
        [
            DOCKER,
            "run",
            "-d",
            "--name",
            name,
            *ISOLATED,
            # The host user owns the private copy; running as that user keeps
            # it at mode 0600 instead of opening it to the image's UID 10001.
            "--user",
            f"{os.getuid()}:{os.getgid()}",
            "--env-file",
            Path(record["directory"]) / "boot.env",
            "--mount",
            f"type=bind,source={data},target=/data",
            image,
            *command,
        ]
    )


def xp_checks(database, after=None):
    """What the server on the copy found when it set each account's two XP logs
    side by side (`xp_check`): the last line, or with `after` the faults since
    that line. A fault names the skill, the difference and when the first entry
    was in which they part, never the account or the weight."""
    if after is None:
        there = sqlite(database, "SELECT 1 FROM sqlite_schema WHERE name = 'xp_check';").strip()
        return int(sqlite(database, "SELECT COALESCE(MAX(id), 0) FROM xp_check;")) if there else 0
    faults = sqlite(database, f"""
        SELECT skill || ' ' || printf('%+.1f', phone_xp - books_xp) || ' XP on the phone'
            || COALESCE(', first on ' || date(parted_at, 'unixepoch'), '')
            || CASE WHEN books_body_mass_kg IS NOT phone_body_mass_kg THEN ', scored with another body weight' ELSE '' END
        FROM xp_check WHERE id > {after} AND ABS(phone_xp - books_xp) > 1 ORDER BY id;
        """).splitlines()
    missing = int(sqlite(database, f"""
        SELECT COUNT(*) FROM account WHERE closed_at IS NULL
            AND user_id NOT IN (SELECT user_id FROM xp_check WHERE id > {after});
        """))
    if missing or xp_checks(database) == after:
        faults.append(f"{missing or 'all'} account(s) were not compared")
    return faults


def boot_on_copy(image, name, data, log_path, record, expected, own=None, compares_xp=False):
    """Start one server image on a copy of the snapshot, wait until it
    listens, stop it, then read what it left behind. `own` is the list of
    exercises that this server brings; without one it may add none. With
    `compares_xp` it is given time to set each account's two XP logs side by
    side, and they must agree."""
    tables, before = record["protected_tables"], record["fingerprints_before"]
    exercises = exercise_rows(data / DATABASE)
    checked_before = xp_checks(data / DATABASE) if compares_xp else None
    start_on_copy(image, name, data, record)

    def watch(seconds, words=None, pause=POLL_SECONDS):
        """Follow the server until it says `words`, has crashed, has ended or is
        out of time, and return which of these it was."""
        crashed = False
        deadline = time.monotonic() + local_limit(seconds)
        while time.monotonic() < deadline:
            logs = run([DOCKER, "logs", name], echo=False, check=False)
            said = logs.stdout + logs.stderr
            # Asked first, because it can crash right after it has said them.
            if CRASH.search(said):
                if GAVE_UP in said:
                    return "crashed"
                # Swift now writes where it happened, and then the server ends.
                crashed, deadline = True, min(deadline, time.monotonic() + local_limit(60))
            elif words and words in said:
                return "said"
            running = run(
                [DOCKER, "inspect", "--format", "{{.State.Running}}", name],
                echo=False,
                check=False,
            )
            if running.stdout.strip() != "true":
                return "ended"
            time.sleep(pause)
        return "crashed" if crashed else "out of time"

    started = watch(900, LISTENING)
    if started == "said" and record.get("routine_questions"):
        # Beside the log and not in the receipt, because it names routines.
        answers = ask_server(name, record["routine_questions"])
        private_file(Path(log_path).with_suffix(".answers.json"), json.dumps(answers))
    if started == "said" and compares_xp:
        watch(300, COMPARED)
    if started in ("said", "out of time"):
        run([DOCKER, "kill", "--signal", "TERM", name], check=False)
        watch(120, pause=1)
    # For one that is still there: a crashed server no longer hears that it
    # should stop.
    run([DOCKER, "stop", "--time", "1", name], timeout=300, check=False)
    exit_code = run(
        [DOCKER, "inspect", "--format", "{{.State.ExitCode}}", name], echo=False
    ).stdout.strip()
    logs = run([DOCKER, "logs", name], echo=False, check=False)
    log = logs.stdout + logs.stderr
    private_file(log_path, log)
    crash = CRASH.search(log)
    integrity = sqlite(data / DATABASE, "PRAGMA integrity_check;").strip()
    foreign = sqlite(data / DATABASE, "PRAGMA foreign_key_check;").strip()
    after_ledger = ledger(data / DATABASE)
    after = fingerprints(data / DATABASE, tables)
    changed = {
        table: [before[table], after[table]]
        for table in tables
        if table != EXERCISES and before[table] != "absent" and before[table] != after[table]
    }
    exercises_after = exercise_rows(data / DATABASE)
    faults = exercise_faults(exercises, exercises_after, own or {})
    if faults:
        changed[EXERCISES] = faults
    differences = xp_checks(data / DATABASE, checked_before) if compares_xp and after_ledger == expected else []
    return {
        "container": name,
        "log": str(log_path),
        "exit_code": exit_code,
        "checks": {
            "listened": LISTENING in log and started != "out of time",
            "exit_code_0": exit_code == "0",
            "shut_down_cleanly": CLEAN_SHUTDOWN in log,
            "integrity_ok": integrity == "ok",
            "foreign_keys_ok": foreign == "",
            "ledger_matches_rehearsal": after_ledger == expected,
            "protected_tables_unchanged": not changed,
        }
        | ({"xp_logs_agree": not differences} if compares_xp else {}),
        "changed_tables": changed,
        "ledger_last": after_ledger[-1:] or None,
    } | ({"xp_differences": differences} if compares_xp else {}) | ({"exercises": [len(exercises), len(exercises_after or {})]} if exercises is not None else {}) | ({"crash": crash.group(1)} if crash else {})


def build_release_image(state, options, head, log=None):
    """REGISTRY PUSH: build this commit's image on Fly and push it, once."""
    if state["release_image_source"] == head and state["release_image_pushed_at"]:
        return
    tag = f"rehearsed-{head[:12]}"
    confirm(
        f"build commit {head[:12]} on Fly's remote builder and push it to the app's registry as "
        f"registry.fly.io/{APP}:{tag}, using `fly deploy --build-only`. That mode is meant to "
        "build and push without deploying, but the script does not take that on trust: it reads "
        "the newest release and the serving Machine's image before and after, and stops loudly "
        "if either changed.",
        kind="REGISTRY PUSH",
        state=state,
        preapprove=options.preapprove_rehearsal,
        preapprovable=True,
    )
    # The prompt may have waited a long time; the tree is checked again
    # so the build is exactly the rehearsed commit.
    again, _, _ = check_git_tree()
    if again != head:
        raise RehearsalError(
            f"HEAD moved from {head[:12]} to {again[:12]} while the prompt waited; nothing was built."
        )
    before = require_unchanged_production(state)
    state.update(
        production_before_build=before,
        release_image_source=head,
        release_image_tag_ref=f"registry.fly.io/{APP}:{tag}",
        release_image_pushed_at=None,
        release_image_digest_ref=None,
        release_image_build_requested_at=now(),
    )
    built = None
    try:
        built = run(
            [
                FLY,
                "deploy",
                "--config",
                FLY_TOML,
                "--build-only",
                "--push",
                "--remote-only",
                "--image-label",
                tag,
                "-a",
                APP,
            ],
            cwd=ROOT,
            timeout=3600,
            echo=log is None,
            show_stderr=log is None,
            log=log,
        )
    finally:
        # Checked even when the build fails: the question is whether
        # anything reached production, not whether the build worked. A
        # listing that no longer matches inventory counts as a change, and
        # so does one that Fly fails to give three times, until it gives one.
        for tries_left in (2, 1, 0):
            try:
                after = production_marker(state)
            except RehearsalError as error:
                after = {"unreadable": str(error)}
                if tries_left and isinstance(error, (CommandFailed, CommandTimedOut)):
                    time.sleep(POLL_SECONDS)
                    continue
            break
        state.update(production_after_build=after)
        if after != before:
            state.update(build_changed_production="unreadable" not in after)
            raise RehearsalError(
                "STOP. A DEPLOY MAY HAVE HAPPENED. During `fly deploy --build-only` the newest "
                f"release or the serving image changed: before {before}, after {after}. Do not run "
                "anything else. Check `fly releases -a ironroad --image` and `fly status -a ironroad`, "
                "then follow section 7 of the production runbook with the rehearsal snapshot."
            )
    print(
        f"Production unchanged by the build: release v{after['release_version']}, "
        f"serving image {after['serving_digest']}."
    )
    named = set(
        re.findall(
            r"registry\.fly\.io/" + APP + r":[A-Za-z0-9_.-]+",
            built.stdout + built.stderr,
        )
    )
    if len(named) == 1 and named != {state["release_image_tag_ref"]}:
        print(f"flyctl named the image {next(iter(named))}; using that name.")
        state.update(release_image_tag_ref=next(iter(named)))
    state.update(release_image_pushed_at=now())


class EarlyImageBuild:
    """Builds the release image while the snapshot is taken, restored and
    downloaded, which need nothing from it. It asks nothing, so it starts only
    with the approval given at the start. What stopped it is raised by the next
    `check`, before another step runs; the boot check waits for it."""

    def __init__(self, state, options):
        self.state, self.options = state, options
        self.error = None
        self.thread = threading.Thread(target=self.build, daemon=True)
        self.started = False

    def start(self):
        if not getattr(self.options, "preapprove_rehearsal", False):
            return
        if self.options.skip_bootcheck:
            return
        self.head, _, _ = check_git_tree()
        if (
            self.state["release_image_source"] == self.head
            and self.state["release_image_pushed_at"]
        ):
            return
        self.log_path = self.state.directory / (
            f"image-build-{next_numbered(self.state.directory, 'image-build')}"
        )
        private_file(self.log_path, "")
        print(f"\nBuilding the release image beside the next steps. Log: {self.log_path}")
        self.started = True
        self.thread.start()

    def build(self):
        try:
            with open(self.log_path, "a") as log:
                build_release_image(self.state, self.options, self.head, log=log)
        except (RehearsalError, OSError) as error:
            self.error = error

    def check(self):
        if self.error is not None:
            raise RehearsalError(
                f"The release image, building beside the other steps: {self.error}"
            )

    def wait(self):
        if self.started and self.thread.is_alive():
            print("\nWaiting for the release image to finish building.", flush=True)
        if self.started:
            self.thread.join()


def bootcheck(state, options):
    """Boot the exact amd64 release image twice on a copy of the snapshot,
    then see whether the image it would replace still starts on the result."""
    refuse_after_production_change(state)
    if options.skip_bootcheck and state["rehearsal_method"] == RELEASE_IMAGE:
        raise RehearsalError(
            "The boot check is what rehearses the migrations, so it cannot be skipped. To do without it, "
            f"rehearse them on this Mac first: `{command(state, 'all', '--local-build', '--skip-bootcheck')}`."
        )
    if options.skip_bootcheck:
        state.update(
            bootcheck={
                "status": "not run",
                "reason": "--skip-bootcheck was given",
                "attempt": state["rehearsal_passed_attempt"],
                "at": now(),
            }
        )
        print("BOOT CHECK NOT RUN (--skip-bootcheck). The report records this.")
        return
    state.require(
        "rehearsal_passed_attempt",
        "rehearsal_source",
        "download_dir",
        "rehearsed_ledger",
    )
    previous = state["bootcheck"] or {}
    if (
        previous.get("status") == "passed"
        and previous.get("attempt") == state["rehearsal_passed_attempt"]
        and previous.get("source") == state["rehearsal_source"]
    ):
        print(
            f"Boot check passed at {previous.get('finished_at')} for attempt {previous.get('attempt')}; skipping."
        )
        check_previous_image(state, options)
        check_routines(state)
        return
    head, _, registered = check_git_tree()
    if head != state["rehearsal_source"]:
        raise RehearsalError(
            f"The checkout is at {head[:12]} but attempt {state['rehearsal_passed_attempt']} rehearsed "
            f"{state['rehearsal_source'][:12]}. Run `{command(state, 'rehearse')}` first."
        )
    check_docker(options)
    build_release_image(state, options, head)
    tag_ref = state["release_image_tag_ref"]
    if not state["release_image_digest_ref"]:
        digests = pull_for_amd64(state, options, tag_ref, "the release image")
        if len(digests) != 1:
            raise RehearsalError(
                f"Expected one registry.fly.io digest for {tag_ref}, found {digests}."
            )
        state.update(
            release_image_digest_ref=digests[0], release_image_platform="linux/amd64"
        )
    image = state["release_image_digest_ref"]
    number = next_numbered(state.directory, "bootcheck")
    directory = private_directory(state.directory / f"bootcheck-{number}")
    data = private_directory(directory / "data")
    if "," in str(data):
        raise RehearsalError(
            f"{data} contains a comma, which Docker's --mount syntax cannot carry."
        )
    record = {
        "status": "running",
        "number": number,
        "attempt": state["rehearsal_passed_attempt"],
        "source": head,
        "image": image,
        "directory": str(directory),
        "started_at": now(),
        "boots": [],
    }
    state.update(bootcheck=record)
    prefix = f"ironroad-bootcheck-{state['label']}-{number}"
    try:
        printed = run(
            [
                DOCKER,
                "run",
                "--name",
                f"{prefix}-ledger",
                *ISOLATED,
                image,
                "./ironroad-server",
                "--print-migrations",
            ],
            timeout=120,
        )
    except (CommandFailed, CommandTimedOut) as error:
        # One that ran out of time is still there.
        run([DOCKER, "stop", "--time", "1", f"{prefix}-ledger"], check=False)
        crash = CRASH.search(error.result.stdout + error.result.stderr)
        if crash:
            raise RehearsalError(f"{error} {crash_words(crash.group(1))}.") from error
        raise
    if [line for line in printed.stdout.splitlines() if line.strip()] != registered:
        record.update(
            status="failed",
            reason="the image's registered migrations differ from the checkout's",
        )
        state.update(bootcheck=record)
        raise RehearsalError(
            "The release image does not register the checkout's migrations; do not deploy it."
        )
    # A copy of the snapshot as downloaded, not the macOS-migrated copy: the
    # image must apply the migrations itself with the container's SQLite,
    # which is where v7 failed in September.
    run(
        [
            ROOT / "tools/scripts/verify-sqlite-backup.sh",
            Path(state["download_dir"]) / DATABASE,
            data / DATABASE,
        ]
    )
    environment = directory / "boot.env"
    record["environment_names"] = boot_environment(environment, database=data / DATABASE)
    boot_values = dict(line.split("=", 1) for line in environment.read_text().splitlines())
    record["workout_xp_finalization_policy"] = boot_values.get("WORKOUT_XP_FINALIZATION_POLICY", "energyEvidence")
    record["pending_outcome_count"] = pending_outcome_count(data / DATABASE)
    if state["compare_routines"]:
        tie_routines_to_practice_key(data / DATABASE, environment)
        record["routine_questions"] = routine_questions()
    tables = protected_tables(data / DATABASE)
    before = fingerprints(data / DATABASE, tables)
    record.update(protected_tables=tables, fingerprints_before=before)
    expected, own = state["rehearsed_ledger"], own_exercises()
    for boot in (1, 2):
        log_path = directory / f"boot{boot}.log"
        result = boot_on_copy(image, f"{prefix}-boot{boot}", data, log_path, record, expected, own,
                              compares_xp=XP_HISTORY in expected)
        record["pending_outcome_count_after_boot"] = pending_outcome_count(data / DATABASE)
        record["boots"].append({"boot": boot, **result})
        state.update(bootcheck=record)
        for check, ok in result["checks"].items():
            print(f"  boot {boot}: {check:<28} {'pass' if ok else 'FAIL'}")
        if "exercises" in result:
            print("  boot {}: exercises in the database  {} before, {} after".format(boot, *result["exercises"]))
        if not all(result["checks"].values()):
            record.update(status="failed", finished_at=now())
            state.update(bootcheck=record)
            changed = result["changed_tables"]
            detail = f" Changed: {changed}." if changed else ""
            if result.get("xp_differences"):
                detail += f" The two XP logs differ: {'; '.join(result['xp_differences'])}."
            if "crash" in result:
                detail += f" {crash_words(result['crash'])}."
            raise RehearsalError(
                f"Boot {boot} of the release image failed a check; do not deploy. Log: {log_path}.{detail}"
            )
    record.update(status="passed", finished_at=now())
    state.update(bootcheck=record)
    print(
        f"\nThe release image {image} booted twice on a copy of the snapshot, applied the ledger through "
        f"{expected[-1] if expected else '(none)'}, and left the protected tables unchanged."
    )
    check_previous_image(state, options)
    check_routines(state)


def gone_from(boot):
    """What starting the previous image needs from a passed boot check and no
    longer finds, or None. Private copies are cleared away in the end."""
    directory = Path(boot.get("directory") or "")
    for needed in (directory / "data" / DATABASE, directory / "boot.env"):
        if not needed.exists():
            return needed
    return None


def settings_to_go_back_to(state):
    """For a release that changes only the settings: the commit whose settings
    production has today, because undoing it means putting those back. None for any
    other release, which is undone with the settings it brought."""
    commit, source = state["settings_commit"], state["rehearsal_source"]
    if not commit or fly_settings(commit) == fly_settings(source):
        return None
    if inventory_digest(state) != boot_checked_digest(state):
        # A changed test is enough to build another image of the same server.
        if git("diff", "--quiet", commit, source, "--", *SERVER_SOURCE, check=False).returncode:
            return None
    return commit


def start_previous_image(state, options):
    """Start the image production ran at inventory on a copy of the database
    the release image has upgraded, with the same settings: `fly deploy
    --image` would take them from this checkout's fly.toml too. A release that
    changes only the settings is undone with production's own, so there the
    image starts with those. Returns what to record."""
    commit = settings_to_go_back_to(state)
    if inventory_digest(state) == boot_checked_digest(state) and not commit:
        known = state["settings_commit"]
        return {
            "status": "same image",
            "reason": "production already runs this exact image"
            + (", with these settings" if known else ", and which commit its settings are from is not known"),
        }
    record = state["bootcheck"]
    gone = gone_from(record)
    if gone:
        # Without its database the server would make an empty one, and be
        # judged on that.
        raise RehearsalError(f"{gone} is no longer there.")
    if run(
        [DOCKER, "version", "--format", "{{.Server.Version}}"], check=False, timeout=60
    ).returncode:
        raise RehearsalError("Docker is not running here.")
    # Pulled by the tag the command to go back must name (see
    # `deploy_command`), which has to be the very image production ran.
    image = state["image_digest_ref"]
    tag_ref = rehearsal_run_image(state)
    digests = pull_for_amd64(
        state,
        options,
        tag_ref,
        f"the image of release v{state['release_version']}, which production ran at inventory,",
    )
    if image not in digests:
        raise RehearsalError(
            f"{tag_ref} now names {digests}, not the image of release v{state['release_version']}, {image}."
        )
    prefix = f"ironroad-bootcheck-{state['label']}-{record['number']}-previous"
    upgraded = Path(record["directory"])
    number = next_numbered(upgraded, "previous")
    if number > 1:
        # An interrupted check can leave its server running.
        run(
            [DOCKER, "stop", "--time", "120", f"{prefix}{number - 1}"],
            timeout=300,
            check=False,
        )
    directory = private_directory(upgraded / f"previous-{number}")
    data, log_path = directory / "data", directory / "boot.log"
    # The whole folder, as it would find its volume, and its own, so that
    # another try never starts from what this one leaves behind.
    shutil.copytree(upgraded / "data", data)
    own = {}
    if commit:
        own = {"settings_commit": commit, "settings_file": str(directory / "fly.toml")}
        private_file(own["settings_file"], committed_settings(commit))
        boot_environment(directory / "boot.env", commit, keys_from=upgraded / "boot.env")
        # Where the server finds its settings.
        record = record | {"directory": str(directory)}
    try:
        result = boot_on_copy(
            image, f"{prefix}{number}", data, log_path, record, state["rehearsed_ledger"]
        )
    except CommandFailed as error:
        # Only a damaged file is this server's doing; any other failure says
        # nothing of it.
        if not says_damaged(error.result):
            raise
        return {
            "status": "failed",
            "reason": f"the copy cannot be read after its image ran: {error}".rstrip("."),
            "log": str(log_path),
            **own,
        }
    failed = [check for check, ok in result["checks"].items() if not ok]
    if not failed:
        return {"status": "passed", **own, **result}
    if "crash" in result:
        # No answer until it is known whose fault that was.
        return {"status": "not run", "reason": f"{crash_words(result['crash'])} (log: {log_path})", **own, **result}
    if result["checks"]["listened"]:
        reason = "its image starts on the upgraded copy but fails " + ", ".join(failed)
    else:
        reason = f"its image does not start on the upgraded copy (exit code {result['exit_code']})"
    return {"status": "failed", "reason": reason, **own, **result}


def check_previous_image(state, options):
    """Could the server this release replaces be started again afterwards?
    Recorded and said, never enforced: a release may rightly be one-way, so
    nothing here fails the boot check or `predeploy`."""
    record = state["bootcheck"]
    last = record.get("previous_image") or {}
    if last.get("status") in ("passed", "same image"):
        print(way_back(state))
        return
    previous = {
        "status": "running",
        "release_version": state["release_version"],
        "image": state["image_digest_ref"],
        "started_at": now(),
    }
    print(
        f"\nChecking whether the server of release v{state['release_version']} could be started "
        "again after this release."
    )
    # A failure can be this Mac's, such as Docker running out of memory, so
    # it is tested again. It stands until there is a new answer.
    retrying = last.get("status") == "failed"
    if retrying:
        print(f"Last time it did not work: {last['reason']}.")
        previous["failed_before"] = last
    else:
        record["previous_image"] = previous
        state.update(bootcheck=record)
    try:
        previous.update(start_previous_image(state, options))
    except (RehearsalError, OSError) as error:
        previous.update(status="not run", reason=str(error))
    previous.update(finished_at=now())
    if retrying and previous["status"] == "not run":
        print(f"\nNot tested again: {previous['reason']}")
    else:
        record["previous_image"] = previous
        state.update(bootcheck=record)
    for check, ok in previous.get("checks", {}).items():
        print(
            f"  release v{state['release_version']}: {check:<28} {'pass' if ok else 'FAIL'}"
        )
    print(
        f"\n{way_back(state)}\n\n"
        f"The containers ironroad-bootcheck-{state['label']}-{record['number']}-* are kept, not removed. "
        "When you are done with Docker, run `docker logout registry.fly.io` to remove the registry login "
        "and quit Docker before deploying."
    )


def check_routines(state):
    """With --compare-routines: today's server and the new one, each on its own
    copy, must say the same of the player's routines, last times and plans, and
    today's must still list them all after the new one has been. Any difference
    fails the boot check, so nothing is deployed."""
    record = state["bootcheck"]
    if not state["compare_routines"] or (record.get("routines") or {}).get("status") == "passed":
        return
    print("\nComparing the routines, last times and plans that the two servers show.")
    upgraded = Path(record["directory"])
    previous = record.get("previous_image") or {}
    if previous.get("status") != "passed":
        raise RehearsalError(
            f"Today's server did not start on the upgraded copy ({previous.get('status')}: "
            f"{previous.get('reason')}), so its routines cannot be compared."
        )
    number = next_numbered(upgraded, "today")
    directory = private_directory(upgraded / f"today-{number}")
    data, log_path = private_directory(directory / "data"), directory / "boot.log"
    run([ROOT / "tools/scripts/verify-sqlite-backup.sh", Path(state["download_dir"]) / DATABASE, data / DATABASE])
    tie_routines_to_practice_key(data / DATABASE, upgraded / "boot.env")
    held = hevys_routines_kept(data / DATABASE)
    settings = previous.get("settings_file")
    boot_on_copy(
        state["image_digest_ref"],
        f"ironroad-bootcheck-{state['label']}-{record['number']}-today{number}",
        data,
        log_path,
        # With the settings it has today, where those are what the release changes.
        record | ({"directory": str(Path(settings).parent)} if settings else {}),
        ledger(data / DATABASE),
    )

    def answers(log):
        path = Path(log).with_suffix(".answers.json")
        if not path.exists():
            raise RehearsalError(f"The server of {log} was never asked for its routines.")
        return json.loads(path.read_text())

    old = answers(log_path)
    found, moved = routine_differences(old, answers(upgraded / "boot1.log"))
    # Two servers that both leave them out agree, and prove nothing.
    shown = sum(len(folder["routines"]) for folder in old["forecast/routines"][1]["folders"])
    if shown < held:
        raise RehearsalError(
            f"Today's server lists {shown} routines, and the copy holds {held} of Hevy's, so they have not been compared."
        )
    lost = routines_lost(old, answers(previous["log"]))
    if lost:
        found.append(f"{lost} routines are missing once today's server is put back")
    record["routines"] = {"status": "failed" if found else "passed", "differences": found, "estimates_moved": moved, "at": now()}
    if found:
        record["status"] = "failed"
    state.update(bootcheck=record)
    listed = len(old["train"][1]["routines"])
    plans = len(old["forecast/plans"][1]["plans"])
    print(f"  {listed} routines and {plans} saved plans compared; {moved} estimates moved, which stops nothing.")
    if found:
        raise RehearsalError("The routines did not come through the same; do not deploy. " + "; ".join(found) + ".")
    print("  They are the same on both, and today's server still lists every one if it is put back.")


SNAPSHOT_MAX_AGE = datetime.timedelta(minutes=30)


def boot_checked_digest(state):
    reference = state["release_image_digest_ref"] or ""
    return reference.split("@", 1)[1] if "@" in reference else None


def flyctl_supports_only_machines():
    """READ-ONLY and local: does this flyctl's `deploy` know --only-machines?
    True, False, or None when the help text could not be read."""
    try:
        helped = run([FLY, "deploy", "--help"], echo=False, check=False, timeout=60)
    except RehearsalError:
        return None
    text = helped.stdout + helped.stderr
    if helped.returncode and not text:
        return None
    return "--only-machines" in text


def deploy_command(state, only_machines=True, image=None, settings=None):
    # --only-machines follows the 9 September precedent: only the serving
    # Machine is updated, so no other Machine can be touched by the deploy.
    # The tag, not the digest reference: flyctl appends the resolved digest,
    # and a digest reference comes out doubled and invalid (see
    # `rehearsal_run_image`). The post-deploy `predeploy` run proves the
    # serving Machine then runs the boot-checked digest.
    arguments = [
        "fly",
        "deploy",
        "-a",
        APP,
        "--image",
        image or state["release_image_tag_ref"] or state["release_image_digest_ref"],
    ]
    # Without it Fly would use the settings that the live server has now, and say nothing.
    arguments += ["--config", settings or FLY_TOML]
    if only_machines:
        arguments += ["--only-machines", state["serving_machine"]]
    return shlex.join(arguments + ["--ha=false", "--strategy", "immediate"])


def production_has_changed(state):
    """Has a step seen another release or image than inventory did?"""
    return bool(state["build_changed_production"]) or any(
        check.get("phase") == "after deploy"
        for check in state["predeploy_checks"] or []
    )


def way_back(state):
    """What this rehearsal showed about undoing the release by starting the
    image production ran at inventory. The command is printed, never run."""
    version = state["release_version"]
    release = f"release v{version}" if version else "the previous release"
    boot = state["bootcheck"] or {}
    passed = (
        boot.get("status") == "passed"
        and boot.get("attempt") == state["rehearsal_passed_attempt"]
    )
    previous = (boot.get("previous_image") if passed else None) or {}
    status = previous.get("status")
    tested = f"on snapshot {state['snapshot_id']} (rehearsal {state['label']})"
    if status == "passed":
        failed_before = previous.get("failed_before")
        earlier = f" An earlier try failed: {failed_before['reason']}." if failed_before else ""
        # As `predeploy` found this flyctl the last time it looked, or assumed
        # until it has; it does not look again after a deploy.
        found = [
            check["flyctl_only_machines"]
            for check in state["predeploy_checks"] or []
            if "flyctl_only_machines" in check
        ]
        changed = production_has_changed(state)
        waiting = (
            "First stop `make -C tools update-after-server` if it is still running, because it uploads the app "
            "once it has seen the new server. "
        )
        settings = previous.get("settings_file")
        if settings:
            brings = f"its own settings, those of commit {previous['settings_commit']}, and leaves"
        else:
            brings = "this release's settings, and leaves"
        return (
            f"Going back to {release} is PROVEN {tested}: its image starts on the upgraded copy with "
            f"{brings} workouts, XP and events as they were.{earlier} {waiting if changed else ''}"
            f"Only to undo the new server, quit Docker and run this "
            f"from this checkout at {boot['source'][:12]}:"
            # A line to itself only once there is a deploy to undo. Until then
            # it is too easily taken for the command to deploy.
            + ("\n  " if changed else " ")
            + deploy_command(
                state,
                only_machines=found[-1:] != [False],
                image=rehearsal_run_image(state),
                settings=settings,
            )
        )
    reason = (previous.get("reason") or "the boot check has not got that far").rstrip(".")
    if status == "same image":
        return f"Going back to {release} was NOT TESTED: {reason}."
    snapshot_id = snapshot_before_deploy(state)
    snapshot = f"snapshot {snapshot_id}" if snapshot_id else "a snapshot"
    again = " again" if status == "failed" else ""
    if state["build_changed_production"]:
        how = (
            "This rehearsal can no longer test it: its build-only push may have changed production."
        )
    elif passed and gone_from(boot):
        how = (
            f"This rehearsal no longer has the files to test it{again}. Before a deploy, a new "
            "one with a new --label can."
        )
    else:
        how = f"To test it{again}, start Docker and run `{command(state, 'bootcheck')}`."
    if status == "failed":
        return (
            f"Going back to {release} does NOT WORK {tested}: {reason}. Prefer a forward fix. The "
            f"only way back is {snapshot} (section 7 of the production runbook), and everything "
            f"recorded after it would be lost. {how} Log: {previous.get('log')}"
        )
    return (
        f"Going back to {release} was NOT TESTED: {reason}. Until it has been tested, count only "
        f"on {snapshot}: everything recorded after it would be lost. {how}"
    )


def release_carries_image(release, digest, tag_ref):
    """The release shows the boot-checked image either by digest or by the
    tag the build step recorded for that digest."""
    image = field(release, "imageref", "image_ref", "image")
    if isinstance(image, dict):
        if image.get("digest") == digest:
            return True
        tag = image.get("tag")
        named = (
            f"{image.get('registry') or 'registry.fly.io'}/{image.get('repository') or APP}:{tag}"
            if tag
            else None
        )
        return bool(tag_ref) and named == tag_ref
    text = str(image or "")
    if digest in text:
        return True
    return bool(tag_ref) and (text == tag_ref or text.startswith(tag_ref + "@"))


def local_copy_of_release_image(state):
    """True when the local Docker daemon is running and still holds the
    boot-checked image, which `fly deploy --image` could find and re-push."""
    try:
        running = run(
            [DOCKER, "version", "--format", "{{.Server.Version}}"],
            echo=False,
            check=False,
            timeout=60,
        )
    except RehearsalError:
        return False
    if running.returncode:
        return False
    for reference in (
        state["release_image_digest_ref"],
        state["release_image_tag_ref"],
    ):
        if (
            reference
            and not run(
                [DOCKER, "image", "inspect", reference],
                show_stderr=False,
                echo=False,
                check=False,
                timeout=60,
            ).returncode
        ):
            return True
    return False


def wrong_keyless_answers():
    """READ-ONLY: which of KEYLESS_READS the live server answers otherwise."""
    wrong = []
    for path, expected in KEYLESS_READS:
        answer = run(
            ["curl", "-sS", "-m", "20", "-o", "/dev/null", "-w", "%{http_code}", f"https://{APP}.fly.dev{path}"],
            check=False,
            timeout=60,
        ).stdout.strip()
        if answer not in expected:
            said = "nothing" if answer in ("", "000") else answer
            wrong.append(f"{path} answers {said} without a key, not {' or '.join(expected)}")
    return wrong


def predeploy(state, options):
    """READ-ONLY: run before AND after `fly deploy`; it tells which from the
    release history. Before: the rehearsal Machine is stopped and unmanaged,
    the snapshot is under 30 minutes old, and no local copy of the image could
    be re-pushed. After: production runs the boot-checked image, and nothing
    else changed."""
    state.require(
        "rehearsal_machine", "rehearsal_volume", "serving_machine", "canonical_volume"
    )
    refuse_after_production_change(state)
    machines = read_machines()
    volumes = read_volumes()
    serving, canonical = serving_identity(machines, volumes)
    if canonical.get("id") != state["canonical_volume"]:
        raise RehearsalError(
            f"The canonical volume is now {canonical.get('id')}, not {state['canonical_volume']}."
        )
    newest, history_of_releases = releases()
    # Missing values stop here rather than comparing equal to each other,
    # which would make a post-deploy run look like a pre-deploy one.
    newest_version = release_version_of(newest)
    serving_digest = serving_digest_of(serving)
    recorded_version = release_version_of({"version": state["release_version"]})
    recorded_digest = inventory_digest(state)
    after_deploy = (
        newest_version != recorded_version or serving_digest != recorded_digest
    )
    phase = "after deploy" if after_deploy else "before deploy"
    print(
        f"Phase: {phase} (newest release v{newest_version}, serving image {serving_digest}; "
        f"inventory recorded v{recorded_version}, {recorded_digest})."
    )
    problems = []
    if serving.get("id") != state["serving_machine"]:
        problems.append(
            f"the serving Machine is now {serving.get('id')}, not {state['serving_machine']}"
        )
    rehearsal = verify_rehearsal_machine(state, machines, serving)
    if lifecycle(rehearsal) != "stopped":
        problems.append(
            f"the rehearsal Machine is {rehearsal.get('state')}, not stopped"
        )
    by_digest = {}
    for item in history_of_releases:
        found = re.search(r"sha256:[0-9a-f]{64}", release_image(item))
        if found:
            by_digest.setdefault(found.group(0), field(item, "version"))
    others = []
    for machine in machines:
        if machine.get("id") in (serving.get("id"), rehearsal.get("id")):
            continue
        config = machine.get("config") or {}
        digest = (machine.get("image_ref") or {}).get("digest")
        metadata = config.get("metadata") or {}
        others.append(
            {
                "id": machine.get("id"),
                "state": machine.get("state"),
                "image": config.get("image"),
                "digest": digest,
                "release_with_this_image": by_digest.get(digest),
                "deploy_metadata": sorted(
                    k
                    for k in ("fly_process_group", "fly_platform_version")
                    if k in metadata
                ),
                "services": len(config.get("services") or []),
                "volumes": mount_volumes(machine),
            }
        )
    record = {
        "at": now(),
        "phase": phase,
        "release_version": newest_version,
        "release_image": release_image(newest),
        "serving_machine": serving.get("id"),
        "serving_state": serving.get("state"),
        "serving_digest": serving_digest,
        "rehearsal_machine": rehearsal.get("id"),
        "rehearsal_state": rehearsal.get("state"),
        "rehearsal_image": (rehearsal.get("config") or {}).get("image"),
        "rehearsal_digest": (rehearsal.get("image_ref") or {}).get("digest"),
        "other_machines": others,
    }
    for machine in others:
        if machine["deploy_metadata"] or machine["services"]:
            problems.append(
                f"non-serving Machine {machine['id']} has "
                f"{', '.join(machine['deploy_metadata']) or 'no deploy metadata'} and {machine['services']} service(s)"
            )
    history = list(state["predeploy_checks"] or [])
    if history:
        last = history[-1]
        if (last.get("rehearsal_digest"), last.get("rehearsal_image")) != (
            record["rehearsal_digest"],
            record["rehearsal_image"],
        ):
            problems.append(
                "the rehearsal Machine's image changed since the previous check"
            )
        earlier = {m["id"]: m for m in last.get("other_machines") or []}
        for machine in others:
            old = earlier.get(machine["id"])
            if old and (old.get("digest"), old.get("image")) != (
                machine["digest"],
                machine["image"],
            ):
                problems.append(
                    f"non-serving Machine {machine['id']} changed image since the previous check"
                )
    checked = boot_checked_digest(state)
    source = state["release_image_source"]
    boot = state["bootcheck"] or {}
    if not checked or boot.get("status") != "passed":
        problems.append(
            "there is no passed boot check, so there is no verified image to deploy or to compare "
            f"production with (boot check: {boot.get('status') or 'not run'})"
        )
    if state["compare_routines"] and (boot.get("routines") or {}).get("status") != "passed":
        problems.append("the player's routines have not been compared, which this rehearsal was asked to do")
    if not after_deploy:
        created, snapshot_id = newest_snapshot(state)
        if created is None:
            problems.append("no completed snapshot is recorded")
        else:
            age = datetime.datetime.now(datetime.timezone.utc) - created
            minutes = int(age.total_seconds() // 60)
            record["snapshot"] = {"id": snapshot_id, "age_minutes": minutes}
            print(f"The newest snapshot, {snapshot_id}, is {minutes} minutes old.")
            if age > SNAPSHOT_MAX_AGE:
                problems.append(
                    f"the newest snapshot is {minutes} minutes old, over the 30-minute limit; take a new one "
                    f"with `{command(state, 'freshsnapshot')}` immediately before deploying"
                )
        if checked and local_copy_of_release_image(state):
            problems.append(
                "Docker is running and still holds the release image, which `fly deploy --image` could "
                "find and push again under a different digest; quit Docker before deploying"
            )
        if source and fly_settings() != fly_settings(source):
            problems.append(
                f"{ROOT / FLY_TOML}, which gives the server its settings, is no longer the one that was "
                f"rehearsed; deploy from commit {source[:12]}, or rehearse the new one"
            )
        supported = flyctl_supports_only_machines()
        record["flyctl_only_machines"] = supported
    else:
        if checked and serving_digest != checked:
            problems.append(
                f"the serving Machine runs {serving_digest}, not the boot-checked {checked}"
            )
        if checked and not release_carries_image(
            newest, checked, state["release_image_tag_ref"]
        ):
            problems.append(
                f"the newest release's image ({record['release_image'] or 'not shown'}) is neither the "
                f"boot-checked {checked} nor its tag {state['release_image_tag_ref']}. If this is the only "
                "problem and the serving digest matched, stop and ask for a review; do not roll back"
            )
        if lifecycle(serving) != "started":
            problems.append(
                f"the serving Machine is {serving.get('state')}, not started"
            )
        health = serving.get("checks")
        if health is None:
            # fly.toml defines the /health check, so its absence from the
            # listing is itself a reason not to call the deploy good.
            problems.append(
                "the Machine listing shows no health checks, although fly.toml defines /health; check "
                "`fly checks list -a ironroad` and run this again"
            )
        else:
            failing = [
                f"{check.get('name')}={check.get('status')}"
                for check in health
                if str(check.get("status") or "").lower() != "passing"
            ]
            if failing or not health:
                problems.append(
                    "the serving Machine's health checks are not all passing yet "
                    f"({', '.join(failing) or 'none listed'}); the migration may still be running, so "
                    "wait a minute and run this again"
                )
        settings = server_settings(source)
        differing = other_settings(serving, settings)
        if differing:
            problems.append(
                f"the serving Machine's settings are not those of the rehearsed fly.toml: {', '.join(differing)}"
            )
        else:
            print(
                f"The serving Machine's configuration has all {len(settings)} settings of fly.toml and no "
                "others. A Fly secret of the same name would still win."
            )
        if not problems:
            problems += wrong_keyless_answers()
    record["problems"] = problems
    state.update(predeploy_checks=history + [record])
    print(
        f"\nServing Machine {serving.get('id')}: {serving.get('state')}, image {serving_digest}, "
        f"newest release v{newest_version}."
    )
    print(f"Rehearsal Machine {rehearsal.get('id')}: {rehearsal.get('state')}.")
    for machine in others:
        release = machine["release_with_this_image"]
        print(
            f"Other Machine {machine['id']}: {machine['state']}, image {machine['image']}, "
            f"{('the image of release v' + str(release)) if release else 'an image not in the release history'}, "
            f"deploy metadata {', '.join(machine['deploy_metadata']) or 'none'}."
        )
    if problems:
        raise RehearsalError(f"Not ready ({phase}): " + "; ".join(problems) + ".")
    print(
        "\n"
        + ("" if after_deploy else "LATER, ONLY TO UNDO THE DEPLOY\n")
        + f"{way_back(state)}\n"
    )
    if after_deploy:
        last_migration = (state["rehearsed_ledger"] or ["(unknown)"])[-1]
        state.update(post_deploy_verified_at=now())
        print(
            f"Post-deploy check passed. Production runs the boot-checked image, whose registered ledger "
            f"ends in {last_migration}. The server applies every registered migration before it opens "
            "its listener (game/sources/IronroadPersistence/Database.swift:18; the entrypoint exits if "
            f"that fails), so a passing health check on this image means the production ledger now "
            f"ends in {last_migration}. The image has no sqlite3, and the runbook forbids copying the "
            "live file, so this is the read-only proof available."
        )
        print(time_taken(state))
    else:
        print("TO DEPLOY NOW")
        only = record.get("flyctl_only_machines")
        if only is False:
            print(
                "NOTE: this flyctl's `deploy --help` does not list --only-machines, so the command "
                "below leaves it out. `predeploy` after the deploy still checks every other Machine."
            )
        elif only is None:
            print(
                "NOTE: could not read `fly deploy --help`; the command below assumes --only-machines exists."
            )
        created, snapshot_id = newest_snapshot(state)
        deadline = (created + SNAPSHOT_MAX_AGE).astimezone()
        print(
            "Pre-deploy check passed.\n"
            f"Deploy before {deadline:%H:%M} local time ({deadline:%Z}), 30 minutes after snapshot "
            f"{snapshot_id} was created. Deploy exactly the boot-checked image, in {ROOT}, whose fly.toml "
            "gives the server its settings:\n  "
            + deploy_command(state, only_machines=only is not False)
            + "\n`--strategy immediate` returns before the new server has finished migrating. After it "
            f"returns, run `{command(state, 'predeploy')}` until it passes; it does not wait itself, "
            "and fails while the health check is not yet passing."
        )


def report(state, options):
    print(json.dumps(state.values, indent=2, sort_keys=True))
    passed = bool(state["rehearsal_passed_attempt"]) and state["rehearsal_exit"] == 0
    boot = state["bootcheck"] or {}
    current = boot.get("attempt") == state["rehearsal_passed_attempt"]
    if boot.get("status") == "passed" and current:
        boot_line = f"Boot check PASSED on {boot.get('image')}"
    elif boot.get("status") == "not run":
        boot_line = "Boot check NOT RUN (skipped with --skip-bootcheck)"
    elif boot.get("status") and current:
        boot_line = f"Boot check {boot['status'].upper()}"
    else:
        boot_line = "Boot check not yet run for the current attempt"
    if passed and state["rehearsal_method"] == RELEASE_IMAGE:
        proven = boot.get("status") == "passed" and current
        rehearsed = "PASSED by the release image" if proven else "waits for the boot check"
        rehearsed += f" (attempt {state['rehearsal_passed_attempt']})"
    elif passed:
        rehearsed = f"PASSED (attempt {state['rehearsal_passed_attempt']})"
    else:
        rehearsed = "has not passed"
    print(
        f"\nRehearsal {rehearsed}"
        + f". {boot_line}. Receipt: {state.path}"
    )
    changed = production_has_changed(state)
    ready = passed and boot.get("status") == "passed" and current and not changed
    print("Workout XP policy: " + str(boot.get("workout_xp_finalization_policy", "not yet measured")))
    print("Pending workout outcomes: " + str(boot.get("pending_outcome_count", "not yet measured")) + " (before boot)")
    print("Pending workout outcomes after boot: " + str(boot.get("pending_outcome_count_after_boot", "not yet measured")))
    if time_taken(state):
        print(time_taken(state))
    print(way_back(state))
    print(
        "Ready to deploy: "
        + ("yes, once `predeploy` passes" if ready else "no")
        + (", production has changed since the inventory" if changed else "")
    )
    if ready:
        print(
            "Next:\n"
            f"  docker logout registry.fly.io   (removes the registry login the boot check added)\n"
            f"  quit Docker, so `fly deploy` cannot find and re-push a local copy of the image\n"
            f"  {command(state, 'freshsnapshot')}   (unless the snapshot is under 30 minutes old)\n"
            f"  {command(state, 'predeploy')}   (prints the exact deploy command)\n"
            f"  the deploy command, then {command(state, 'predeploy')} again until it passes"
        )
    if state["rehearsal_machine"]:
        print(
            f"The isolated Machine {state['rehearsal_machine']} and volume {state['rehearsal_volume']} are kept "
            "until the drill is signed off; destroying them is a separate reviewed cleanup."
        )


STATUS_KEYS = {
    "inventory": "inventory_at",
    "snapshot": "snapshot_at",
    "restore": "restored_at",
    "fetch": "fetched_at",
    "stop": "stopped_at",
    "rehearse": "rehearsed_at",
    "freshsnapshot": "predeploy_snapshot_at",
}


def time_taken(state):
    """How long since the inventory each step finished, against the limit."""
    if not state["inventory_at"]:
        return ""
    start = parse_time(state["inventory_at"])
    finished = [
        (step, state[key])
        for step, key in STATUS_KEYS.items()
        if step not in ("inventory", "freshsnapshot")
    ]
    finished += [
        ("bootcheck", (state["bootcheck"] or {}).get("finished_at")),
        ("live", state["post_deploy_verified_at"]),
    ]
    parts = [
        (step, (parse_time(value) - start).total_seconds() / 60)
        for step, value in finished
        if value
    ]
    if not parts:
        return ""
    total = max(minutes for _, minutes in parts)
    verdict = (
        f"minutes, OVER the {RELEASE_LIMIT_MINUTES} allowed"
        if total > RELEASE_LIMIT_MINUTES
        else f"minutes of the {RELEASE_LIMIT_MINUTES} allowed"
    )
    listed = ", ".join(f"{step} {minutes:.1f}" for step, minutes in parts)
    return f"Time since the inventory: {total:.0f} {verdict} ({listed})."


def status(state, options):
    for step in STEPS[:-1] + ("freshsnapshot",):
        if step == "bootcheck":
            print(
                f"  {step:<13} {(state['bootcheck'] or {}).get('status') or 'not yet'}"
            )
        else:
            value = state[STATUS_KEYS[step]]
            print(f"  {step:<13} {'done ' + value if value else 'not yet'}")
    attempts = state["rehearsal_attempts"] or []
    if attempts:
        print(
            "  attempts      "
            + ", ".join(f"{a['attempt']} exit {a.get('exit')}" for a in attempts)
        )
    checks = state["predeploy_checks"] or []
    if checks:
        print(f"  predeploy     {len(checks)} run(s), last {checks[-1]['at']}")
    print(f"Receipt: {state.path}")


def parse_arguments(argv):
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument(
        "step", nargs="?", default="status", choices=(*STEPS, "all", *EXTRA_STEPS)
    )
    parser.add_argument(
        "--label",
        help="rehearsal folder name: 1-10 of a-z, 0-9 and '-'. Default: the most recently "
        "used rehearsal not yet verified after deploy (for `report`, verified or not), "
        "otherwise today's date",
    )
    parser.add_argument(
        "--build-work-root",
        nargs="?",
        const=True,
        default=False,
        metavar="ABSOLUTE_PATH",
        help="absolute build/cache root for the rehearse step's Swift builds, such as an explicit "
        "local path on the laptop; given without a path, it prompts for one. Saved for this "
        "rehearsal. Otherwise reuse the saved root or the verified external SSD default",
    )
    parser.add_argument(
        "--local-build",
        action="store_true",
        help="also compile this checkout and run its migrations on this Mac before the boot check "
        "(4 to 14 minutes). The release image applies them either way",
    )
    parser.add_argument(
        "--skip-bootcheck",
        action="store_true",
        help="needs --local-build, because otherwise the boot check is the rehearsal: record the exact-image boot check as NOT RUN instead of running it",
    )
    parser.add_argument(
        "--preapprove-rehearsal",
        action="store_true",
        help='answer as "yes" every confirm() prompt that acts only on a snapshot, a newly '
        "created rehearsal volume or Machine, or a boot-check image push to the registry, "
        "printing the usual warning line plus a pre-approval line, and recording each one "
        "(action text and timestamp) in this rehearsal's state.json for an audit trail. Anything "
        "that could change the serving Machine, its volume, its image, or deploy metadata still "
        "asks: this flag never answers those. Every automated safety check (predeploy checks, "
        "the snapshot age limit, digest checks, Docker checks) still runs exactly as it does "
        "without the flag; this only replaces the typed answer on the isolated steps. ask_id() "
        "identifier prompts are not confirmations and are not affected. Applies only to this "
        "invocation: it is never saved to state.json and does not carry over to a later run that "
        "resumes the same --label",
    )
    parser.add_argument(
        "--compare-routines",
        action="store_true",
        help="for a release that changes how routines are kept: also start today's server on a copy of its own, and "
        "stop unless both show the same routines, folders, order, last times and saved plans. Saved for this rehearsal",
    )
    options = parser.parse_args(argv)
    if options.compare_routines and options.skip_bootcheck:
        parser.error("--compare-routines is part of the boot check, so it cannot go with --skip-bootcheck")
    if options.skip_bootcheck and options.step == "all" and not options.local_build:
        parser.error(
            "--skip-bootcheck needs --local-build: without a local build, the boot check is what "
            "rehearses the migrations"
        )
    if (
        isinstance(options.build_work_root, str)
        and not Path(options.build_work_root).is_absolute()
    ):
        # Also catches `--build-work-root all`, which would take the step name as the path.
        parser.error(
            "--build-work-root takes an absolute path, after the step: "
            'all --build-work-root "/absolute/path"'
        )
    return parser, options


def main(argv):
    parser, options = parse_arguments(argv)
    base = rehearsal_base()
    unfinished = unfinished_labels(base)
    if options.label is None and options.step == "report":
        # It resumes nothing, and after a deploy it is what says how to go
        # back, so a rehearsal that has been verified counts as well.
        used = unfinished_labels(base, verified_too=True)
        if used:
            options.label = used[0]
            age = rehearsal_age(base / options.label)
            print(
                f"Using --label {options.label}, the most recently used rehearsal, started "
                f"{format_age(age)} ago. For another one, pass --label <name>."
            )
    if options.label is None:
        # Resuming after midnight must not start a second snapshot, volume
        # and Machine under a new date.
        if unfinished:
            options.label = unfinished[0]
            age = rehearsal_age(base / options.label)
            print(
                f"Using --label {options.label}, the most recent rehearsal not yet verified after "
                f"deploy, started {format_age(age)} ago. To start a new one instead, pass --label <new name>."
            )
            if age > STALE_REHEARSAL:
                if (
                    answer(
                        f'That rehearsal is over 48 hours old. Type "yes" to resume {options.label}, '
                        "anything else to stop: "
                    )
                    != "yes"
                ):
                    print(
                        "Stopped. To start a new rehearsal, pass --label <new name>; to resume that one, "
                        f"pass --label {options.label}.",
                        file=sys.stderr,
                    )
                    return 1
        else:
            today = datetime.date.today()
            options.label = today.isoformat()
            if options.step == "all" and is_live(base, options.label):
                names = (f"{today:%m-%d}-{number}" for number in range(2, 100))
                options.label = next(name for name in names if not is_live(base, name))
                print(f"An earlier release today used the date, so this one is --label {options.label}.")
    if not re.fullmatch(LABEL_PATTERN, options.label):
        parser.error("--label must be 1-10 characters of a-z, 0-9 and '-'.")
    state = State(options.label)
    if options.compare_routines:
        state.update(compare_routines=True)
    others = [name for name in unfinished if name != options.label]
    if others:
        print(
            f"Other unfinished rehearsals: {', '.join(others)}. To resume one, pass --label <name>."
        )
    steps = STEPS if options.step == "all" else (options.step,)
    functions = {name: globals()[name] for name in STEPS + EXTRA_STEPS}
    resume = command(
        state,
        options.step,
        *(["--local-build"] if options.local_build else []),
        *(["--skip-bootcheck"] if options.skip_bootcheck else []),
    )
    early = EarlyImageBuild(state, options)
    try:
        if options.step in ("all", "snapshot"):
            print("\n== local checks ==", flush=True)
            boot = state["bootcheck"] or {}
            finished = (
                boot.get("status") in ("passed", "not run")
                and boot.get("attempt") == state["rehearsal_passed_attempt"]
            )
            preflight(state, options, docker=not finished)
        for step in steps:
            early.check()
            if step == "bootcheck":
                early.wait()
                early.check()
            print(f"\n== {step} ==", flush=True)
            if options.step in COPY_STEPS:
                refuse_a_copy_to_an_assistant(state)
            functions[step](state, options)
            if step == "inventory" and options.step == "all":
                # Before anything is made or built for it.
                refuse_a_copy_to_an_assistant(state)
                early.start()
    except RehearsalError as error:
        sys.stdout.flush()
        # Whether its build reached production must be known before stopping.
        early.wait()
        if early.error is not None and str(early.error) not in str(error):
            print(f"\nThe release image: {early.error}", file=sys.stderr)
        print(f"\nSTOPPED: {error}", file=sys.stderr)
        print(
            f"Progress is saved in {state.path}. To resume:\n  {resume}",
            file=sys.stderr,
        )
        return 1
    except KeyboardInterrupt:
        print(
            f"\nInterrupted. Progress is saved in {state.path}. To resume:\n  {resume}",
            file=sys.stderr,
        )
        return 130
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
