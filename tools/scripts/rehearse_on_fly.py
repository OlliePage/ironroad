#!/usr/bin/env python3
"""A rehearsal that copies nobody's data to a Mac.

The same rehearsal as tools/scripts/snapshot_rehearsal.py, which is still the one a
release uses: Ollie decides when this takes its place. There, the live database
is copied to the Mac that releases, and agents work on it. Here it stays on Fly.
A Machine with no services gets a volume made from the snapshot, starts the new
server and today's on copies of it, and compares. Only counts, yes or no, and
words from Ironroad's own code come back (rehearsal_room/facts.py).

It is that script with five parts exchanged (`EXCHANGED`), so everything else, and
every rule about asking first, resuming and never deleting, is the same code.
Its receipts have a folder of their own and hold nothing private. It needs no
Docker. What each step proves, and what is not tried yet, is in
docs/operations/2026-12-29-rehearsal-without-a-copy.md.

    python3 tools/scripts/rehearse_on_fly.py all            # every rehearsal step, in order
    python3 tools/scripts/rehearse_on_fly.py status         # what has been done
    python3 tools/scripts/rehearse_on_fly.py <step>         # inventory | snapshot | restore |
                                                            # bootcheck | stop | report
    python3 tools/scripts/rehearse_on_fly.py predeploy      # before AND after `fly deploy`
    python3 tools/scripts/rehearse_on_fly.py freshsnapshot  # a new snapshot just before deploy
"""

import base64
import datetime
import importlib.util
import json
from pathlib import Path
import re
import shlex
import sys
import time

HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE), str(HERE / "rehearsal_room")]

import facts


