#!/usr/bin/env python3
"""One page of what a release was and what shows that it is right.

It gathers what the two halves of a release left on this Mac: the rehearsal's receipt,
the drill's (tools/scripts/recovery_drill.py) and the TestFlight run's. It adds what the two
commits say of the rules, the content and the drawings, and what a person wrote down
with `record`. What nobody has shown stands in a list of its own.

    python3 tools/scripts/release_evidence.py                     # the release rehearsed last
    python3 tools/scripts/release_evidence.py --label v55 --run <TestFlight run folder>
    python3 tools/scripts/release_evidence.py record alert "The email came 4 minutes after /fail"

It prints Markdown for the release's page in docs/operations. It only reads: nothing is
sent, deployed or changed but the notes that `record` keeps beside the rehearsals.
"""

import argparse
import contextlib
import datetime
import hashlib
import json
import os
from pathlib import Path
import sys

import recovery_drill
import snapshot_rehearsal as rehearsal
from snapshot_rehearsal import RehearsalError

NOTES = "by-hand.json"
RUNS = rehearsal.BUILD_SSD / "MacOffload/Development/Scratch/ironroad/testflight/runs"
# Only a person can show these. With days, one proof does for every release in that time.
BY_HAND = {
    "devices": ("The iPhone and its Watch were updated from the build before: still signed in, and a workout from each is in the Log", None),
    "content": ("New names, pictures and figures were looked at", None),
    "hevy": ("A real workout from Hevy came in and was paid once", None),
    "alert": ("The warning email comes when the server is reported as down", 90),
    "backup": ("A verified copy of the database is kept, encrypted, away from Fly", 90),
    "restore": ("A server was started on Fly on a volume restored from a snapshot", 90),
}
CONTENT = "game/sources/IronroadCore/Content/BuiltInContent.swift"
DRAWINGS = "design/style/approved-visuals.json"


def read(path):
    try:
        return json.loads(Path(path).read_text())
    except (OSError, json.JSONDecodeError):
        return None


def file_at(commit, path):
    """A short fingerprint of a file as it was at a commit."""
    shown = rehearsal.git("show", f"{commit}:{path}", check=False)
    return hashlib.sha256(shown.stdout.encode()).hexdigest()[:12] if shown.returncode == 0 else "not there"


def app_run(server_commit, runs=RUNS):
    """The newest TestFlight run that went out after this server."""
    found = []
    for path in runs.glob("*/upload-state.json"):
        state = read(path) or {}
        if state.get("serverSource") == server_commit and state.get("uploadPerformed"):
            found.append(path.parent)
    return max(found, default=None)


def rows(title, facts):
    return [f"## {title}", "", "| What | Which |", "|---|---|", *(f"| {name} | {answer} |" for name, answer in facts), ""]


def server_facts(state):
    commit = state["release_image_source"]
    settings = rehearsal.server_settings(commit)
    checks = [check for check in state["predeploy_checks"] or [] if check.get("phase") == "after deploy"]
    version = (checks or [{}])[-1].get("release_version")
    brought = state["appended_migrations"] or []
    return [
        ("Server", f"v{version}" if version else "not live yet"),
        ("Commit", f"`{commit}`"),
        ("Image", f"`{state['release_image_digest_ref']}`"),
        ("Live since", state["post_deploy_verified_at"] or "not yet"),
        ("Database", f"`{state['newest_migration']}`, and this release brings {', '.join(f'`{name}`' for name in brought) or 'no migration'}"),
        ("Scoring version set", settings.get("IRONROAD_SCORING_VERSION", "none, so the code's own")),
        ("Parts of Train that are on", settings.get("IRONROAD_TRAIN_PARTS", "none").replace(",", ", ")),
        ("Content and drawings", f"`{file_at(commit, CONTENT)}` and `{file_at(commit, DRAWINGS)}`"),
    ]


def app_facts(run, server_commit):
    receipt, upload = read(run / "receipt.json") or {}, read(run / "upload-state.json") or {}
    commit = upload.get("revision") or receipt.get("revision")
    bundles = (receipt.get("audit") or {}).get("bundles") or []
    changed = rehearsal.git("diff", "--name-only", server_commit, commit, "--", "game/sources", "game/deploy/fly.toml", check=False)
    apart = [line for line in changed.stdout.splitlines() if line] if changed.returncode == 0 else None
    return [
        ("iPhone and Watch", f"{upload.get('version')} ({upload.get('buildNumber')}), "
                             + ("the Watch app is in it" if any(name.endswith(".watch") for name in bundles) else "WITHOUT a Watch app")),
        ("Commit", f"`{commit}`"),
        ("Archive", f"`{upload.get('archiveSHA256')}`"),
        ("At Apple", upload.get("internalBuildState") or upload.get("phase") or "not uploaded"),
        ("Content and drawings", f"`{file_at(commit, CONTENT)}` and `{file_at(commit, DRAWINGS)}`"),
        ("Files apart from the server's", "not known" if apart is None else f"{len(apart)} in `Sources` and `fly.toml`"),
    ]


