#!/usr/bin/env python3
"""List the exercises already logged on Ironroad, for generating their pictures.

Read-only. Asks for the server's read key without echoing it, calls
GET /collection-log once, and writes only the logged exercises (title, Hevy
muscle group, sessions) to a JSON file on the external SSD. The key is never
written anywhere or printed.

    python3 tools/art/logged_exercises.py            # production
    python3 tools/art/logged_exercises.py --world dev
"""

import argparse
import base64
import binascii
import getpass
import json
import pathlib
import sys
import urllib.error
import urllib.request

SETUP_PREFIX = "IRONROAD1."
WORLDS = {"prod": "https://ironroad.fly.dev", "dev": "https://ironroad-dev.fly.dev"}
SSD = pathlib.Path("/Volumes/2TB_SSD_Storage")
OUT = SSD / "MacOffload/Development/Scratch/ironroad/movement-art/logged-exercises.json"


def main() -> int:
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("--world", choices=sorted(WORLDS), default="prod")
    args = parser.parse_args()

    if not SSD.is_dir():
        print(
            f"The external SSD is not mounted at {SSD}; nothing written.",
            file=sys.stderr,
        )
        return 2

    base = WORLDS[args.world]
    entered = (
        getpass.getpass(
            f"Read key or IRONROAD1. setup code for {args.world} (input hidden): "
        )
        .strip()
        .strip("\\")
    )
    if not entered:
        print("No key entered; nothing fetched.", file=sys.stderr)
        return 2
    key = entered
    # The phone's setup code bundles the server address and all three keys
    # (tools/connection/setup_code.py); accept it so either can be pasted.
    if entered.startswith(SETUP_PREFIX):
        body = entered[len(SETUP_PREFIX) :]
        try:
            code = json.loads(base64.urlsafe_b64decode(body + "=" * (-len(body) % 4)))
        except (ValueError, binascii.Error):
            print(
                "That looks like a setup code but could not be decoded; was it copied whole?",
                file=sys.stderr,
            )
            return 2
        key, base = code.get("r", ""), code.get("u", base).rstrip("/")
        print(f"Setup code read: server {base}, read key of {len(key)} characters.")
    else:
        print(f"Key read: {len(key)} characters.")
    url = base + "/collection-log"

    print(f"GET {url}")
    request = urllib.request.Request(
        url, headers={"Authorization": key, "Accept": "application/json"}
    )
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            payload = json.load(response)
    except urllib.error.HTTPError as error:
        print(
            f"The server answered {error.code} {error.reason}. A 401 means the key was not accepted.",
            file=sys.stderr,
        )
        return 1
    except urllib.error.URLError as error:
        print(f"Could not reach the server: {error.reason}", file=sys.stderr)
        return 1

    logged = sorted(
        (
            {
                "title": entry["title"],
                "muscleGroup": entry["muscleGroup"],
                "sessions": entry["sessions"],
                "skillGroup": group["key"],
            }
            for group in payload.get("groups", [])
            for entry in group.get("entries", [])
            if entry.get("sessions", 0) > 0
        ),
        key=lambda e: (-e["sessions"], e["title"]),
    )
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(
        json.dumps({"world": args.world, "exercises": logged}, indent=2) + "\n"
    )

    print(f"\n{len(logged)} exercises logged on {args.world}:")
    for e in logged:
        print(f"  {e['sessions']:>4}  {e['title']}  ({e['muscleGroup']})")
    print(f"\nWritten to {OUT}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
