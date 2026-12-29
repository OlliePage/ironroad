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
  sign out   What a restore runs before it lets anyone in. Nobody may be left signed in,
             and the server must still start.

    python3 scripts/recovery_drill.py --label v59              # about five minutes
    python3 scripts/recovery_drill.py --label v59 --clear-up   # when it has been read

It needs Docker and a rehearsal whose boot check has passed. It reads the rehearsal's
folder and writes nothing there: everything of its own is in
.git/ironroad-recovery-drills/<label>/, on the Mac's own disk, because the copies hold
private history. It never calls Fly, holds no key but the rehearsal's made-up ones, and
gives its servers no network. It asks no question. No release waits for it.

The terminal shows counts and the names of tables, never a workout or an XP figure. What
the servers and Docker said is in commands.log, in the drill's folder. --clear-up takes
the copies and containers away and leaves the answers, recovery-drill.json, which
scripts/release_evidence.py reads.
"""

import argparse
from collections import Counter
import contextlib
import json
import os
from pathlib import Path
import re
import shutil
import sys
import time

import snapshot_rehearsal as rehearsal
from snapshot_rehearsal import CRASH, DATABASE, DATABASE_FILES, DOCKER, CommandFailed, CommandTimedOut, RehearsalError

RECEIPT = "recovery-drill.json"
PARTS = ("cut off", "restore", "upgrade", "sign out")
# How often it may try to catch the upgrade half done, and how long it waits for it.
CUTS = 10
LONGEST_WAIT = 60.0
SKILLS = "skills, their XP and levels"
WORKOUTS = "newest workouts and their XP"
FADED = "skills' XP after fading"
# What a player would miss: the page, its list, and what counts of each entry.
KEPT = {
    SKILLS: ("skills", "skills", ("skill", "XP before fading", "peakLevel")),
    WORKOUTS: ("workouts", "workouts", ("id", "totalXP")),
    "things in the bag": ("bag", "stacks", ("itemID", "quantity")),
    "things worn": ("bag", "worn", ("slot", "itemID")),
    "kit won before the bag": ("equipment", "items", ("item.id", "sourceWorkoutID", "isEquipped")),
    "pets": ("pets", "pets", ("skill", "owned", "sourceWorkoutID")),
    "chests": ("drops", "bundles", ("workoutID", "state")),
    "Kinetics": ("skills", "kinetics", ("balance", "remainderUnits", "thousandths")),
    FADED: ("skills", "skills", ("skill", "totalXP")),
}
# The skills last: a server works out what has faded just after it begins to listen.
PAGES = ["workouts", "bag", "equipment", "pets", "drops", "skills"]
# What each check of `boot_on_copy` found when it did not pass.
WRONG = {
    "listened": "it never began to listen",
    "exit_code_0": "it ended with exit code {exit_code}",
    "shut_down_cleanly": "it did not shut down cleanly",
    "integrity_ok": "it left a damaged database",
    "foreign_keys_ok": "it left rows that point at nothing",
    "ledger_matches_rehearsal": "its migrations are not the ones expected",
    "protected_tables_unchanged": "it changed {tables}",
}
# What may be left of anybody's sign-in once everyone is signed out: nothing.
SIGNED_IN = {
    "sign_in": "ended_at IS NULL",
    "access_key": "1",
    "watch_key": "1",
    "account": "apple_subject IS NOT NULL",
    "join_request": "1",
    "hevy_connection": "1",
}


class Crashed(Exception):
    """A server that crashed twice. On this Mac that need not be its own fault."""


class Rehearsal:
    """What a rehearsal wrote down. It is read here and never written."""

    def __init__(self, label):
        self.values = json.loads((rehearsal.rehearsal_base() / label / "state.json").read_text())

    def __getitem__(self, key):
        return self.values.get(key)


def folder(label):
    """Where the drills on a rehearsal are, beside the rehearsals and not among them."""
    return rehearsal.rehearsal_base().parent / "ironroad-recovery-drills" / label


def value(entry, path):
    if path == "XP before fading":
        # To the thousandth: a sum of two that fade against each other can fall on either side of a coarser step.
        return round(entry.get("totalXP", 0) + (entry.get("decayed") or 0), 3)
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
        if name == FADED:
            # XP fades by the minute, and time passes between the snapshot and each start.
            # The fastest halves in 14 days, so a twentieth is more than a day takes.
            now = dict(new)
            gone = sum(abs(now.get(skill, xp) - xp) > max(1, xp / 20) for skill, xp in old)
        else:
            gone = sum((Counter(old) - Counter(new)).values())
        if gone:
            found.append(f"{name}: {gone} of {len(old)} changed or gone")
        elif len(new) > len(old) and name != FADED:
            found.append(f"{name}: {len(new) - len(old)} more than there were")
    return found


def rows(table, change):
    """A changed table in counts. What it holds is never said."""
    if table == rehearsal.EXERCISES:
        return f"{table} ({'; '.join(change)})"
    before, after = (str(fingerprint).split(":")[0] for fingerprint in change)
    return f"{table} ({before} rows, " + ("and not the same ones)" if before == after else f"then {after})")


def faults(result):
    """What was wrong with a server that ran on a copy, in words."""
    tables = ", ".join(rows(table, change) for table, change in result["changed_tables"].items())
    return [
        WRONG[check].format(exit_code=result["exit_code"], tables=tables)
        for check, ok in result["checks"].items()
        if not ok
    ]


class Drill:
    def __init__(self, label):
        self.label, self.state = label, Rehearsal(label)
        boot = self.state["bootcheck"] or {}
        if boot.get("status") != "passed":
            raise RehearsalError(f"The boot check of rehearsal {label} has not passed, so there is nothing to try.")
        self.download = Path(self.state["download_dir"] or "")
        # The settings that this release has on Fly, with made-up keys.
        self.settings = Path(boot["directory"])
        for needed in (self.download / DATABASE, self.settings / "boot.env"):
            if not needed.exists():
                raise RehearsalError(f"{needed} is no longer there. Take a newer rehearsal with --label.")
        self.new, self.old = self.state["release_image_digest_ref"], self.state["image_digest_ref"]
        if self.new == self.old:
            raise RehearsalError("This release runs the image that ran before it, so there is nothing to go back to.")
        self.check_docker()
        self.ledger = self.state["rehearsed_ledger"]
        self.exercises = {self.new: rehearsal.own_exercises(self.state["rehearsal_source"])}
        self.boot = {key: boot[key] for key in ("protected_tables", "fingerprints_before")}
        # Those the way back names: this release's, or today's where only they changed.
        named = (boot.get("previous_image") or {}).get("settings_file")
        self.settings_back = Path(named).parent if named else self.settings
        self.terminal, self.began = sys.stdout, time.monotonic()
        home = folder(label)
        for private in (home.parent, home):
            private.mkdir(mode=0o700, exist_ok=True)
        number = rehearsal.next_numbered(home, "drill")
        self.directory = rehearsal.private_directory(home / f"drill-{number}")
        self.prefix = f"ironroad-drill-{label}-{number}"
        self.log = self.directory / "commands.log"
        rehearsal.private_file(self.log, "")
        self.answers = {
            "number": number,
            "started_at": rehearsal.now(),
            "snapshot_id": self.state["snapshot_id"],
            "new": self.new,
            "old": self.old,
            "parts": {},
        }

    def check_docker(self):
        with open(os.devnull, "w") as nowhere, contextlib.redirect_stdout(nowhere), contextlib.redirect_stderr(nowhere):
            if rehearsal.run([DOCKER, "version", "--format", "{{.Server.Version}}"], check=False, timeout=60).returncode:
                raise RehearsalError(
                    'Docker is not running. Start it as "A release in 20 minutes" in the production runbook says for this Mac.'
                )
            for image, whose in ((self.new, "the new server"), (self.old, "the server before it")):
                if rehearsal.run([DOCKER, "image", "inspect", image], echo=False, check=False).returncode:
                    raise RehearsalError(
                        f"Docker no longer has the image of {whose}, and a drill fetches none, because that takes Fly's "
                        "key. The next rehearsal leaves both here again."
                    )

    def say(self, words):
        print(words, file=self.terminal, flush=True)

    @contextlib.contextmanager
    def aside(self):
        """What the commands print goes into the log: a server's own lines name XP."""
        with self.log.open("a") as log, contextlib.redirect_stdout(log), contextlib.redirect_stderr(log):
            yield

    def take_snapshot(self):
        """The download copied byte for byte, and one whole file made from that. Opening
        a database can write beside it, so the download itself is only ever copied."""
        same = rehearsal.private_directory(self.directory / "download")
        for name in DATABASE_FILES:
            if (self.download / name).exists():
                shutil.copyfile(self.download / name, same / name)
                os.chmod(same / name, 0o600)
        self.original = rehearsal.private_directory(self.directory / "original")
        rehearsal.run([rehearsal.ROOT / "scripts/verify-sqlite-backup.sh", same / DATABASE, self.original / DATABASE])
        # The server that made the snapshot, as it ran: with its own settings, if they are known.
        self.settings_before = self.settings_back
        if self.state["settings_commit"]:
            self.settings_before = rehearsal.private_directory(self.directory / "settings-before")
            rehearsal.boot_environment(
                self.settings_before / "boot.env", self.state["settings_commit"], keys_from=self.settings / "boot.env"
            )

    def copy(self, name, of):
        """A folder of its own with all of another copy in it."""
        data = rehearsal.private_directory(self.directory / name) / "data"
        shutil.copytree(of, data)
        return data

    def start(self, image, name, of, ledger, settings=None):
        """Runs a server on a fresh copy and asks for its pages. What was wrong with it,
        its answers, and the copy as it left it. One that crashes gets a second try: the
        emulator that runs these images here crashes some of them by itself."""
        whose = "new" if image == self.new else "old"
        for called in (name, f"{name}-again"):
            data, began = self.copy(called, of), time.monotonic()
            log = data.parent / f"{called}.log"
            record = self.boot | {"directory": str(settings or self.settings), "routine_questions": PAGES}
            try:
                result = rehearsal.boot_on_copy(
                    image, f"{self.prefix}-{called}", data, log, record, ledger, self.exercises.get(image)
                )
            except CommandFailed as error:
                if not rehearsal.says_damaged(error.result):
                    raise
                return ["the copy cannot be read afterwards"], {}, data
            if "crash" not in result:
                found = faults(result)
                self.say(f"  {called}: the {whose} server ran for {time.monotonic() - began:.0f} s: {', '.join(found) or 'nothing wrong'}")
                answers = log.with_suffix(".answers.json")
                return found, json.loads(answers.read_text()) if answers.exists() else {}, data
            self.say(f"  {called}: the {whose} server crashed")
        raise Crashed(f"the {whose} server crashed twice, and that can be this Mac's emulator (runbook, section 3, \"Signal 4\")")

    # Each part answers with a status and with words for a person.

    def cut_off(self):
        before = len(rehearsal.ledger(self.original / DATABASE))
        due = len(self.ledger) - before
        if due < 1:
            return "nothing to try", "this release brings no migration"
        # `half` is the copy that the last server killed while it ran left behind.
        shortest, longest, wait, half = 0.0, None, 1.0, None
        for number in range(1, CUTS + 1):
            data = self.copy(f"cut-{number}", self.original)
            name = f"{self.prefix}-cut-{number}"
            rehearsal.start_on_copy(self.new, name, data, {"directory": str(self.settings)})
            time.sleep(wait)
            running = rehearsal.run([DOCKER, "inspect", "--format", "{{.State.Running}}", name], echo=False, check=False)
            rehearsal.run([DOCKER, "kill", "--signal", "KILL", name], check=False)
            if running.stdout.strip() != "true":
                self.say(f"  cut-{number}: the new server had ended by itself within {wait:.1f} s")
                continue
            try:
                left = rehearsal.ledger(data / DATABASE)
                sound = rehearsal.sqlite(data / DATABASE, "PRAGMA integrity_check;").strip() == "ok"
            except CommandFailed as error:
                if not rehearsal.says_damaged(error.result):
                    raise
                left, sound = [], False
            if not sound or left != self.ledger[: len(left)] or len(left) < before:
                return "failed", f"killed after {wait:.1f} seconds, it left a copy that is damaged or upgraded out of order"
            half, done = data, len(left) - before
            self.say(f"  cut-{number}: killed after {wait:.1f} s with {done} of {due} migrations done")
            if 0 < done < due:
                break
            if not done and wait >= LONGEST_WAIT:
                return "failed", f"the new server had not begun to upgrade after {wait:.0f} seconds"
            shortest, longest = (shortest, wait) if done else (wait, longest)
            wait = (shortest + longest) / 2 if longest else min(wait * 2, LONGEST_WAIT)
        if half is None:
            raise Crashed("the new server ended by itself at every try, before it could be killed")
        where = f"killed with {done} of {due} migrations done"
        if not 0 < done < due:
            where += f" (in {CUTS} tries it was never caught between two)"
        found, _, _ = self.start(self.new, "finish", half, self.ledger)
        try:
            old, _, _ = self.start(self.old, "half", half, left, self.settings_back)
            old_words = f"The old server does not run on what was half done: {', '.join(old)}." if old else "The old server runs on what was half done too."
        except Crashed as error:
            old_words = f"Whether the old server runs on what was half done is not known: {error}."
        if found:
            return "failed", f"{where}, the new server did not finish: {', '.join(found)}. {old_words}"
        return "passed", f"{where}, the new server finished when it was started again. {old_words}"

    def restore(self):
        found, answers, _ = self.start(
            self.old, "restore", self.original, rehearsal.ledger(self.original / DATABASE), self.settings_before
        )
        shown = kept(answers)
        if found:
            return "failed", f"the server that made the snapshot does not run on it: {', '.join(found)}"
        if not shown[WORKOUTS] or not shown[SKILLS]:
            return "failed", "the server that made the snapshot shows no workouts or no skills on it"
        self.shown = shown
        counts = ", ".join(f"{len(entries)} {name}" for name, entries in shown.items() if entries and name not in ("Kinetics", FADED))
        silent = [name for name, entries in shown.items() if entries is None]
        return "passed", f"the snapshot runs by itself and shows {counts}" + (f". It has no page of {', '.join(silent)}" if silent else "")

    def upgrade(self):
        found, answers, self.upgraded = self.start(self.new, "upgrade", self.original, self.ledger)
        back, answers_back, _ = self.start(self.old, "back", self.upgraded, self.ledger, self.settings_back)
        if found or back:
            wrong = [f"the new server: {fault}" for fault in found] + [f"the old server put back: {fault}" for fault in back]
            return "failed", "; ".join(wrong)
        moved = [f"the new server: {fault}" for fault in differences(self.shown, kept(answers))]
        moved += [f"the old server put back: {fault}" for fault in differences(self.shown, kept(answers_back))]
        if moved:
            return "differs", "; ".join(moved) + ". Look whether this release means to change that"
        return "passed", "the new server, and the old one put back after it, show all that the snapshot showed"

    def sign_out(self):
        for called in ("sign-out", "sign-out-again"):
            data, name = self.copy(called, self.upgraded), f"{self.prefix}-{called}"
            rehearsal.start_on_copy(
                self.new, name, data, {"directory": str(self.settings)},
                "./ironroad-server", "account-sign-out", "--all", "--unlink",
            )
            try:
                code = rehearsal.run([DOCKER, "wait", name], check=False, timeout=120).stdout.strip()
            except CommandTimedOut:
                code = "no answer within two minutes"
            rehearsal.run([DOCKER, "stop", "--time", "1", name], check=False)
            logs = rehearsal.run([DOCKER, "logs", name], echo=False, check=False)
            if not CRASH.search(logs.stdout + logs.stderr):
                break
            self.say(f"  {called}: the command crashed")
        else:
            raise Crashed("account-sign-out crashed twice, and that can be this Mac's emulator (runbook, section 3, \"Signal 4\")")
        if code != "0":
            return "failed", f"account-sign-out ended with {code or 'no answer'}; `docker logs {name}` has its words"
        there = rehearsal.sqlite(data / DATABASE, "SELECT name FROM sqlite_schema WHERE type='table';").split()
        left = {
            table: rehearsal.sqlite(data / DATABASE, f"SELECT COUNT(*) FROM {table} WHERE {which};").strip()
            for table, which in SIGNED_IN.items()
            if table in there
        }
        left = {table: count for table, count in left.items() if count != "0"}
        if left:
            return "failed", "after everyone was signed out there is still " + ", ".join(f"{count} in {table}" for table, count in left.items())
        found, _, _ = self.start(self.new, "signed-out", data, self.ledger)
        if found:
            return "failed", f"after everyone was signed out the server does not run: {', '.join(found)}"
        return "passed", "nobody is left signed in, and the server runs with workouts, XP and events as they were"

    def run(self):
        with self.aside():
            self.take_snapshot()
        for part in PARTS:
            self.say(f"\n== {part} ==")
            if part == "upgrade" and not hasattr(self, "shown"):
                status, words = "not tried", "there is nothing to compare with"
            elif part == "sign out" and not hasattr(self, "upgraded"):
                status, words = "not tried", "there is no upgraded copy"
            else:
                try:
                    with self.aside():
                        status, words = getattr(self, part.replace(" ", "_"))()
                except Crashed as error:
                    status, words = "not known", str(error)
            self.answers["parts"][part] = {"status": status, "words": words}
            self.save()
        self.answers["finished_at"] = rehearsal.now()
        self.save()

    def save(self):
        path = folder(self.label) / RECEIPT
        writing = path.with_name(RECEIPT + ".writing")
        writing.write_text(json.dumps(self.answers, indent=2) + "\n")
        os.chmod(writing, 0o600)
        os.replace(writing, path)


