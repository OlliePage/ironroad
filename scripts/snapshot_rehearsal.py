#!/usr/bin/env python3
"""Snapshot-backed migration rehearsal for a production release.

Runs sections 2 and 3 of docs/operations/production-runbook.md from the
operator's Mac, which needs `fly` signed in to the ironroad app plus `swift`
and `sqlite3`. Every command is printed before it runs. Each production
mutation (a snapshot, a restored volume, an isolated Machine, stopping that
Machine) asks for a typed "yes" first. Nothing is ever deleted: the rehearsal
volume and Machine are kept until the drill is signed off, as the runbook
requires, and cleanup is a separate reviewed action.

Private database copies stay under this checkout's shared Git directory in
ironroad-rehearsals/<label>/, mode 0700 directories and 0600 files, never in
the working tree.

    python3 scripts/snapshot_rehearsal.py all        # every step, in order
    python3 scripts/snapshot_rehearsal.py status     # what has been done
    python3 scripts/snapshot_rehearsal.py <step>     # inventory | snapshot |
                                                     # restore | fetch | stop |
                                                     # rehearse | report
"""

import argparse
import datetime
import json
import os
from pathlib import Path
import re
import shlex
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[1]
APP = "ironroad"
REGION = "lhr"
CANONICAL_VOLUME_NAME = "ironroad_data"
DATABASE = "ironroad.sqlite"
FLY = os.environ.get("IRONROAD_FLY", "fly")
STEPS = ("inventory", "snapshot", "restore", "fetch", "stop", "rehearse", "report")


class RehearsalError(Exception):
    pass


def run(arguments, *, capture=True, check=True, timeout=600):
    print("$ " + shlex.join(str(argument) for argument in arguments), flush=True)
    result = subprocess.run(
        [str(argument) for argument in arguments],
        text=True,
        stdout=subprocess.PIPE if capture else None,
        stderr=subprocess.PIPE if capture else None,
        timeout=timeout,
    )
    if capture:
        if result.stdout.strip():
            print(result.stdout.rstrip())
        if result.stderr.strip():
            print(result.stderr.rstrip(), file=sys.stderr)
    if check and result.returncode:
        raise RehearsalError(f"{arguments[0]} exited {result.returncode}.")
    return result


def confirm(action):
    print(f"\nPRODUCTION MUTATION: {action}")
    answer = input('Type "yes" to continue, anything else to stop: ').strip()
    if answer != "yes":
        raise RehearsalError(
            "Stopped before the production change; nothing was changed by this step."
        )


def ask_id(prompt, pattern):
    """IDs are read from stdin, never from arguments, and checked for shape."""
    value = input(prompt).strip().strip("'\"").replace("\\", "")
    if not re.fullmatch(pattern, value):
        raise RehearsalError(f"{value!r} does not look like the expected identifier.")
    return value


def json_output(arguments):
    output = run(arguments).stdout
    try:
        return json.loads(output)
    except json.JSONDecodeError as error:
        raise RehearsalError(f"{arguments[0]} did not return JSON.") from error


class State:
    def __init__(self, label):
        common = subprocess.run(
            ["git", "-C", str(ROOT), "rev-parse", "--git-common-dir"],
            text=True,
            capture_output=True,
            check=True,
        ).stdout.strip()
        base = (ROOT / common).resolve() / "ironroad-rehearsals"
        self.directory = base / label
        self.directory.mkdir(mode=0o700, parents=True, exist_ok=True)
        os.chmod(base, 0o700)
        os.chmod(self.directory, 0o700)
        self.path = self.directory / "state.json"
        self.values = (
            json.loads(self.path.read_text())
            if self.path.exists()
            else {"label": label}
        )

    def __getitem__(self, key):
        return self.values.get(key)

    def update(self, **values):
        self.values.update(values)
        self.path.write_text(json.dumps(self.values, indent=2, sort_keys=True) + "\n")
        os.chmod(self.path, 0o600)

    def require(self, *keys):
        missing = [key for key in keys if not self.values.get(key)]
        if missing:
            raise RehearsalError(
                "Run the earlier steps first; missing: " + ", ".join(missing)
            )


def now():
    return datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds")


