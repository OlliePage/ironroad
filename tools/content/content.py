#!/usr/bin/env python3
"""Check and publish the diary content file (standard library only).

    content.py check [--movements] [--never-shipped ITEM_ID]
        Builds and runs the Swift `ironroad-content check` executable
        against game/content/ironroad-content.sqlite: it rewrites the compiled
        copy (game/sources/IronroadCore/Content/BuiltInContent.swift) when the
        file changed, and prints either a summary of what changed or the
        problems that need fixing (exit 1). `--movements` also lists which
        Hevy exercise titles each movement currently matches.
        `--never-shipped` lets one item's row or place in the item log go,
        and is only for an item no release has ever had; repeat it for more.
    content.py publish
        Runs `check` first and stops if it fails. Then asks which server to
        publish to, uploads the checked list, and prints the server's
        receipt or its problems.

Never takes a URL or a publishing key as a command-line argument - both are
asked for interactively, so neither one is ever pasted into a shell command
or left sitting in shell history.
"""

from __future__ import annotations

import argparse
import getpass
import json
import os
import plistlib
import re
import shutil
import ssl
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools" / "scripts"))
from approved_ssd import approved_volume  # noqa: E402

SSD_VOLUME, SSD_UUID = approved_volume()
SSD_ROOT = SSD_VOLUME / "MacOffload"
# A fresh content-tool build previously used about 1 GiB; reserve capacity
# for dependencies, caches and concurrent workers before starting Swift.
MINIMUM_FREE = 5 * 1024**3
DEVELOPER_DIR = Path("/Applications/Xcode.app/Contents/Developer")
QA_CERTIFICATE = ROOT / "qa" / "certs" / "localhost.crt"

TEST_SERVER_DEFAULT = "https://localhost:8443"
LIVE_SERVER_DEFAULT = "https://ironroad.fly.dev"


# --- scratch path -----------------------------------------------------


def _ssd_mounted() -> bool:
    return SSD_VOLUME.is_mount()


def scratch_choice(env: dict | None = None) -> tuple[Path, str]:
    """Verify the default SSD, or an explicit machine-authorised absolute path.

    The laptop exception requires IRONROAD_CONTENT_SCRATCH. Missing SSDs never
    select repository/internal storage automatically. An override naming the
    approved volume still verifies that volume before any directories exist.
    """
    env = os.environ if env is None else env
    override = env.get("IRONROAD_CONTENT_SCRATCH")
    if override is not None:
        if not override or not Path(override).is_absolute():
            raise ValueError("IRONROAD_CONTENT_SCRATCH must be an absolute path")
        requested = Path(override)
        source = "IRONROAD_CONTENT_SCRATCH"
    else:
        requested = SSD_ROOT / "Development/Scratch/ironroad/content-tool"
        source = "the external SSD"
    destination = requested.resolve()
    if override is None or requested.is_relative_to(SSD_VOLUME) or destination.is_relative_to(SSD_VOLUME):
        if not _ssd_mounted():
            raise ValueError(f"Approved SSD is not mounted at {SSD_VOLUME}; no internal fallback")
        try:
            info = plistlib.loads(subprocess.check_output(
                ["diskutil", "info", "-plist", str(SSD_VOLUME)], stderr=subprocess.PIPE, timeout=15))
        except (OSError, ValueError, subprocess.SubprocessError) as error:
            raise ValueError("Could not verify approved SSD identity; no internal fallback") from error
        if (not isinstance(info, dict) or info.get("VolumeUUID") != SSD_UUID or info.get("MountPoint") != str(SSD_VOLUME)
                or not info.get("Writable")):
            raise ValueError("Approved SSD identity or write permission differs; no internal fallback")
        if not destination.is_relative_to(SSD_VOLUME.resolve()):
            raise ValueError("Content scratch resolves outside approved SSD; no internal fallback")
    for name in ("package-cache", "module-cache", "tmp"):
        if not (destination / name).resolve().is_relative_to(destination):
            raise ValueError(f"Content {name} resolves outside verified scratch: {destination}")
    ancestor = destination
    while not ancestor.exists():
        ancestor = ancestor.parent
    if not ancestor.is_dir() or not os.access(ancestor, os.W_OK | os.X_OK):
        raise ValueError(f"Content scratch is not writable: {destination}")
    if shutil.disk_usage(ancestor).free < MINIMUM_FREE:
        raise ValueError(f"Content scratch needs at least {MINIMUM_FREE} free bytes: {destination}")
    return destination, source


def swift_env(scratch: Path) -> dict:
    env = os.environ.copy()
    if DEVELOPER_DIR.exists():
        env["DEVELOPER_DIR"] = str(DEVELOPER_DIR)
    temporary = scratch / "tmp"
    temporary.mkdir(parents=True, exist_ok=True)
    env["TMPDIR"] = str(temporary)
    env["CLANG_MODULE_CACHE_PATH"] = str(scratch / "module-cache")
    env["SWIFTPM_MODULECACHE_OVERRIDE"] = str(scratch / "module-cache")
    return env


