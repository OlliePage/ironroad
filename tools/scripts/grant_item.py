#!/usr/bin/env python3
"""Put any item straight into a player's bag on the live Ironroad server.

A developer tool for testing lamps, caskets, stacking and newly drawn item
art. It calls the server binary's own operator subcommands over
`fly ssh console`, because the Fly machine has no sqlite3 and only the server
binary may touch the database:

    python3 tools/scripts/grant_item.py           # asks what to do
    python3 tools/scripts/grant_item.py users     # read-only: the account ids
    python3 tools/scripts/grant_item.py items     # read-only: the item ids
    python3 tools/scripts/grant_item.py grant     # asks, shows the command, confirms

Every value is asked for with a prompt, never taken as an argument. Every
command is printed before it runs, and a grant asks for a typed "yes" first.
Repeating a grant adds the item again (that is how stacking is tested); every
grant is recorded on the server in `operator_item_grant`.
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

APP = "ironroad"
FLY = os.environ.get("IRONROAD_FLY", "fly")
SERVER = "/app/ironroad-server"
# The server runs as 10001:10001; an ssh session is root. Running as the
# server's own user keeps any file SQLite creates on the volume writable by it.
AS_SERVER_USER = ["setpriv", "--reuid=10001", "--regid=10001", "--clear-groups"]
LAST_GRANT = Path.home() / ".config" / "ironroad" / "last-grant.json"

USER_PATTERN = re.compile(r"^[A-Za-z0-9_-]{1,64}$")
ITEM_PATTERN = re.compile(r"^[a-z0-9_]{1,64}$")
OPERATION_PATTERN = re.compile(r"^[A-Za-z0-9._-]{1,128}$")


def ask(prompt: str, default: str | None = None) -> str:
    suffix = f" [{default}]" if default else ""
    value = input(f"{prompt}{suffix}: ").strip().replace("\\", "")
    return value or (default or "")


def run_server(*arguments: str) -> subprocess.CompletedProcess:
    remote = shlex.join([*AS_SERVER_USER, SERVER, *arguments])
    command = [FLY, "ssh", "console", "-a", APP, "-C", remote]
    print("$ " + shlex.join(command), flush=True)
    result = subprocess.run(command, capture_output=True, text=True)
    lines = [
        line
        for line in result.stdout.splitlines()
        if not line.startswith("Connecting to ")
    ]
    if lines:
        print("\n".join(lines))
    if result.stderr.strip():
        print(result.stderr.strip(), file=sys.stderr)
    return result


def users() -> int:
    return run_server("list-users").returncode


def items() -> int:
    text = ask("Filter (blank for every item)")
    if text and not re.fullmatch(r"[A-Za-z0-9_ '-]{1,64}", text):
        print("Use letters, digits, spaces, _ or - only.")
        return 2
    return run_server("list-items", *([text] if text else [])).returncode


def default_operation(user: str, item: str, quantity: int) -> str:
    today = datetime.date.today().isoformat()
    return f"grant-{user}-{item}-x{quantity}-{today}"


def load_last() -> dict | None:
    try:
        return json.loads(LAST_GRANT.read_text())
    except (OSError, ValueError):
        return None


def save_last(grant: dict) -> None:
    LAST_GRANT.parent.mkdir(parents=True, exist_ok=True)
    LAST_GRANT.write_text(json.dumps(grant) + "\n")


def ask_grant() -> dict | None:
    last = load_last()
    if last:
        print(f"Last grant: {last['item']} x{last['quantity']} to {last['user']}.")
        if ask("Repeat it? y/n", "n").lower() in ("y", "yes"):
            return {
                **last,
                "operation": default_operation(
                    last["user"], last["item"], last["quantity"]
                ),
            }
    user = ask("User id (see the users command)", "owner")
    if not USER_PATTERN.fullmatch(user):
        print("A user id is 1-64 letters, digits, _ or -.")
        return None
    item = ask("Item id, e.g. lamp_lesser (see the items command)")
    if not ITEM_PATTERN.fullmatch(item):
        print("An item id is lower-case letters, digits and _.")
        return None
    quantity_text = ask("Quantity, 1-1000", "1")
    if not quantity_text.isdigit() or not 1 <= int(quantity_text) <= 1000:
        print("The quantity must be a whole number from 1 to 1000.")
        return None
    quantity = int(quantity_text)
    operation = ask(
        "Operation name for the audit record", default_operation(user, item, quantity)
    )
    if not OPERATION_PATTERN.fullmatch(operation):
        print("An operation name is 1-128 letters, digits, '.', '_' or '-'.")
        return None
    return {"user": user, "item": item, "quantity": quantity, "operation": operation}


def grant() -> int:
    request = ask_grant()
    while request:
        print(
            f"\nThis adds {request['item']} x{request['quantity']} to {request['user']}'s bag "
            "on the LIVE server."
        )
        if ask('Type "yes" to grant') != "yes":
            print("Nothing granted.")
            return 1
        result = run_server(
            "grant-item",
            "--user",
            request["user"],
            "--item",
            request["item"],
            "--quantity",
            str(request["quantity"]),
            "--operation",
            request["operation"],
        )
        if result.returncode != 0:
            print("The grant did not complete; the server reports nothing was granted.")
            return result.returncode
        save_last(request)
        if ask("Grant the same again? y/n", "n").lower() not in ("y", "yes"):
            return 0
    return 2


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("action", nargs="?", choices=("users", "items", "grant"))
    action = parser.parse_args(argv).action
    if action is None:
        action = ask("users, items or grant", "grant")
    actions = {"users": users, "items": items, "grant": grant}
    if action not in actions:
        print("Choose users, items or grant.")
        return 2
    try:
        return actions[action]()
    except (KeyboardInterrupt, EOFError):
        print("\nStopped; nothing more was run.")
        return 130


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