def inventory(state):
    """READ-ONLY: the serving Machine, its image and its canonical volume."""
    machines = json_output([FLY, "machine", "list", "-a", APP, "--json"])
    serving = [
        m
        for m in machines
        if m.get("state") == "started"
        and any(
            mount.get("volume") for mount in (m.get("config") or {}).get("mounts") or []
        )
    ]
    if len(serving) != 1:
        for machine in machines:
            print(
                f"  {machine.get('id')}  {machine.get('state')}  {(machine.get('config') or {}).get('image')}"
            )
        raise RehearsalError(
            f"Expected exactly one started Machine with a volume, found {len(serving)}."
        )
    machine = serving[0]
    image = machine["config"]["image"]
    volume = machine["config"]["mounts"][0]["volume"]
    volumes = json_output([FLY, "volumes", "list", "-a", APP, "--json"])
    named = [v for v in volumes if v.get("id") == volume]
    if not named or named[0].get("name") != CANONICAL_VOLUME_NAME:
        raise RehearsalError(
            f"The serving Machine's volume {volume} is not named {CANONICAL_VOLUME_NAME}."
        )
    state.update(
        serving_machine=machine["id"],
        image=image,
        canonical_volume=volume,
        inventory_at=now(),
    )
    print(
        f"\nServing Machine {machine['id']}, image {image}, canonical volume {volume}."
    )


def snapshot(state):
    state.require("canonical_volume")
    if state["snapshot_id"]:
        print(
            f"Snapshot {state['snapshot_id']} already taken at {state['snapshot_at']}; skipping."
        )
        return
    confirm(
        f"create a snapshot of the canonical volume {state['canonical_volume']} "
        "(read-only for the serving database; Fly keeps it for the volume's retention period)."
    )
    created = json_output(
        [
            FLY,
            "volumes",
            "snapshots",
            "create",
            state["canonical_volume"],
            "-a",
            APP,
            "--json",
        ]
    )
    snapshot_id = created.get("id") if isinstance(created, dict) else None
    if not snapshot_id:
        snapshot_id = ask_id(
            "Paste the new snapshot ID from the output above: ", r"vs_[A-Za-z0-9]+"
        )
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
    if not any(item.get("id") == snapshot_id for item in listed):
        raise RehearsalError(
            f"Snapshot {snapshot_id} is not in the volume's snapshot list; do not deploy."
        )
    state.update(snapshot_id=snapshot_id, snapshot_at=now())
    print(
        f"\nSnapshot {snapshot_id} is listed. It is not a tested backup until the rehearsal passes."
    )


def restore(state):
    state.require("snapshot_id", "image")
    if not state["rehearsal_volume"]:
        name = "ironroad_rehearsal_" + state["label"].replace("-", "")
        confirm(
            f"create a NEW volume {name} from snapshot {state['snapshot_id']} "
            "(billable; the canonical volume is not touched)."
        )
        created = json_output(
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
            ]
        )
        volume = created.get("id") if isinstance(created, dict) else None
        if not volume:
            volume = ask_id(
                "Paste the new volume ID from the output above: ", r"vol_[A-Za-z0-9]+"
            )
        state.update(rehearsal_volume=volume, rehearsal_volume_name=name)
    if not state["rehearsal_machine"]:
        confirm(
            f"start an ISOLATED Machine running only `sleep infinity` with volume "
            f"{state['rehearsal_volume']} at /data: no public ports, no DNS, restart policy no."
        )
        result = run(
            [
                FLY,
                "machine",
                "run",
                state["image"],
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
            ]
        )
        found = re.findall(r"\b([0-9a-f]{14})\b", result.stdout + result.stderr)
        machine = (
            found[0]
            if len(set(found)) == 1
            else ask_id(
                "Paste the new isolated Machine ID from the output above: ",
                r"[0-9a-f]{14}",
            )
        )
        if machine == state["serving_machine"]:
            raise RehearsalError(
                "That is the serving Machine's ID; refusing to use it."
            )
        state.update(rehearsal_machine=machine, restored_at=now())
    print(
        f"\nIsolated Machine {state['rehearsal_machine']} holds volume {state['rehearsal_volume']}."
    )


def fetch(state):
    """READ-ONLY on the isolated Machine: download the database and its sidecars."""
    state.require("rehearsal_machine")
    if state["rehearsal_machine"] == state["serving_machine"]:
        raise RehearsalError("Refusing to read from the serving Machine.")
    download = state.directory / "download"
    download.mkdir(mode=0o700, exist_ok=True)
    if (download / DATABASE).exists():
        print(f"{download / DATABASE} already downloaded; skipping.")
        return
    machine = ["-a", APP, "--machine", state["rehearsal_machine"]]
    listing = run([FLY, "ssh", "sftp", "find", "/data", *machine]).stdout
    present = [
        name
        for name in (DATABASE, DATABASE + "-wal", DATABASE + "-shm")
        if re.search(r"(^|/)" + re.escape(name) + r"\s*$", listing, re.MULTILINE)
    ]
    if DATABASE not in present:
        raise RehearsalError(f"/data/{DATABASE} is not on the restored volume.")
    for name in present:
        run(
            [FLY, "ssh", "sftp", "get", f"/data/{name}", str(download / name), *machine]
        )
        os.chmod(download / name, 0o600)
    state.update(downloaded=present, fetched_at=now())
    print(f"\nDownloaded {', '.join(present)} into {download}.")