def clear_up(label):
    """Takes away what every drill on this rehearsal left, but for the answers."""
    home = folder(label)
    with open(os.devnull, "w") as nowhere, contextlib.redirect_stdout(nowhere), contextlib.redirect_stderr(nowhere):
        listed = rehearsal.run([DOCKER, "ps", "--all", "--format", "{{.Names}}"], echo=False, check=False)
        if listed.returncode:
            raise RehearsalError("Docker is not running, so its containers cannot be taken away. Nothing was deleted: start it and run this again.")
        # A name goes on with a word. So a drill on 12-27 is not taken for one on 12-27-2.
        ours = re.compile(rf"ironroad-drill-{re.escape(label)}-\d+-[a-z]")
        containers = [name for name in listed.stdout.split() if ours.match(name)]
        if containers:
            rehearsal.run([DOCKER, "rm", "--force", *containers])
    copies = [path for path in home.glob("drill-*") if re.fullmatch(r"drill-\d+", path.name) and path.is_dir() and not path.is_symlink()]
    for path in copies:
        shutil.rmtree(path)
    print(f"Taken away: {len(containers)} containers and {len(copies)} folders of copies.")
    if (home / RECEIPT).exists():
        print(f"Kept: {home / RECEIPT}, which holds counts only.")


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--label", help="which rehearsal to use; the one used last if left out")
    parser.add_argument("--clear-up", action="store_true", help="delete the copies and containers of the drills on --label, and keep the answers")
    options = parser.parse_args(argv)
    if options.clear_up:
        if not options.label or not re.fullmatch(rehearsal.LABEL_PATTERN, options.label):
            parser.error("--clear-up needs the --label of the drill")
        try:
            clear_up(options.label)
        except RehearsalError as error:
            print(f"STOPPED: {error}", file=sys.stderr)
            return 1
        return 0
    known = rehearsal.unfinished_labels(rehearsal.rehearsal_base(), verified_too=True)
    label = options.label or next(iter(known), None)
    if label not in known:
        print(f"This Mac has no rehearsal {label or 'at all'}. It has: {', '.join(known) or 'none'}.", file=sys.stderr)
        return 1
    clear = f"python3 scripts/recovery_drill.py --label {label} --clear-up"
    drill = None
    try:
        drill = Drill(label)
        print(f"Rehearsal {label}, snapshot {drill.answers['snapshot_id']}. Everything happens in {drill.directory}.")
        if not drill.state["post_deploy_verified_at"]:
            print("NOTE: this release is not live yet. A drill beside it slows it down.")
        drill.run()
    except (RehearsalError, OSError) as error:
        print(f"\nSTOPPED: {error}", file=sys.stderr)
        if isinstance(error, CommandFailed) and str(error).startswith(f"`{DOCKER} run"):
            # One line, and Docker's own: a server started with -d says nothing here.
            print("Docker said: " + (error.result.stderr.strip().splitlines() or ["nothing"])[-1], file=sys.stderr)
        if drill:
            print(f"What the commands said is in {drill.log}. To clear up: {clear}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        print(f"\nInterrupted. A server may still be running. To clear up: {clear}", file=sys.stderr)
        return 130
    parts = drill.answers["parts"]
    print()
    for part, answer in parts.items():
        print(f"{part:<9} {answer['status']}: {answer['words']}.")
    good = all(answer["status"] in ("passed", "nothing to try") for answer in parts.values())
    minutes = (time.monotonic() - drill.began) / 60
    print(f"\n{'DRILL PASSED' if good else 'DRILL NOT PASSED'} in {minutes:.1f} minutes. Answers: {folder(label) / RECEIPT}")
    print(f"The copies hold private history. When you have read this: {clear}")
    return 0 if good else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
