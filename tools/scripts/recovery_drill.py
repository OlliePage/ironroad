#!/usr/bin/env python3
"""What a release does when it goes wrong, tried on copies: the drill behind section 7
of docs/operations/production-runbook.md.

The rehearsal shows that a release goes well. This shows the rest, with the two servers
and the copy of the live data that a rehearsal left on this Mac:

  cut off    The new server is killed while it upgrades a copy. Started again, it must
             finish. The old server is tried on what was half done.
  restore    The snapshot by itself, under the server that made it: what there is to go
             back to when the data is bad.
  upgrade    The new server, and then the old one again on the same copy, must show all
             that the snapshot showed: XP, levels, workouts, the bag, what is worn, pets,
             chests and Kinetics.
  sign out   What a restore runs before it lets anyone in. The server must still start.

It needs Docker and a rehearsal whose boot check has passed, and takes about five
minutes. Nothing here reaches the live server, and the servers have no network. If
Docker no longer has an image, it asks before it fetches it from Fly's registry. Nothing
is deleted, and no release waits for it.

    python3 tools/scripts/recovery_drill.py                 # on the rehearsal used last
    python3 tools/scripts/recovery_drill.py --label v55

The answers stay beside the rehearsal's receipt, in recovery-drill.json, which
tools/scripts/release_evidence.py reads. They are counts, and never name a workout.
"""

import argparse
from collections import Counter
import json
import os
from pathlib import Path
import shutil
import sys
import time
from types import SimpleNamespace

import snapshot_rehearsal as rehearsal
from snapshot_rehearsal import DATABASE, DOCKER, CommandFailed, RehearsalError

RECEIPT = "recovery-drill.json"
# How often it may try to catch the upgrade half done.
CUTS = 10
# What a player would miss: the page, its list, and what counts of each entry.
KEPT = {
    "skills, their XP and levels": ("skills", "skills", ("skill", "totalXP", "level")),
    "workouts and their XP": ("workouts", "workouts", ("id", "totalXP")),
    "things in the bag": ("bag", "stacks", ("itemID", "quantity")),
    "things worn": ("bag", "worn", ("slot", "itemID")),
    "kit won before the bag": ("equipment", "items", ("item.id", "sourceWorkoutID", "isEquipped")),
    "pets": ("pets", "pets", ("skill", "owned", "sourceWorkoutID")),
    "chests": ("drops", "bundles", ("workoutID", "state")),
    "Kinetics": ("skills", "kinetics", ("balance", "remainderUnits")),
}
PAGES = sorted({page for page, _, _ in KEPT.values()})


def value(entry, path):
    for key in path.split("."):
        entry = entry.get(key) if isinstance(entry, dict) else None
    return round(entry, 1) if isinstance(entry, float) else entry


def kept(answers):
    """By name, all of it as one list each; None where the server has no such page."""
    found = {}
    for name, (page, key, fields) in KEPT.items():
        status, body = answers.get(page) or (0, None)
        if status != 200 or not isinstance(body, dict):
            found[name] = None
            continue
        entries = body.get(key) or []
        entries = entries if isinstance(entries, list) else [entries]
        found[name] = [tuple(value(entry, field) for field in fields) for entry in entries]
    return found


def differences(before, after):
    """What of `before` is changed, gone or more, as counts."""
    found = []
    for name, old in before.items():
        new = after[name]
        if old is None:
            continue
        if new is None:
            found.append(f"{name}: no answer")
            continue
        gone = sum((Counter(old) - Counter(new)).values())
        if gone:
            found.append(f"{name}: {gone} of {len(old)} changed or gone")
        elif len(new) > len(old):
            found.append(f"{name}: {len(new) - len(old)} more than there were")
    return found