def _parts():
    """The old script again, as a module of this one's own, so that exchanging
    parts of it changes nothing for anybody who runs or imports the old one."""
    spec = importlib.util.spec_from_file_location("rehearse_on_fly_parts", HERE / "snapshot_rehearsal.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


old = _parts()
OLD_BASE, OLD_VERIFY, OLD_PREFLIGHT, OLD_WAY_BACK, OLD_ARGUMENTS = (
    old.rehearsal_base,
    old.verify_rehearsal_machine,
    old.preflight,
    old.way_back,
    old.parse_arguments,
)
INSIDE = "/room/tools/scripts/rehearsal_room/inside.py"
GUIDE = "docs/operations/2026-12-29-rehearsal-without-a-copy.md"
ROOM_FILE = "tools/scripts/rehearsal_room/Dockerfile"
# Two servers started four times take about five minutes. Each is given up on
# inside long before this.
ANSWER_LIMIT_SECONDS = 5_400
# As long after a release as the privacy policy allows a copy made by hand.
KEEP_DAYS = 30


class Instead:
    """The receipt with something else in a place or two, for the old functions
    that read it there. Nothing of it is saved."""

    def __init__(self, state, **values):
        self.state, self.values = state, values

    def __getitem__(self, key):
        return self.values[key] if key in self.values else self.state[key]


# ---------------------------------------------------------------- the two images


def digest_in(log_text, tag_ref):
    """What Fly's builder says it pushed under this tag. Without Docker here,
    nothing else on this Mac knows it."""
    found = set(re.findall(r"pushing manifest for " + re.escape(tag_ref) + r"@(sha256:[0-9a-f]{64})", log_text))
    if len(found) != 1:
        raise old.RehearsalError(f"The build's log names {len(found)} digests for {tag_ref}, not one.")
    return found.pop()


def by_digest(digest):
    return f"registry.fly.io/{old.APP}@{digest}"


def build_images(state, options, head):
    """REGISTRY PUSH: the release image, then the room, which holds its files and
    those of the image production runs."""
    if state["rehearsal_machine"] and (state["room_made_from"] or [None])[0] != head:
        raise old.RehearsalError(
            f"Rehearsal {state['label']} has a Machine that holds the room of another commit. For {head[:12]}, start "
            f"a new one with --label <new name>; `{command(state, 'stop')}` stops this one's Machine."
        )
    if not state["release_image_digest_ref"] or state["release_image_source"] != head:
        if state["release_image_source"] == head and state["release_image_pushed_at"] and state["release_image_log"]:
            path = Path(state["release_image_log"])
        else:
            path = new_log(state, "release-image")
            state.update(release_image_log=str(path), release_image_digest_ref=None)
            with open(path, "a") as log:
                old.build_release_image(state, options, head, log=log)
        digest = digest_in(path.read_text(), state["release_image_tag_ref"])
        state.update(release_image_digest_ref=by_digest(digest), release_image_platform="linux/amd64")
    back = settings_of_today(state, head)
    wanted = [head, state["release_image_digest_ref"], state["image_digest_ref"], back]
    if state["room_made_from"] == wanted and state["room_image_digest_ref"]:
        return
    tag = f"room-{head[:12]}-{state['label']}"
    tag_ref = f"registry.fly.io/{old.APP}:{tag}"
    old.confirm(
        f"build the rehearsal room on Fly's remote builder and push it to the app's registry as {tag_ref}, "
        "using `fly deploy --build-only`. It is never deployed. The newest release and the serving Machine's "
        "image are read before and after, and any change stops this loudly.",
        kind="REGISTRY PUSH",
        state=state,
        preapprove=options.preapprove_rehearsal,
        preapprovable=True,
    )
    before = old.require_unchanged_production(state)
    path = new_log(state, "room-image")
    state.update(production_before_build=before, room_image_digest_ref=None, room_image_tag_ref=tag_ref)
    values = {"COMMIT": head, "RELEASE": wanted[1], "TODAY": wanted[2]}
    if back:
        # From the repository, so nothing private; in base64 because it holds quotes.
        settings = json.dumps(old.server_settings(back), sort_keys=True)
        values |= {"SETTINGS_COMMIT": back, "SETTINGS": base64.b64encode(settings.encode()).decode()}
    try:
        with open(path, "a") as log:
            old.run(
                [old.FLY, "deploy", "--config", old.FLY_TOML, "--build-only", "--push", "--remote-only"]
                + ["--dockerfile", ROOM_FILE, "--ignorefile", old.FLY_TOML.replace("fly.toml", "Dockerfile.dockerignore")]
                + [part for name, value in values.items() for part in ("--build-arg", f"{name}={value}")]
                + ["--image-label", tag, "-a", old.APP],
                cwd=old.ROOT,
                timeout=1800,
                echo=False,
                show_stderr=False,
                log=log,
            )
    finally:
        after = old.production_marker(state)
        state.update(production_after_build=after)
        if after != before:
            state.update(build_changed_production=True)
            raise old.RehearsalError(
                "STOP. A DEPLOY MAY HAVE HAPPENED while the rehearsal room was built: "
                f"before {before}, after {after}. Do not run anything else. Check `fly releases -a {old.APP} --image` "
                f"and `fly status -a {old.APP}`, then follow section 7 of the production runbook."
            )
    state.update(room_image_digest_ref=by_digest(digest_in(path.read_text(), tag_ref)), room_made_from=wanted)


def settings_of_today(state, head):
    """For a release that changes only settings, the commit whose settings today's
    server is to start with in the room, because going back puts those back. As
    the old script decides it, which reads the commit from a rehearsal that passed."""
    return old.settings_to_go_back_to(Instead(state, rehearsal_source=head))


def new_log(state, name):
    path = state.directory / f"{name}-{old.next_numbered(state.directory, name)}"
    old.private_file(path, "")
    return path


class EarlyImages(old.EarlyImageBuild):
    """Both images, beside the snapshot and the volume, which need neither."""

    def build(self):
        self.log_path.write_text("The logs are beside this file: release-image-* and room-image-*.\n")
        try:
            build_images(self.state, self.options, self.head)
        except (old.RehearsalError, OSError) as error:
            self.error = error


# -------------------------------------------------------- the volume and the room


def verify_room(state, machines, serving):
    """The old check, but the image it must run is the room's and not the live server's."""
    return OLD_VERIFY(Instead(state, image_digest_ref=state["room_image_digest_ref"]), machines, serving)


def restore(state, options):
    """PRODUCTION MUTATION: a new volume from the snapshot. Its Machine comes
    with the room, in `bootcheck`."""
    state.require("snapshot_id", "image_digest_ref", "serving_machine")
    if state["rehearsal_volume"]:
        print(f"Rehearsal volume {state['rehearsal_volume']} is already there; skipping.")
        return
    name = old.rehearsal_volume_name(state)

    def candidates():
        _, volumes, _, _ = old.read_topology(state)
        found = old.rehearsal_volume_candidates(state, volumes, name)
        if len(found) > 1:
            raise old.RehearsalError(
                f"{len(found)} volumes named {name} came from {state['snapshot_id']}: "
                + ", ".join(volume.get("id") for volume in found)
                + ". Decide which to keep before re-running; nothing was created."
            )
        return found

    found = candidates()
    adopted = bool(found)
    if not found:
        old.confirm(
            f"create a NEW volume {name} from snapshot {state['snapshot_id']} in {old.REGION} (billable; the "
            "canonical volume is not touched). Fly takes no snapshots of it.",
            state=state,
            preapprove=options.preapprove_rehearsal,
            preapprovable=True,
        )
        state.update(volume_create_requested_at=old.now(), rehearsal_volume_name=name)
        try:
            old.run(
                [old.FLY, "volumes", "create", name, "--snapshot-id", state["snapshot_id"], "--region", old.REGION]
                # Or every rehearsal would leave copies of its copy.
                + ["--scheduled-snapshots=false", "-a", old.APP, "--json", "--yes"],
                check=False,
            )
        except old.CommandTimedOut as error:
            print(f"{error} Checking whether the volume exists anyway.")
        found = candidates()
        if not found:
            raise old.RehearsalError("After the create, no matching volume is listed. Re-run the same command.")
    state.update(
        rehearsal_volume=found[0]["id"], rehearsal_volume_name=name, rehearsal_volume_adopted=adopted, restored_at=old.now()
    )
    print(f"\nVolume {found[0]['id']} holds the snapshot. Nothing of it is copied to this Mac.")


def room_machine(state, options):
    """The one Machine on that volume, made or adopted, started and checked."""
    machines, _, serving, _ = old.read_topology(state)
    mounting = old.machines_on(state["rehearsal_volume"], machines)
    if not mounting:
        guest = (serving.get("config") or {}).get("guest") or {}
        # As much as the live server has, and some for the program that compares.
        memory = max(int(guest.get("memory_mb") or 256), 256) + 256
        old.confirm(
            f"start an ISOLATED Machine running only `sleep infinity` from {state['room_image_tag_ref']} with volume "
            f"{state['rehearsal_volume']} at /data: no services, no DNS, restart policy no.",
            state=state,
            preapprove=options.preapprove_rehearsal,
            preapprovable=True,
        )
        state.update(machine_run_requested_at=old.now())
        try:
            old.run(
                [old.FLY, "machine", "run", state["room_image_tag_ref"], "sleep", "infinity", "-a", old.APP]
                + ["-r", old.REGION, "--volume", f"{state['rehearsal_volume']}:/data", "--skip-dns-registration"]
                + ["--restart", "no", "--rootfs-persist", "never", "--vm-cpus", str(guest.get("cpus") or 1)]
                + ["--vm-memory", str(memory), "--detach"],
                check=False,
            )
        except old.CommandTimedOut as error:
            print(f"{error} Checking whether the Machine exists anyway.")
        machines, _, serving, _ = old.read_topology(state)
        mounting = old.machines_on(state["rehearsal_volume"], machines)
    if len(mounting) != 1:
        raise old.RehearsalError(
            f"{len(mounting)} Machines mount {state['rehearsal_volume']}, not one. Re-run the same command: it "
            "adopts exactly one and never starts a second."
        )
    state.update(rehearsal_machine=mounting[0]["id"])
    machine = old.verify_rehearsal_machine(state, machines, serving)
    if old.lifecycle(machine) in ("stopped", "suspended"):
        old.confirm(
            f"start the isolated Machine {machine['id']} again (it runs only sleep; the serving Machine is not touched).",
            state=state,
            preapprove=options.preapprove_rehearsal,
            preapprovable=True,
        )
        old.run([old.FLY, "machine", "start", machine["id"], "-a", old.APP])
    old.wait_for_machine(state, {"started"})
    state.update(stopped_at=None)


# ------------------------------------------------------------------- the answer


def ask_room(state, words, *arguments):
    """One question to the room. Whatever comes back that is not an answer is
    neither shown nor kept, because nobody has looked at what it holds."""
    try:
        result = old.run(
            [old.FLY, "ssh", "console", "-q", "-a", old.APP, "--machine", state["rehearsal_machine"]]
            + ["-C", shlex.join(["python3", INSIDE, *arguments])],
            echo=False,
            show_stderr=False,
            check=False,
            timeout=180,
        )
    except old.CommandTimedOut:
        return None
    if result.returncode:
        return None
    if len(result.stdout) > facts.LARGEST_ANSWER:
        raise old.RehearsalError("The room's answer is far longer than an answer can be. It is not shown and not kept.")
    lines = [line for line in result.stdout.splitlines() if line.startswith("{")]
    try:
        return facts.check(json.loads(lines[-1]), words) if lines else None
    except json.JSONDecodeError:
        return None
    except facts.Refused as error:
        raise old.RehearsalError(f"{error} It is not shown and not kept; do not deploy.") from None


def in_words(answer):
    """What an answer says, for whoever has to find the fault."""
    lines = []

    def tell_boot(who, boot):
        for check, ok in boot.get("checks", {}).items():
            lines.append(f"  {who}: {check:<28} {'pass' if ok else 'FAIL'}")
        if boot.get("exit_code"):
            lines.append(f"  {who}: it ended with {boot['exit_code']}")
        if "exercises" in boot:
            lines.append("  {}: exercises in the database  {} before, {} after".format(who, *boot["exercises"]))
        logs = boot.get("xp_logs", {})
        for key, what in {"not_compared": "accounts whose two XP logs were not compared", "differ": "skills whose two XP logs differ"}.items():
            if logs.get(key):
                named = f": {', '.join(logs['skills'])}" if key == "differ" and logs["skills"] else ""
                lines.append(f"  {who}: {logs[key]} {what}{named}")
        for table in boot.get("changed", []):
            lines.append(f"  {who}: {table['table']}: " + changed_table(table))
        ledger = boot.get("ledger")
        if ledger:
            parts = [f"{key} {', '.join(ledger[key])}" for key in ("missing", "extra") if ledger[key]]
            parts += [f"{ledger['unknown']} migrations nobody knows"] if ledger["unknown"] else []
            parts += ["in another order"] if ledger["order"] else []
            lines.append(f"  {who}: migrations: " + "; ".join(parts))
        for rows in boot.get("orphans", []):
            lines.append(f"  {who}: {rows['rows']} rows of {rows['table']} point at none in {rows['parent']}")
        damaged = boot.get("damaged")
        if damaged:
            named = f", naming {', '.join(damaged['names'])}" if damaged.get("names") else ""
            lines.append(f"  {who}: " + (f"{damaged['lines']} faults in the file{named}" if damaged["readable"] else "the file cannot be read"))
        log = boot.get("log", {})
        bad = not all(boot.get("checks", {"": False}).values())
        for said in log.get("messages", []):
            lines.append(f"  {who}: its log, {said['level']}, {said['times']} times: {said['message']}")
        for level, times in log.get("others", {}).items():
            lines.append(f"  {who}: its log, {level}, {times} lines with details, which stay in the room")
        if "crash" in log:
            lines.append(f"  {who}: IT CRASHED ({log['crash']})")
        if bad:
            for key, what in {"last": "the last it said", "failures": "errors", "sqlite": "SQLite error", "names": "names in the errors"}.items():
                if key in log:
                    found = log[key] if isinstance(log[key], list) else [log[key]]
                    lines.append(f"  {who}: {what}: {', '.join(map(str, found))}")
            for place in log.get("places", []):
                lines.append(f"  {who}: at {place['file']}:{place['line']}")

    copy, room, ledger = answer.get("copy"), answer.get("room"), answer.get("ledger")
    if copy:
        lines.append(f"  the snapshot: {f"{copy['tables']} tables; " if 'tables' in copy else ''}whole: {yes(copy['integrity_ok'])}; every reference met: {yes(copy['foreign_keys_ok'])}")
    for name, ok in (room or {}).items():
        lines.append(f"  the room: {name:<30} {'pass' if ok else 'FAIL'}")
    if ledger and not ledger["agrees"]:
        lines.append("  migrations: the live database and this commit disagree about them")
    elif ledger:
        lines.append(f"  migrations: {ledger['before']} there, to add: {', '.join(ledger['appended']) or 'nothing'}")
    for number, boot in enumerate(answer.get("boots", []), 1):
        tell_boot(f"boot {number}", boot)
    if "boot" in answer.get("way_back", {}):
        tell_boot("today's server", answer["way_back"]["boot"])
    routines = answer.get("routines")
    if routines:
        if "listed" in routines:
            lines.append(
                f"  {routines['listed']} routines and {routines['plans']} saved plans compared; "
                f"{routines['estimates_moved']} estimates moved, which stops nothing"
            )
        lines += [f"  routines: {difference}" for difference in routines["differences"]]
    return lines


def yes(value):
    return "yes" if value else "NO"


def changed_table(table):
    """One table that should have stayed as it was."""
    if "exercises" in table:
        return "; ".join(table["exercises"])
    said = [f"{table['before']} rows before, {table['after']} after"]
    said += [f"{table[key]} {word}" for key, word in {"gone": "gone", "new": "new", "changed": "read differently"}.items() if table.get(key)]
    for column, counts in table.get("columns", {}).items():
        ways = {"emptied": "now empty", "filled": "empty before", "higher": "higher", "lower": "lower"}
        details = [f"{counts[key]} {word}" for key, word in ways.items() if counts[key]]
        said.append(f"{column} in {counts['changed']}" + (f" ({', '.join(details)})" if details else ""))
    if "xp" in table:
        said.append(f"the sum of XP is {table['xp']}")
    if table.get("players"):
        said.append(f"of {table['players']} players, Ollie {'among them' if table['owner'] else 'not among them'}")
    return "; ".join(said)


def bootcheck(state, options):
    """Every check of the old boot check, in the room. This Mac only waits."""
    old.refuse_after_production_change(state)
    if options.skip_bootcheck or options.local_build:
        raise old.RehearsalError("--skip-bootcheck and --local-build belong to tools/scripts/snapshot_rehearsal.py.")
    state.require("rehearsal_volume")
    head, _, _ = old.check_git_tree()
    previous = state["bootcheck"] or {}
    if (
        previous.get("status") == "passed"
        and previous.get("source") == head
        and (not state["compare_routines"] or (previous.get("routines") or {}).get("status") == "passed")
    ):
        print(f"Boot check passed at {previous.get('finished_at')}; skipping.\n{old.way_back(state)}")
        return
    build_images(state, options, head)
    room_machine(state, options)
    words = facts.vocabulary(old.ROOT)
    number = old.next_numbered(state.directory, "answer")
    asked = ["start", "--run", str(number)] + (["--compare-routines"] if state["compare_routines"] else [])
    record = {"status": "running", "attempt": number, "source": head, "image": state["release_image_digest_ref"]}
    state.update(bootcheck=record | {"started_at": old.now()}, rehearsal_passed_attempt=None)
    record = state["bootcheck"]
    deadline, answer, stage, silent = time.monotonic() + ANSWER_LIMIT_SECONDS, None, None, 0
    while answer is None or answer["status"] == "running":
        # Begun before and still at it, it says so and does not begin again.
        latest = ask_room(state, words, *(asked if answer is None else ["answer"]))
        silent = 0 if latest else silent + 1
        if silent > 20 or time.monotonic() > deadline:
            raise old.RehearsalError("The room does not answer. Re-run the same command: it asks again before it begins anew.")
        answer = latest or answer
        if answer and answer.get("stage") != stage:
            stage = answer["stage"] if answer["status"] == "running" else stage
            print(f"  in the room: {answer.get('stage')}", flush=True)
        if answer is None or answer["status"] == "running":
            time.sleep(2 * old.POLL_SECONDS)
    old.private_file(state.directory / f"answer-{number}", json.dumps(answer, indent=2, sort_keys=True) + "\n")
    print("\n" + "\n".join(in_words(answer)))
    if answer["status"] == "broken":
        record.update(status="failed", finished_at=old.now())
        state.update(bootcheck=record)
        raise old.RehearsalError(f"The rehearsal in the room broke off ({answer.get('fault')}); it proves nothing. Do not deploy.")
    made_from = [answer.get("commit"), by_digest(answer.get("release")), by_digest(answer.get("today")), answer.get("settings")]
    if made_from != state["room_made_from"]:
        raise old.RehearsalError("The room rehearsed other images than this release's; do not deploy.")
    state.update(**receipt(state, record, answer, number, head))
    if answer["status"] != "passed":
        raise old.RehearsalError(
            f"The release failed in the room, at: {answer['stage']}; do not deploy. The lines above are all that may "
            f"be shown of it. The logs are on Machine {state['rehearsal_machine']}, in /work, for Ollie's eyes alone, "
            f"until `{command(state, 'stop')}` stops it. How to find a fault without them is in {GUIDE}."
        )
    print(
        f"\nThe release image {state['release_image_digest_ref']} booted twice on a copy of the snapshot and left the "
        f"protected tables unchanged. The data never left Fly.\n{old.way_back(state)}"
    )


def receipt(state, record, answer, number, head):
    """The answer in the words of the old receipt, which `predeploy` and
    `way_back` read."""
    way = answer.get("way_back")
    boot = record | {
        "status": answer["status"],
        "finished_at": old.now(),
        "boots": answer.get("boots", []),
        "workout_xp_finalization_policy": answer.get("policy"),
    }
    if way:
        failed = [check for check, ok in way.get("boot", {}).get("checks", {}).items() if not ok]
        known = ", with these settings" if state["settings_commit"] else ", and which commit its settings are from is not known"
        boot["previous_image"] = {
            "status": way["status"],
            "release_version": state["release_version"],
            "image": state["image_digest_ref"],
            "reason": "production already runs this exact image" + known
            if way["status"] == "same image"
            else f"on the upgraded copy its image fails {', '.join(failed)}",
        }
        if answer.get("settings"):
            # The command to go back names this file, as the old way's does.
            path = state.directory / f"settings-{number}.toml"
            old.private_file(path, old.committed_settings(answer["settings"]))
            boot["previous_image"] |= {"settings_commit": answer["settings"], "settings_file": str(path)}
    if "routines" in answer:
        boot["routines"] = answer["routines"] | {"at": old.now()}
    pending = answer.get("pending", [])
    if pending:
        boot |= {"pending_outcome_count": pending[0], "pending_outcome_count_after_boot": pending[-1]}
    found = {"bootcheck": boot}
    if answer["status"] == "passed":
        _, _, registered = old.check_git_tree()
        found |= {
            "rehearsal_method": "on Fly",
            "rehearsal_passed_attempt": number,
            "rehearsal_exit": 0,
            "rehearsal_source": head,
            "rehearsed_at": old.now(),
            "newest_migration": registered[-1],
            # Only the last of these is ever read.
            "rehearsed_ledger": answer["ledger"]["appended"] or registered[-1:],
            "appended_migrations": answer["ledger"]["appended"],
        }
    return found


def way_back(state):
    """As the old script says it. Only what to do when it was not proven differs,
    because there is no Docker and no copy here to try it again on."""
    boot = state["bootcheck"] or {}
    status = (boot.get("previous_image") or {}).get("status")
    if boot.get("status") == "passed" and status in ("passed", "same image"):
        return OLD_WAY_BACK(state)
    release = f"release v{state['release_version']}"
    snapshot_id = old.snapshot_before_deploy(state)
    if status == "failed":
        reason = boot["previous_image"]["reason"]
        return (
            f"Going back to {release} does NOT WORK on snapshot {state['snapshot_id']}: {reason}. Prefer a forward fix. "
            f"The only way back is snapshot {snapshot_id} (section 7 of the production runbook), and everything "
            "recorded after it would be lost."
        )
    return (
        f"Going back to {release} was NOT TESTED: this release has not passed in the room. Until it has, count only on snapshot "
        f"{snapshot_id}: everything recorded after it would be lost. To test it, run `{command(state, 'bootcheck')}`."
    )


def report(state, options):
    """What was proven, and what is left on Fly."""
    boot = state["bootcheck"] or {}
    print(json.dumps({key: state[key] for key in REPORTED if state[key] is not None}, indent=2, sort_keys=True))
    print(f"\nRehearsal in the room: {(boot.get('status') or 'not yet run').upper()}. Receipt: {state.path}")
    print("Workout XP policy: " + str(boot.get("workout_xp_finalization_policy", "not yet measured")))
    print(
        f"Pending workout outcomes: {boot.get('pending_outcome_count', 'not yet measured')} before, "
        f"{boot.get('pending_outcome_count_after_boot', 'not yet measured')} after"
    )
    if old.time_taken(state):
        print(old.time_taken(state))
    print(old.way_back(state))
    changed = old.production_has_changed(state)
    ready = boot.get("status") == "passed" and not changed
    print("Ready to deploy: " + ("yes, once `predeploy` passes" if ready else "no"))
    if ready:
        print(
            f"Next:\n  {command(state, 'freshsnapshot')}   (unless the snapshot is under 30 minutes old)\n"
            f"  {command(state, 'predeploy')}   (prints the exact deploy command)\n"
            f"  the deploy command, then {command(state, 'predeploy')} again until it passes"
        )
    if state["rehearsal_volume"]:
        made = old.parse_time(state["restored_at"]) or datetime.datetime.now(datetime.timezone.utc)
        until = (made + datetime.timedelta(days=KEEP_DAYS)).astimezone()
        machine = state["rehearsal_machine"]
        print(
            f"\nLEFT ON FLY: volume {state['rehearsal_volume']} holds a whole copy of the live database. It is to go once "
            f"the release has been live for a day, and by {until:%d %B %Y} at the latest. Nothing here deletes it. "
            "Whoever may, runs:\n"
            + (f"  fly machine destroy {machine} -a {old.APP}\n" if machine else "")
            + f"  fly volumes destroy {state['rehearsal_volume']} -a {old.APP}"
        )


REPORTED = (
    "label",
    "inventory_at",
    "release_version",
    "image_digest_ref",
    "snapshot_id",
    "snapshot_created_at",
    "rehearsal_volume",
    "rehearsal_machine",
    "release_image_tag_ref",
    "release_image_digest_ref",
    "room_image_digest_ref",
    "rehearsal_source",
    "appended_migrations",
    "bootcheck",
    "preapproved",
    "predeploy_checks",
)


# -------------------------------------------------------- the old script, exchanged


def base():
    """Beside the old receipts and not among them, or each would resume the other's."""
    return OLD_BASE().with_name("ironroad-rehearsals-on-fly")


def command(state, step, *extra):
    return shlex.join(["python3", "tools/scripts/rehearse_on_fly.py", step, "--label", state["label"], *extra])


def preflight(state, options, docker=True):
    return OLD_PREFLIGHT(state, options, docker=False)


def parse_arguments(argv):
    parser, options = OLD_ARGUMENTS(argv)
    if options.local_build or options.skip_bootcheck or options.build_work_root:
        parser.error("--local-build, --build-work-root and --skip-bootcheck belong to tools/scripts/snapshot_rehearsal.py")
    return parser, options


EXCHANGED = {
    # The five parts that touched the data, Docker or the live server's image.
    "restore": restore,
    "bootcheck": bootcheck,
    "report": report,
    "way_back": way_back,
    "EarlyImageBuild": EarlyImages,
    # And what goes with them.
    "STEPS": ("inventory", "snapshot", "restore", "bootcheck", "stop", "report"),
    "__doc__": __doc__,
    "rehearsal_base": base,
    "rehearsal_volume_name": lambda state: "ironroad_onfly_" + state["label"].replace("-", ""),
    "verify_rehearsal_machine": verify_room,
    "preflight": preflight,
    "command": command,
    "parse_arguments": parse_arguments,
    # Nothing is copied here, so there is nothing to keep from an assistant.
    "refuse_a_copy_to_an_assistant": lambda state: None,
    # Without Docker here, no copy of the image can be found and pushed again.
    "local_copy_of_release_image": lambda state: False,
}
for _name, _part in EXCHANGED.items():
    if not hasattr(old, _name):
        raise SystemExit(f"tools/scripts/snapshot_rehearsal.py no longer has `{_name}`, which this script exchanges.")
    setattr(old, _name, _part)


if __name__ == "__main__":
    sys.exit(old.main(sys.argv[1:]))
