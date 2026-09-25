#!/usr/bin/env python3
"""Read-only probe for "Training history couldn't be updated" on a skill page.

The iPhone shows that one sentence for every failure of
GET /skills/{skill}/ledger, so the screen cannot say whether the server
refused, the reply failed to decode, or the request never arrived. This
probe asks the live server the same question the app asks, checks each reply
against the shape the app's decoder demands, and prints the server's own log
lines for the ledger route.

Nothing is written anywhere. The read key is prompted without echo, sent on
stdin to nobody but the server, and never printed.

    python3 tools/qa/skill_ledger_probe.py            # everything
    python3 tools/qa/skill_ledger_probe.py fly        # release + logs only
    python3 tools/qa/skill_ledger_probe.py http       # server replies only
"""

import argparse
import datetime as dt
import getpass
import json
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.request

APP = "ironroad"
DEFAULT_URL = "https://ironroad.fly.dev"
# Swift's default JSONDecoder reads a Date as seconds since 2001-01-01.
SWIFT_REFERENCE = dt.datetime(2001, 1, 1, tzinfo=dt.timezone.utc)


def run(command):
    print("$ " + " ".join(command), flush=True)
    result = subprocess.run(command, capture_output=True, text=True)
    if result.returncode != 0:
        print(f"  exit {result.returncode}: {result.stderr.strip()}")
    return result.stdout


def fly_binary():
    return shutil.which("fly") or shutil.which("flyctl")


def fly_release():
    fly = fly_binary()
    if not fly:
        print("fly is not installed on this Mac; skipping the release check.")
        return
    print("\n".join(run([fly, "releases", "-a", APP, "--image"]).splitlines()[:6]))
    print(run([fly, "status", "-a", APP]))


def fly_ledger_logs():
    fly = fly_binary()
    if not fly:
        return
    lines = run([fly, "logs", "-a", APP, "--no-tail"]).splitlines()
    hits = [line for line in lines if "skill ledger" in line.lower()]
    print(f"{len(hits)} ledger error line(s) in the recent log buffer:")
    for line in hits[-20:]:
        print("  " + line)


def get(url, key, extra_headers=None):
    """Returns (status, body, seconds); status is None when nothing came back."""
    started = time.monotonic()
    status, body = _get(url, key, extra_headers)
    return status, body, time.monotonic() - started


def _get(url, key, extra_headers=None):
    request = urllib.request.Request(
        url,
        headers={
            "Authorization": key,
            "Accept": "application/json",
            **(extra_headers or {}),
        },
    )
    try:
        # Longer than the app's 15-second limit, so a slow reply is measured
        # rather than mistaken for no reply.
        with urllib.request.urlopen(request, timeout=60) as response:
            return response.status, response.read()
    except urllib.error.HTTPError as error:
        return error.code, error.read()
    except (urllib.error.URLError, TimeoutError) as error:
        return None, str(error).encode()


def is_int(value):
    return isinstance(value, int) and not isinstance(value, bool)


def is_number(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool)


ENTRY_FIELDS = {
    "id": lambda v: isinstance(v, str),
    "workoutID": lambda v: isinstance(v, str),
    "workoutTitle": lambda v: isinstance(v, str),
    "occurredAt": is_number,
    "exerciseIndex": lambda v: v is None or is_int(v),
    "exerciseTitle": lambda v: v is None or isinstance(v, str),
    "exerciseTemplateID": lambda v: v is None or isinstance(v, str),
    "setCount": is_int,
    "xp": is_number,
    "kind": lambda v: isinstance(v, str),
    "detailsAvailable": lambda v: isinstance(v, bool),
}
OPTIONAL_ENTRY_FIELDS = {"exerciseIndex", "exerciseTitle", "exerciseTemplateID"}
EFFECT_FIELDS = ("id", "title", "detail", "sourceKind", "effectKind")


