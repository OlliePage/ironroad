#!/usr/bin/env python3
"""Make the setup code that Apple's reviewer gets into Ironroad with.

Apple tries a build before it goes to friends. A reviewer cannot be let in as a
friend is, by telling Ollie two words, so they play somebody made up on the test
server. The code opens that player and nobody else, on the test server alone.

    python3 tools/connection/reviewer_code.py

It asks for the test server's webhook secret and shows nothing you type. The
first time it prints two words: let them in, then run it again, and the code is
on the clipboard. Paste it into the notes for the review in App Store Connect.

A new code ends the one before it. Do not run this while a review is going on.
"""

from __future__ import annotations

import getpass
import hashlib
import json
import subprocess
import sys
import urllib.error
import urllib.request

import setup_code

# Never the live server: a code for that one would open somebody's real record.
SERVER = setup_code.WORLDS["dev"]
PLAYER = "test.apple-reviewer"


class Stop(Exception):
    """Says why there is no code."""


def post(path: str, body: dict | None = None, authorization: str | None = None) -> dict:
    headers = {"Content-Type": "application/json"}
    if authorization:
        headers["Authorization"] = authorization
    request = urllib.request.Request(
        SERVER + path, json.dumps(body).encode() if body is not None else b"", headers, method="POST")
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            return json.load(response)
    except urllib.error.HTTPError as error:
        raise Stop(f"The test server answered {error.code} to {path}."
                   + (" Is that its webhook secret?" if error.code in (401, 403) else "")) from None
    except (urllib.error.URLError, TimeoutError, ValueError):
        raise Stop("The test server could not be reached, or did not answer as it should.") from None


def sign_in(secret: str) -> dict:
    """Signs the made-up player in as an iPhone does."""
    challenge = post("/auth/apple/challenge")
    nonce = hashlib.sha256(f"{SERVER}\n{challenge['nonce']}".encode()).hexdigest()
    note = post("/dev/apple/note", {"subject": PLAYER, "nonce": nonce}, authorization=secret)
    return post("/auth/apple/sign-in", {
        "schemaVersion": 1, "ticket": challenge["ticket"], "identityToken": note["identityToken"]})


def main() -> int:
    try:
        secret = getpass.getpass("The test server's webhook secret: ").strip()
        if not secret:
            raise Stop("Nothing was typed.")
        answer = sign_in(secret)
        if answer.get("status") == "waiting":
            print(f"The words are {' '.join(answer['words'])}.\n"
                  "Let them in with: python3 tools/scripts/player_accounts.py let-in\n"
                  "Choose test, say they do not play yet, and name them Apple. Then run this again.")
            return 0
        code = setup_code.encode(
            url=SERVER, read_key=answer["readKey"], app_write_key=answer["appWriteKey"],
            notification_write_key=answer["notificationWriteKey"], account_tag=answer["accountTag"])
    except (Stop, KeyError) as error:
        print(error if isinstance(error, Stop) else "The test server's answer was not understood.", file=sys.stderr)
        return 1
    subprocess.run(["pbcopy"], input=code.encode(), check=True)
    # Never the code itself: it is a key.
    print(f"The reviewer's setup code is on the clipboard ({len(code)} characters). Any code made before it has stopped working.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