class Drill:
    def __init__(self, state):
        boot = state["bootcheck"] or {}
        if boot.get("status") != "passed":
            raise RehearsalError(f"The boot check of rehearsal {state['label']} has not passed, so there is nothing to try.")
        self.state = state
        self.snapshot = Path(state["download_dir"] or "") / DATABASE
        self.environment = Path(boot["directory"]) / "boot.env"
        for needed in (self.snapshot, self.environment):
            if not needed.exists():
                raise RehearsalError(f"{needed} is no longer there. Take a newer rehearsal with --label.")
        self.new, self.old = state["release_image_digest_ref"], state["image_digest_ref"]
        if self.new == self.old:
            raise RehearsalError("This release runs the image that ran before it, so there is nothing to go back to.")
        self.ledger = state["rehearsed_ledger"]
        self.exercises = {self.new: rehearsal.own_exercises(state["rehearsal_source"])}
        self.boot = {key: boot[key] for key in ("directory", "protected_tables", "fingerprints_before")}
        number = rehearsal.next_numbered(state.directory, "drill")
        self.directory = rehearsal.private_directory(state.directory / f"drill-{number}")
        self.prefix = f"ironroad-drill-{state['label']}-{number}"
        self.answers = {
            "number": number,
            "started_at": rehearsal.now(),
            "snapshot_id": state["snapshot_id"],
            "new": self.new,
            "old": self.old,
            "parts": {},
        }

    def fetch_images(self):
        options = SimpleNamespace(preapprove_rehearsal=False)
        for image, tag, which in (
            (self.new, self.state["release_image_tag_ref"], "the new server's image"),
            (self.old, rehearsal.rehearsal_run_image(self.state), "the image of the server before it"),
        ):
            if rehearsal.run([DOCKER, "image", "inspect", image], echo=False, check=False).returncode == 0:
                continue
            if image not in rehearsal.pull_for_amd64(self.state, options, tag, which):
                raise RehearsalError(f"{tag} no longer names {image}.")

    def copy(self, name, of=None):
        """A folder of its own with the snapshot in it, or with all of another copy."""
        data = rehearsal.private_directory(self.directory / name) / "data"
        if of:
            shutil.copytree(of, data)
        else:
            rehearsal.private_directory(data)
            rehearsal.run([rehearsal.ROOT / "tools/scripts/verify-sqlite-backup.sh", self.snapshot, data / DATABASE])
        return data

    def start(self, image, name, data, ledger):
        """Runs a server on a copy and asks for its pages. What was wrong with it, and its answers."""
        log = data.parent / f"{name}.log"
        record = self.boot | {"routine_questions": PAGES}
        try:
            result = rehearsal.boot_on_copy(image, f"{self.prefix}-{name}", data, log, record, ledger, self.exercises.get(image))
        except CommandFailed as error:
            if not rehearsal.says_damaged(error.result):
                raise
            return ["the copy cannot be read afterwards"], {}
        faults = [check.replace("_", " ") for check, ok in result["checks"].items() if not ok]
        if "crash" in result:
            faults.insert(0, rehearsal.crash_words(result["crash"]))
        answers = log.with_suffix(".answers.json")
        return faults, json.loads(answers.read_text()) if answers.exists() else {}

    # Each part answers with a status and with words for a person.

    def cut_off(self):
        shortest, longest, wait, tries = 0.0, None, 1.0, []
        for number in range(1, CUTS + 1):
            data = self.copy(f"cut-{number}")
            before = len(rehearsal.ledger(data / DATABASE))
            due = len(self.ledger) - before
            if not due:
                return "nothing to try", "this release brings no migration"
            name = f"{self.prefix}-cut-{number}"
            rehearsal.start_on_copy(self.new, name, data, self.boot)
            time.sleep(wait)
            rehearsal.run([DOCKER, "kill", "--signal", "KILL", name], check=False)
            try:
                left = rehearsal.ledger(data / DATABASE)
                sound = rehearsal.sqlite(data / DATABASE, "PRAGMA integrity_check;").strip() == "ok"
            except CommandFailed:
                left, sound = [], False
            done = len(left) - before
            if not sound or left != self.ledger[: len(left)]:
                return "failed", f"killed after {wait:.1f} seconds, it left a copy that is damaged or upgraded out of order"
            tries.append(done)
            if 0 < done < due:
                break
            shortest, longest = (shortest, wait) if done else (wait, longest)
            wait = (shortest + longest) / 2 if longest else wait * 2
        half = self.copy("half", of=data)
        faults, _ = self.start(self.new, "again", data, self.ledger)
        old, _ = self.start(self.old, "half", half, left)
        where = f"killed with {done} of {due} migrations done"
        if not 0 < done < due:
            where += f" (in {len(tries)} tries it was never caught between two)"
        old_words = f"The old server does not run on what was half done: {', '.join(old)}." if old else "The old server runs on what was half done too."
        if faults:
            return "failed", f"{where}, the new server did not finish: {', '.join(faults)}. {old_words}"
        return "passed", f"{where}, the new server finished when it was started again. {old_words}"

    def restore(self):
        data = self.copy("snapshot")
        faults, answers = self.start(self.old, "snapshot", data, rehearsal.ledger(data / DATABASE))
        self.shown = kept(answers)
        if faults:
            return "failed", f"the server that made the snapshot does not run on it: {', '.join(faults)}"
        if not self.shown["workouts and their XP"] or not self.shown["skills, their XP and levels"]:
            return "failed", "the server that made the snapshot shows no workouts or no skills on it"
        counts = ", ".join(f"{len(entries)} {name}" for name, entries in self.shown.items() if entries and name != "Kinetics")
        return "passed", f"the snapshot runs by itself and shows {counts}"

    def upgrade(self):
        data = self.copy("upgrade")
        faults, answers = self.start(self.new, "upgrade", data, self.ledger)
        self.upgraded = data
        back, answers_back = self.start(self.old, "back", self.copy("back", of=data), self.ledger)
        found = [f"the new server: {fault}" for fault in faults + differences(self.shown, kept(answers))]
        found += [f"the old server put back: {fault}" for fault in back + differences(self.shown, kept(answers_back))]
        if found:
            return "differs", "; ".join(found)
        return "passed", "the new server, and the old one put back after it, show all that the snapshot showed"

    def sign_out(self):
        name = f"{self.prefix}-sign-out"
        rehearsal.start_on_copy(
            self.new, name, self.upgraded, self.boot, "./ironroad-server", "account-sign-out", "--all", "--unlink"
        )
        code = rehearsal.run([DOCKER, "wait", name], check=False, timeout=300).stdout.strip()
        if code != "0":
            return "failed", f"account-sign-out ended with {code or 'no answer'}; see `docker logs {name}`"
        faults, _ = self.start(self.new, "signed-out", self.upgraded, self.ledger)
        if faults:
            return "failed", f"after everyone was signed out the server does not run: {', '.join(faults)}"
        return "passed", "everyone was signed out, and the server runs with workouts, XP and events as they were"

    def run(self):
        self.fetch_images()
        for part in ("cut off", "restore", "upgrade", "sign out"):
            print(f"\n== {part} ==", flush=True)
            if part == "upgrade" and self.answers["parts"]["restore"]["status"] != "passed":
                status, words = "not tried", "there is nothing to compare with"
            elif part == "sign out" and not hasattr(self, "upgraded"):
                status, words = "not tried", "there is no upgraded copy"
            else:
                status, words = getattr(self, part.replace(" ", "_"))()
            self.answers["parts"][part] = {"status": status, "words": words}
            self.save()
        self.answers["finished_at"] = rehearsal.now()
        self.save()

    def save(self):
        path = self.state.directory / RECEIPT
        writing = path.with_name(RECEIPT + ".writing")
        writing.write_text(json.dumps(self.answers, indent=2) + "\n")
        os.chmod(writing, 0o600)
        os.replace(writing, path)


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--label", help="which rehearsal to use; the one used last if left out")
    options = parser.parse_args(argv)
    base = rehearsal.rehearsal_base()
    known = rehearsal.unfinished_labels(base, verified_too=True)
    label = options.label or next(iter(known), None)
    if label not in known:
        print(f"This Mac has no rehearsal {label or 'at all'}. It has: {', '.join(known) or 'none'}.", file=sys.stderr)
        return 1
    try:
        drill = Drill(rehearsal.State(label))
        print(f"Rehearsal {label}, snapshot {drill.answers['snapshot_id']}. Everything happens in {drill.directory}.")
        drill.run()
    except RehearsalError as error:
        print(f"\nSTOPPED: {error}", file=sys.stderr)
        return 1
    parts = drill.answers["parts"]
    print()
    for part, answer in parts.items():
        print(f"{part:<9} {answer['status']}: {answer['words']}.")
    print(f"\nThe copies and the containers {drill.prefix}-* are kept. Kept answers: {drill.state.directory / RECEIPT}")
    return 0 if all(answer["status"] in ("passed", "nothing to try") for answer in parts.values()) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
