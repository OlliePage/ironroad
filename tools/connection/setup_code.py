#!/usr/bin/env python3
"""Build the one thing you paste into Ironroad's Settings.

A setup code carries a server's address and all three of its keys, so
connecting a phone is one paste instead of four. The format is version 1 of
`app/sources/Shared/SetupCode.swift`, and `SetupCodeTests` holds a golden vector
produced by this script, so the two cannot drift apart silently.

Reads the keys from an env-style file (`KEY=value` per line), never from
arguments, so a secret does not end up in a shell history:

    python3 tools/connection/setup_code.py --env .env --url https://ironroad.fly.dev
    python3 tools/connection/setup_code.py --env qa.env --world dev --copy

A setup code is a credential. It belongs on a clipboard for a few seconds,
never in a commit, a screenshot or a message.
"""

from __future__ import annotations

import argparse
import base64
import json
import pathlib
import subprocess
import sys

VERSION = 1
PREFIX = "IRONROAD1."

# The addresses app/sources/Shared/ServerWorld.swift ships. Kept here so --world is
# a word rather than a URL to retype; --url always wins.
WORLDS = {
    "prod": "https://ironroad.fly.dev",
    "dev": "https://ironroad-dev.fly.dev",
}


def read_env(path: pathlib.Path) -> dict[str, str]:
    values: dict[str, str] = {}
    for line in path.read_text().splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        name, _, value = line.partition("=")
        values[name.strip()] = value.strip().strip('"').strip("'")
    return values


def encode(url: str, read_key: str, app_write_key: str, notification_write_key: str, account_tag: str = "") -> str:
    payload: dict[str, object] = {"v": VERSION, "u": url, "r": read_key}
    # Omitted rather than empty, matching the Swift encoder: an absent key and
    # a blank one mean the same thing and the code is shorter for it.
    if app_write_key:
        payload["a"] = app_write_key
    if notification_write_key:
        payload["n"] = notification_write_key
    # Whose keys these are, for one player's own. The shared keys have no tag.
    if account_tag:
        payload["t"] = account_tag
    raw = json.dumps(payload, sort_keys=True, separators=(",", ":")).encode()
    return PREFIX + base64.urlsafe_b64encode(raw).decode().rstrip("=")


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--env", required=True, type=pathlib.Path,
                        help="env-style file holding READ_API_KEY and friends")
    parser.add_argument("--world", choices=sorted(WORLDS),
                        help="which server the keys belong to")
    parser.add_argument("--url", help="the server address, if it is not one of the known worlds")
    parser.add_argument("--copy", action="store_true",
                        help="put the code on the clipboard instead of printing it")
    args = parser.parse_args(argv)

    url = args.url or WORLDS.get(args.world or "")
    if not url:
        parser.error("give --url or --world")
    if not url.lower().startswith("https://"):
        parser.error("the address must be https: the keys travel inside this code")

    if not args.env.exists():
        parser.error(f"no such file: {args.env}")
    values = read_env(args.env)

    read_key = values.get("READ_API_KEY", "")
    if not read_key:
        parser.error(f"{args.env} carries no READ_API_KEY, so nothing could be read")

    code = encode(
        url=url,
        read_key=read_key,
        app_write_key=values.get("APP_WRITE_API_KEY", ""),
        notification_write_key=values.get("NOTIFICATION_WRITE_API_KEY", ""),
    )

    if args.copy:
        subprocess.run(["pbcopy"], input=code.encode(), check=True)
        # Never the code itself: --copy exists so it does not reach a
        # terminal, a scrollback buffer or a screen recording.
        print(f"setup code for {url} is on the clipboard ({len(code)} characters)")
    else:
        print(code)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