def stop(state):
    state.require("rehearsal_machine")
    if state["stopped_at"]:
        print(f"Isolated Machine already stopped at {state['stopped_at']}; skipping.")
        return
    confirm(
        f"stop the isolated Machine {state['rehearsal_machine']} (reversible; it is kept, not destroyed)."
    )
    run([FLY, "machine", "stop", state["rehearsal_machine"], "-a", APP])
    state.update(stopped_at=now())


def rehearse(state):
    """LOCAL: consolidate the download and apply this checkout's migrations to a copy."""
    state.require("downloaded")
    if " " in str(ROOT):
        # The migration helper imports the persistence module through the Swift
        # REPL, which splits a checkout path at its spaces ("2TB SSD_Storage").
        raise RehearsalError(
            f"Run this step from a checkout whose path has no spaces; {ROOT} has one. "
            "The laptop's ~/Developer/ironroad works."
        )
    head = subprocess.run(
        ["git", "-C", str(ROOT), "rev-parse", "HEAD"],
        text=True,
        capture_output=True,
        check=True,
    ).stdout.strip()
    registered = re.findall(
        r'registerMigration\("([^"]+)"',
        (ROOT / "Sources/IronroadPersistence/Database.swift").read_text(),
    )
    print(
        f"Rehearsing migrations from checkout {head[:12]}; newest registered: {registered[-1]}."
    )
    copy = state.directory / f"ironroad-{state['label']}.rehearsal.sqlite"
    if not copy.exists():
        run(
            [
                ROOT / "scripts/verify-sqlite-backup.sh",
                state.directory / "download" / DATABASE,
                copy,
            ],
            capture=False,
        )
    log = state.directory / "rehearsal.log"
    with open(log, "w") as handle:
        os.chmod(log, 0o600)
        print(
            "$ "
            + shlex.join(
                [
                    str(ROOT / "scripts/rehearse-sqlite-migrations.sh"),
                    str(copy),
                    "--confirm-disposable-copy",
                ]
            ),
            flush=True,
        )
        result = subprocess.run(
            [
                ROOT / "scripts/rehearse-sqlite-migrations.sh",
                copy,
                "--confirm-disposable-copy",
            ],
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            timeout=3600,
        )
        handle.write(result.stdout)
    print(result.stdout.rstrip())
    state.update(
        rehearsal_source=head,
        newest_migration=registered[-1],
        rehearsal_log=str(log),
        rehearsal_exit=result.returncode,
    )
    if result.returncode:
        raise RehearsalError(
            f"The migration rehearsal failed (exit {result.returncode}); do not deploy."
        )
    state.update(rehearsed_at=now())


def report(state):
    print(json.dumps(state.values, indent=2, sort_keys=True))
    passed = state["rehearsal_exit"] == 0
    print(
        "\nRehearsal "
        + ("PASSED" if passed else "has not passed")
        + f". Receipt: {state.path}"
    )
    if state["rehearsal_machine"]:
        print(
            f"The isolated Machine {state['rehearsal_machine']} and volume {state['rehearsal_volume']} are kept "
            "until the drill is signed off. Before deploying, confirm the Machine is stopped; "
            "destroying it and the volume is a separate reviewed cleanup."
        )


def status(state):
    for step, key in zip(
        STEPS,
        (
            "inventory_at",
            "snapshot_at",
            "restored_at",
            "fetched_at",
            "stopped_at",
            "rehearsed_at",
            None,
        ),
    ):
        if key:
            print(f"  {step:<10} {'done ' + state[key] if state[key] else 'not yet'}")
    print(f"Receipt: {state.path}")


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument(
        "step", nargs="?", default="status", choices=(*STEPS, "all", "status")
    )
    parser.add_argument(
        "--label",
        default=datetime.date.today().isoformat(),
        help="rehearsal folder name, default today's date",
    )
    options = parser.parse_args(argv)
    state = State(options.label)
    steps = STEPS if options.step == "all" else (options.step,)
    try:
        for step in steps:
            print(f"\n== {step} ==", flush=True)
            {"status": status, **{name: globals()[name] for name in STEPS}}[step](state)
    except (
        RehearsalError,
        subprocess.TimeoutExpired,
        subprocess.CalledProcessError,
    ) as error:
        print(f"\nSTOPPED: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