def swift_command(scratch: Path, action: str) -> list[str]:
    return ["swift", "run", "--package-path", str(ROOT / "game"), "--scratch-path", str(scratch),
            "--cache-path", str(scratch / "package-cache"),
            "ironroad-content", action]


def print_command(command: list[str]) -> None:
    print("$ " + " ".join(command))


# --- check --------------------------------------------------------------


def cmd_check(show_movements: bool, never_shipped: tuple[str, ...] | list[str] = ()) -> int:
    try:
        scratch, source = scratch_choice()
    except (OSError, ValueError) as error:
        print(f"Storage refused: {error}", file=sys.stderr)
        return 1
    print(f"Scratch path: {scratch} ({source})")
    command = swift_command(scratch, "check")
    if show_movements:
        command.append("--movements")
    for item_id in never_shipped:
        command += ["--never-shipped", item_id]
    print_command(command)
    try:
        result = subprocess.run(command, cwd=str(ROOT), env=swift_env(scratch))
    except OSError as error:
        print(f"Could not run {command[0]}: {error}", file=sys.stderr)
        return 1
    return result.returncode


def run_export_json() -> tuple[str, int]:
    """Runs `ironroad-content export-json` and captures only its standard
    output (the compact JSON document); standard error is left to flow
    straight to the terminal, exactly as `check`'s is, so any problem the
    checker reports is visible immediately."""
    try:
        scratch, source = scratch_choice()
    except (OSError, ValueError) as error:
        print(f"Storage refused: {error}", file=sys.stderr)
        return "", 1
    print(f"Scratch path: {scratch} ({source})")
    command = swift_command(scratch, "export-json")
    print_command(command)
    try:
        result = subprocess.run(
            command, cwd=str(ROOT), env=swift_env(scratch), stdout=subprocess.PIPE, text=True
        )
    except OSError as error:
        print(f"Could not run {command[0]}: {error}", file=sys.stderr)
        return "", 1
    return result.stdout, result.returncode


# --- publish --------------------------------------------------------------


def clean(value: str) -> str:
    """Trims whitespace and drops a backslash that only escapes a URL- or
    shell-fragile character (`?`, `&`, `=`, a space). A pasted address or
    key can carry these from wherever it was copied, even though input()
    itself never needed them - the same stray-escape problem the CLAUDE.md
    storage/paste rules describe for command-line arguments, just arriving
    through a prompt instead. Deliberately narrow: it never strips a
    backslash next to any other character, so a genuine key generated with
    an unusual symbol set is not silently mangled."""
    value = value.strip()
    return re.sub(r"\\([?&=\s])", r"\1", value)


def ask_server_choice() -> str:
    while True:
        raw = input("Publish to (1) the test server or (2) the live server? ").strip()
        if raw in ("1", "2"):
            return raw
        print("Type 1 or 2.")


def ask_address(default: str) -> str:
    raw = input(f"Server address [{default}]: ")
    value = clean(raw)
    return value or default


def address_scheme_problem(address: str) -> str | None:
    """None when the address is acceptable; otherwise the reason it is
    refused. Only `https://` is accepted, except `http://` to localhost or
    127.0.0.1 for the QA rig (PR #125 review, finding 15): any other
    `http://` address would send CONTENT_PUBLISH_API_KEY in the clear
    before a server-side redirect ever ran, and a typo (dropping the "s")
    is an easy way to end up there."""
    parsed = urllib.parse.urlparse(address)
    if parsed.scheme == "https":
        return None
    if parsed.scheme == "http" and parsed.hostname in ("localhost", "127.0.0.1", "::1"):
        return None
    return (
        f"Refusing to publish to {address!r}: only an https:// address is accepted "
        "(http is allowed only to localhost, for the QA rig)."
    )


def ssl_context_for(is_live: bool) -> ssl.SSLContext | None:
    """The live server has a normal publicly trusted certificate (Fly
    terminates TLS with one), so the system default trust store is enough.
    The test server's certificate is self-signed for localhost, so its
    root must be trusted explicitly; when it is missing this says exactly
    where it looked and refuses, rather than falling back to an
    unverified connection."""
    if is_live:
        return ssl.create_default_context()
    if not QA_CERTIFICATE.exists():
        print(
            f"Could not find the test server's certificate at {QA_CERTIFICATE}.",
            file=sys.stderr,
        )
        print(
            "Start the QA server first so it writes one (see docs/operations/qa-rig.md), "
            "or publish to the live server instead.",
            file=sys.stderr,
        )
        return None
    return ssl.create_default_context(cafile=str(QA_CERTIFICATE))