def shown(state, drill, notes, run, today):
    """What was checked and how it went, and all that has not been shown."""
    good, open_ = [], []

    def say(name, passed, words):
        (good if passed else open_).append((name, words))

    boot = state["bootcheck"] or {}
    say("The upgrade on a copy of the live data", boot.get("status") == "passed", boot.get("status") or "not run")
    back = (boot.get("previous_image") or {}).get("status")
    say("Going back to the server before it", back == "passed", back or "not tried")
    live = bool(state["post_deploy_verified_at"])
    say("The live server after the deploy", live, "the rehearsed image runs, with the rehearsed settings" if live else "not checked")
    say("The build on TestFlight", run is not None, run.name if run else "no run on this Mac went out after this server")
    parts = (drill or {}).get("parts") or {}
    for part in ("cut off", "restore", "upgrade", "sign out"):
        answer = parts.get(part) or {"status": "not tried", "words": "run tools/scripts/recovery_drill.py"}
        say(f"Drill, {part}", answer["status"] in ("passed", "nothing to try"), f"{answer['status']}: {answer['words']}")
    for kind, (what, days) in BY_HAND.items():
        noted = [note for note in notes.get(kind, []) if days or note["label"] == state["label"]]
        last = max(noted, key=lambda note: note["at"], default=None)
        if not last:
            say(what, False, f"nobody has written it down: `record {kind} \"…\"`")
            continue
        age = (today - datetime.date.fromisoformat(last["at"])).days
        say(what, not days or age <= days, f"{last['at']}: {last['note']}" + (f" ({age} days ago, and it is due every {days})" if days and age > days else ""))
    return good, open_


def page(label, run=None, today=None):
    base = rehearsal.rehearsal_base()
    if label not in rehearsal.unfinished_labels(base, verified_too=True):
        raise RehearsalError(f"This Mac has no rehearsal {label}.")
    state = rehearsal.State(label)
    state.require("release_image_source", "newest_migration")
    commit = state["release_image_source"]
    run = run or app_run(commit)
    drill, notes = read(base / label / recovery_drill.RECEIPT), read(base / NOTES) or {}
    good, open_ = shown(state, drill, notes, run, today or datetime.date.today())
    lines = [f"# What release {label} was", "", *rows("The server", server_facts(state))]
    if run:
        lines += rows("The apps", app_facts(run, commit))
    lines += rows("Shown", good)
    lines += rows("Not shown", open_) if open_ else ["Everything on the list has been shown.", ""]
    return "\n".join(lines)


def record(kind, note, label, today=None):
    path = rehearsal.rehearsal_base() / NOTES
    notes = read(path) or {}
    notes.setdefault(kind, []).append({"at": (today or datetime.date.today()).isoformat(), "label": label, "note": note})
    writing = path.with_name(NOTES + ".writing")
    writing.write_text(json.dumps(notes, indent=2) + "\n")
    os.chmod(writing, 0o600)
    os.replace(writing, path)
    print(f"Written down for release {label}: {BY_HAND[kind][0]}. {note}")


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--label", help="which rehearsal; the one used last if left out")
    parser.add_argument("--run", type=Path, help="the TestFlight run's folder; found by itself on the Mac that sent the build")
    commands = parser.add_subparsers(dest="command")
    noting = commands.add_parser("record", help="write down what only a person can show")
    noting.add_argument("kind", choices=BY_HAND, metavar="kind", help="; ".join(f"{kind}: {what}" for kind, (what, _) in BY_HAND.items()))
    noting.add_argument("note", help="what was seen, in a few words, without names or keys")
    options = parser.parse_args(argv)
    known = rehearsal.unfinished_labels(rehearsal.rehearsal_base(), verified_too=True)
    label = options.label or next(iter(known), None)
    try:
        if label not in known:
            raise RehearsalError(f"This Mac has no rehearsal {label or 'at all'}.")
        if options.command == "record":
            record(options.kind, options.note, label)
        else:
            # The commands it runs are named as they go, and are no part of the page.
            with contextlib.redirect_stdout(sys.stderr):
                text = page(label, options.run)
            print(text)
    except RehearsalError as error:
        print(f"STOPPED: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
