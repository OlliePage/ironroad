#!/usr/bin/env python3
"""Let people into Ironroad, sign them out, and see what each one costs.

It asks for each value, shows the command before it runs, and wants a typed
"yes" before anything changes. docs/operations/player-accounts.md explains when
to use which:

    python3 tools/scripts/player_accounts.py             # asks what to do
    python3 tools/scripts/player_accounts.py list        # read-only: players, and who is waiting
    python3 tools/scripts/player_accounts.py costs       # read-only: what each player uses of the server
    python3 tools/scripts/player_accounts.py xp          # read-only: why a player has the XP they have
    python3 tools/scripts/player_accounts.py let-in      # a new player, or one who already plays
    python3 tools/scripts/player_accounts.py refuse      # turn somebody who is waiting away
    python3 tools/scripts/player_accounts.py sign-out    # one player, or everyone
    python3 tools/scripts/player_accounts.py close       # stop a player playing; keeps their record

It first asks which server: the live one, or the test one, whose players are made
up. Like tools/scripts/grant_item.py it runs the server's own program on the server, over
`fly ssh console`.
"""

import argparse
import os
import re
import shlex
import subprocess
import sys

FLY = os.environ.get("IRONROAD_FLY", "fly")
# The name of each server at Fly, and of its program there.
SERVERS = {"live": ("ironroad", "ironroad-server"), "test": ("ironroad-dev", "ironroad-qa-server")}
# The server runs as 10001:10001; an ssh session is root. Running as the
# server's own user keeps any file SQLite creates on the volume writable by it.
AS_SERVER_USER = ["setpriv", "--reuid=10001", "--regid=10001", "--clear-groups"]

USER_PATTERN = re.compile(r"[A-Za-z0-9_][A-Za-z0-9_-]{0,63}")
WORDS_PATTERN = re.compile(r"[a-z]{1,20}-[a-z]{1,20}")
MONTH_PATTERN = re.compile(r"20[0-9]{2}-(0[1-9]|1[0-2])")
DAY_PATTERN = re.compile(r"20[0-9]{2}-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])")
BILL_PATTERN = re.compile(r"[0-9]{1,6}(\.[0-9]{1,2})?")


class Stop(Exception):
    """An answer that nothing can be done with. Says why."""


def ask(prompt: str) -> str:
    return input(f"{prompt}: ").strip()


def asks_yes(prompt: str) -> bool:
    answer = ask(f"{prompt} y/n").lower()
    if answer not in ("y", "yes", "n", "no"):
        raise Stop("Answer y or n.")
    return answer in ("y", "yes")


def ask_words() -> str:
    words = "-".join(re.split(r"[\s,-]+", ask("The two words on their phone, such as amber otter").lower()))
    if not WORDS_PATTERN.fullmatch(words):
        raise Stop("That is not two words.")
    return words


def ask_user(prompt: str) -> str:
    user = ask(prompt)
    if not USER_PATTERN.fullmatch(user):
        raise Stop("An id is letters, digits, _ or -, as the list shows it.")
    return user


def run(server: str, *arguments: str) -> int:
    app, program = SERVERS[server]
    remote = shlex.join([*AS_SERVER_USER, f"/app/{program}", *arguments])
    result = subprocess.run([FLY, "ssh", "console", "-a", app, "-C", remote], capture_output=True, text=True)
    lines = [line for line in result.stdout.splitlines() if not line.startswith("Connecting to ")]
    if lines:
        print("\n".join(lines))
    if result.stderr.strip():
        print(result.stderr.strip(), file=sys.stderr)
    return result.returncode


def look(server: str, *arguments: str) -> int:
    print(f"$ {SERVERS[server][1]} {shlex.join(arguments)}", flush=True)
    return run(server, *arguments)


def change(server: str, effect: str, *arguments: str) -> int:
    print(f"\n{effect}\n$ {SERVERS[server][1]} {shlex.join(arguments)}", flush=True)
    if ask(f'Type "yes" to do this on the {server.upper()} server') != "yes":
        print("Nothing was changed.")
        return 1
    return run(server, *arguments)