def format_receipt(payload: dict) -> str:
    version = payload.get("version")
    diaries = payload.get("diaries")
    tasks = payload.get("tasks")
    added = payload.get("added") or []
    changed = payload.get("changed") or []
    removed = payload.get("removed") or []
    if not (added or changed or removed):
        return (
            f"Published version {version}: no changes from what was already live "
            f"({diaries} diaries, {tasks} tasks)."
        )
    bits = []
    if added:
        bits.append(f"{len(added)} tasks added ({', '.join(added)})")
    if changed:
        bits.append(f"{len(changed)} changed ({', '.join(changed)})")
    if removed:
        bits.append(f"{len(removed)} removed ({', '.join(removed)})")
    return (
        f"Published version {version}: "
        + "; ".join(bits)
        + f". Now live: {diaries} diaries, {tasks} tasks."
    )


def explain_error(status: int, payload: dict | None) -> str:
    """One plain sentence per documented `POST /content` failure, so Ollie
    never has to decode a status code or an error `code` string himself."""
    error = (payload or {}).get("error") or {}
    code = error.get("code", "")
    message = error.get("message", "")
    if status == 401:
        return "The server refused the publishing key."
    if status == 413:
        return (
            "The content file is too large to publish (the server accepts up to 1 MiB)."
        )
    if code == "content_publishing_unavailable":
        return (
            "Publishing is not switched on for that server: CONTENT_PUBLISH_API_KEY "
            "has not been set there yet."
        )
    if code == "content_invalid":
        problems = error.get("problems") or []
        lines = "\n".join(f"  - {p}" for p in problems)
        return "The content has problems:\n" + lines
    if code == "invalid_request":
        return "The server did not recognise the upload as a content document."
    return f"The server refused the publish (HTTP {status}): {message or code or 'no further detail.'}"


def publish_document(address: str, key: str, body: str, context: ssl.SSLContext) -> int:
    url = address.rstrip("/") + "/content"
    print(f"POST {url}")
    request = urllib.request.Request(
        url,
        data=body.encode("utf-8"),
        method="POST",
        headers={"Authorization": key, "Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(request, context=context, timeout=30) as response:
            payload = json.loads(response.read().decode("utf-8"))
    except urllib.error.HTTPError as error:
        try:
            payload = json.loads(error.read().decode("utf-8"))
        except (ValueError, UnicodeDecodeError):
            payload = None
        print(explain_error(error.code, payload), file=sys.stderr)
        return 1
    except urllib.error.URLError as error:
        print(f"Could not reach {url}: {error.reason}", file=sys.stderr)
        return 1
    print(format_receipt(payload))
    print(
        "After a first publish, deploying a build does not change the live list; "
        "publish again to change it."
    )
    return 0


def cmd_publish() -> int:
    exit_code = cmd_check(show_movements=False)
    if exit_code != 0:
        return exit_code

    choice = ask_server_choice()
    is_live = choice == "2"
    address = ask_address(LIVE_SERVER_DEFAULT if is_live else TEST_SERVER_DEFAULT)
    scheme_problem = address_scheme_problem(address)
    if scheme_problem:
        print(scheme_problem, file=sys.stderr)
        return 1

    context = ssl_context_for(is_live)
    if context is None:
        return 1

    key = os.environ.get("CONTENT_PUBLISH_API_KEY")
    if key:
        key = clean(key)
        print("Using CONTENT_PUBLISH_API_KEY from the environment.")
    else:
        key = clean(getpass.getpass("CONTENT_PUBLISH_API_KEY (input hidden): "))
    if not key:
        print("No publishing key given; nothing published.", file=sys.stderr)
        return 1

    if is_live:
        confirmation = input(
            "Type PUBLISH to publish to the live server, or anything else to cancel: "
        )
        if confirmation.strip() != "PUBLISH":
            print("Not confirmed; nothing published.")
            return 1

    body, returncode = run_export_json()
    if returncode != 0:
        print("export-json failed; nothing published.", file=sys.stderr)
        return returncode

    return publish_document(address, key, body, context)


# --- entry point ------------------------------------------------------


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="content.py",
        description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    subparsers = parser.add_subparsers(dest="command", required=True)
    check_parser = subparsers.add_parser(
        "check", help="validate the content file and rewrite the compiled copy"
    )
    check_parser.add_argument(
        "--movements",
        action="store_true",
        help="also list which Hevy titles each movement matches",
    )
    check_parser.add_argument(
        "--never-shipped",
        action="append",
        default=[],
        metavar="ITEM_ID",
        help="let this item's row or place in the item log go; only for an item no release has ever had",
    )
    subparsers.add_parser("publish", help="check, then upload the list to a server")
    return parser


def main(argv: list[str]) -> int:
    args = build_parser().parse_args(argv)
    try:
        if args.command == "check":
            return cmd_check(args.movements, args.never_shipped)
        if args.command == "publish":
            return cmd_publish()
    except (EOFError, KeyboardInterrupt):
        print("\nCancelled; nothing published.", file=sys.stderr)
        return 1
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