def decode_problems(payload, skill):
    """Every reason the app's `SkillLedgerPayload` decode would throw."""
    problems = []
    if not isinstance(payload, dict):
        return ["top level is not an object"]
    for field, check in (
        ("skill", lambda v: v == skill),
        ("displayName", lambda v: isinstance(v, str)),
        ("hasMore", lambda v: isinstance(v, bool)),
        ("activeEffects", lambda v: isinstance(v, list)),
        ("entries", lambda v: isinstance(v, list)),
    ):
        if field not in payload or not check(payload[field]):
            problems.append(
                f"top-level {field!r} missing or wrong: {payload.get(field)!r}"
            )
    for index, effect in enumerate(payload.get("activeEffects") or []):
        for field in EFFECT_FIELDS:
            if not isinstance(effect.get(field), str):
                problems.append(
                    f"activeEffects[{index}].{field} missing or not a string"
                )
        if effect.get("expiresAt") is not None and not is_number(effect["expiresAt"]):
            problems.append(f"activeEffects[{index}].expiresAt is not a number")
    for index, entry in enumerate(payload.get("entries") or []):
        for field, check in ENTRY_FIELDS.items():
            if field not in entry:
                if field not in OPTIONAL_ENTRY_FIELDS:
                    problems.append(
                        f"entries[{index}] ({entry.get('id')}) lacks {field}"
                    )
            elif not check(entry[field]):
                problems.append(
                    f"entries[{index}] ({entry.get('id')}).{field} = {entry[field]!r}"
                )
    return problems


def describe(entry):
    when = SWIFT_REFERENCE + dt.timedelta(seconds=entry["occurredAt"])
    label = entry.get("exerciseTitle") or entry["workoutTitle"]
    return (
        f"{when:%a %d %b %H:%M} UTC  {entry['kind']:<8} {entry['xp']:>10.1f}  {label}"
    )


def probe_skill(base, key, skill, verbose):
    url = f"{base}/skills/{skill}/ledger?limit=100"
    outcomes = {}
    for label, headers in (
        ("with decay rows", {"X-Ironroad-Decay-Ledger": "1"}),
        ("without", None),
    ):
        status, body, seconds = get(url, key, headers)
        timing = f"{seconds:.1f}s" + ("  SLOWER THAN THE APP'S 15s LIMIT" if seconds >= 15 else "")
        if status is None:
            outcomes[label] = f"network failure after {timing}: {body.decode(errors='replace')}"
            continue
        if status != 200:
            outcomes[label] = f"HTTP {status} ({len(body)} byte body) in {timing}"
            continue
        try:
            payload = json.loads(body)
        except ValueError as error:
            outcomes[label] = f"HTTP 200 but not JSON: {error}"
            continue
        problems = decode_problems(payload, skill)
        if problems:
            outcomes[label] = (
                "HTTP 200 but the app cannot decode it:\n    "
                + "\n    ".join(problems[:10])
            )
            continue
        entries = payload["entries"]
        outcomes[label] = (
            f"HTTP 200, decodes, {len(entries)} rows, hasMore={payload['hasMore']}"
        )
        if verbose and label == "with decay rows":
            for entry in entries[:8]:
                outcomes[label] += "\n    " + describe(entry)
    return outcomes


def http_probe(skills):
    base = (
        input(f"Server URL [{DEFAULT_URL}]: ").strip().replace("\\", "") or DEFAULT_URL
    )
    base = base.rstrip("/")
    key = getpass.getpass("READ_API_KEY (not echoed): ").strip()
    if not key:
        sys.exit("No read key entered.")
    status, _, seconds = get(f"{base}/health", key)
    print(f"GET /health -> {status} in {seconds:.1f}s")
    status, body, seconds = get(f"{base}/skills", key)
    print(f"GET /skills -> {status} in {seconds:.1f}s")
    if status == 401:
        sys.exit("The read key was refused; stopping.")
    if not skills:
        try:
            skills = [row["skill"] for row in json.loads(body)["skills"]]
        except (ValueError, KeyError, TypeError):
            skills = ["biceps"]
    for skill in skills:
        for label, outcome in probe_skill(
            base, key, skill, verbose=skill == "biceps"
        ).items():
            print(f"{skill:<14} {label:<16} {outcome}")


def main():
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument(
        "step", nargs="?", default="all", choices=("all", "fly", "http")
    )
    parser.add_argument(
        "--skill", action="append", help="probe only this skill (repeatable)"
    )
    args = parser.parse_args()
    if args.step in ("all", "fly"):
        fly_release()
    if args.step in ("all", "http"):
        http_probe(args.skill or [])
    if args.step in ("all", "fly"):
        fly_ledger_logs()


if __name__ == "__main__":
    main()