def show_players(server: str) -> None:
    """Whoever is asked about is on this list, so there is no going on without it."""
    if look(server, "account-list") != 0:
        raise Stop("The list of players could not be read, so nothing was changed.")
    print()


def costs(server: str) -> int:
    arguments = ["account-usage"]
    month = ask("Month, such as 2027-01 (blank for this one)")
    if month:
        if not MONTH_PATTERN.fullmatch(month):
            raise Stop("Write the month as 2027-01.")
        arguments += ["--month", month]
    bill = ask("What Fly charged for it, such as 3.42 (blank to leave out)").lstrip("£$€")
    if bill:
        if not BILL_PATTERN.fullmatch(bill):
            raise Stop("Write the amount as 3.42.")
        arguments += ["--bill", bill]
    return look(server, *arguments)


def xp(server: str) -> int:
    show_players(server)
    arguments = ["account-xp", "--user", ask_user("Whose XP, by id")]
    skill = ask("One skill, such as chest (blank for all)").lower()
    if skill:
        if not re.fullmatch("[a-z]{1,20}", skill):
            raise Stop("Write the skill as chest.")
        arguments += ["--skill", skill]
    since = ask("Since which day, such as 2026-12-29 (blank for all)")
    if since:
        if not DAY_PATTERN.fullmatch(since):
            raise Stop("Write the day as 2026-12-29.")
        arguments += ["--since", since]
    return look(server, *arguments)


def let_in(server: str) -> int:
    show_players(server)
    words = ask_words()
    # Two accounts for one person cannot be joined up again.
    if asks_yes("Does this person already play? You do yourself, as owner."):
        user = ask_user("Their id on the list, the first thing on the line")
        arguments = ["account-link", "--words", words, "--user", user]
        effect = f"This gives whoever has the words {words} the record of {user}."
        if asks_yes("Does the list say that an Apple Account is linked to them already?"):
            arguments.append("--replace")
            effect += " The Apple Account they had before stops working and they are signed out."
        return change(server, effect, *arguments)
    label = ask("A name for them on the list, such as Sam")
    if not 1 <= len(label) <= 40 or label.startswith("-") or not label.isprintable():
        raise Stop("Use 1 to 40 characters, not starting with a dash.")
    return change(server, f"This makes a new player, {label}, for whoever has the words {words}.",
                  "account-admit", "--words", words, "--label", label)


def refuse(server: str) -> int:
    show_players(server)
    words = ask_words()
    return change(server, f"This turns away whoever has the words {words}. They can ask again.",
                  "account-refuse", "--words", words)


def sign_out(server: str) -> int:
    show_players(server)
    if asks_yes("Everyone?"):
        return change(server, "This signs every player out. They can sign in again themselves.", "account-sign-out", "--all")
    user = ask_user("The id of the player to sign out")
    return change(server, f"This signs {user} out on their iPhone and Watch. They can sign in again themselves.",
                  "account-sign-out", "--user", user)


def close(server: str) -> int:
    show_players(server)
    user = ask_user("The id of the player to close")
    return change(server, f"This signs {user} out and stops them signing in again. Their record is kept.",
                  "account-close", "--user", user)


ACTIONS = {"list": lambda server: look(server, "account-list"), "costs": costs, "xp": xp, "let-in": let_in, "refuse": refuse,
           "sign-out": sign_out, "close": close}


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("action", nargs="?", choices=ACTIONS)
    action = parser.parse_args(argv).action
    try:
        server = ask("Live server or test server? live/test")
        if server not in SERVERS:
            raise Stop("Answer live or test.")
        action = action or ask(", ".join(ACTIONS))
        if action not in ACTIONS:
            raise Stop(f"Choose one of {', '.join(ACTIONS)}.")
        return ACTIONS[action](server)
    except Stop as reason:
        print(reason)
        return 2
    except (KeyboardInterrupt, EOFError):
        print("\nStopped; nothing more was run.")
        return 130


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
