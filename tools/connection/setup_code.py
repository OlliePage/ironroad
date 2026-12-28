#!/usr/bin/env python3
"""Build the one thing you paste into Ironroad's Settings.

A setup code carries a server's address and all three of its keys, so
connecting a phone is one paste instead of four. The format is version 1 of
`Apps/Shared/SetupCode.swift`, and `SetupCodeTests` holds a golden vector
produced by this script, so the two cannot drift apart silently.

Reads the keys from an env-style file (`KEY=value` per line), never from
arguments, so a secret does not end up in a shell history:

    python3 tools/connection/setup_code.py --env .env --url https://ironroad.fly.dev
    python3 tools/connection/setup_code.py --env qa.env --world dev --copy

The same code can travel in a link (`Apps/Shared/SetupLink.swift`), or in a
picture of that link for the iPhone's own camera. Opening either connects
nothing: Ironroad opens at Settings > Connection and waits for a button.

    python3 tools/connection/setup_code.py --env qa.env --world dev --link --copy
    python3 tools/connection/setup_code.py --env qa.env --world dev --qr ~/Desktop/connect.png

A setup code is a credential, and so are its link and its picture. It belongs
on a clipboard for a few seconds, never in a commit, a screenshot or a message.
Show the picture to the device in front of you, then delete it.
"""

from __future__ import annotations

import argparse
import base64
import json
import os
import pathlib
import subprocess
import sys

VERSION = 1
PREFIX = "IRONROAD1."
LINK = "ironroad://connect?code="

# Draws standard input as a QR code and writes the PNG to standard output, with
# what every Mac has. The link is never an argument, which other programs can
# read, and the picture stays out of a file until ours, which only you can open.
DRAW_QR = """
ObjC.import('AppKit'); ObjC.import('CoreImage');
function run() {
  const filter = $.CIFilter.filterWithName('CIQRCodeGenerator');
  filter.setValueForKey($.NSFileHandle.fileHandleWithStandardInput.readDataToEndOfFile, 'inputMessage');
  filter.setValueForKey('M', 'inputCorrectionLevel');
  const code = filter.outputImage.imageByApplyingTransform($.CGAffineTransformMakeScale(12, 12));
  const box = code.extent, edge = 48;
  const paper = $.CIImage.imageWithColor($.CIColor.colorWithRedGreenBlue(1, 1, 1)).imageByCroppingToRect(
    $.CGRectMake(box.origin.x - edge, box.origin.y - edge, box.size.width + 2 * edge, box.size.height + 2 * edge));
  const picture = $.NSBitmapImageRep.alloc.initWithCIImage(code.imageByCompositingOverImage(paper));
  $.NSFileHandle.fileHandleWithStandardOutput.writeData(
    picture.representationUsingTypeProperties($.NSBitmapImageFileTypePNG, $.NSDictionary.dictionary));
}
"""

# The addresses Apps/Shared/ServerWorld.swift ships. Kept here so --world is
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


def encode(url: str, read_key: str, app_write_key: str, notification_write_key: str) -> str:
    payload: dict[str, object] = {"v": VERSION, "u": url, "r": read_key}
    # Omitted rather than empty, matching the Swift encoder: an absent key and
    # a blank one mean the same thing and the code is shorter for it.
    if app_write_key:
        payload["a"] = app_write_key
    if notification_write_key:
        payload["n"] = notification_write_key
    raw = json.dumps(payload, sort_keys=True, separators=(",", ":")).encode()
    return PREFIX + base64.urlsafe_b64encode(raw).decode().rstrip("=")


def in_a_checkout(path: pathlib.Path) -> bool:
    return any((folder / ".git").exists() for folder in path.resolve().parents)


def save_qr(link: str, path: pathlib.Path) -> None:
    drawn = subprocess.run(["osascript", "-l", "JavaScript", "-e", DRAW_QR],
                           input=link.encode(), capture_output=True, check=True).stdout
    if not drawn.startswith(b"\x89PNG"):
        raise RuntimeError("no picture was drawn")
    with os.fdopen(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "wb") as file:
        file.write(drawn)


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--env", required=True, type=pathlib.Path,
                        help="env-style file holding READ_API_KEY and friends")
    parser.add_argument("--world", choices=sorted(WORLDS),
                        help="which server the keys belong to")
    parser.add_argument("--url", help="the server address, if it is not one of the known worlds")
    parser.add_argument("--copy", action="store_true",
                        help="put the code on the clipboard instead of printing it")
    parser.add_argument("--link", action="store_true",
                        help="make a link that opens Ironroad with the code, instead of the code itself")
    parser.add_argument("--qr", type=pathlib.Path, metavar="PNG",
                        help="save a picture of the link for a camera, and print nothing of it")
    args = parser.parse_args(argv)

    url = args.url or WORLDS.get(args.world or "")
    if not url:
        parser.error("give --url or --world")
    if not url.lower().startswith("https://"):
        parser.error("the address must be https: the keys travel inside this code")
    if (args.link or args.qr) and url not in WORLDS.values():
        parser.error("Ironroad opens links to its own two servers only; for this one, paste the code itself")
    if args.qr and args.qr.exists():
        parser.error(f"{args.qr} is there already")
    if args.qr and in_a_checkout(args.qr):
        parser.error("the picture holds the keys, so it cannot go in a Git checkout; the Desktop will do")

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

    if args.qr:
        save_qr(LINK + code, args.qr)
        print(f"a picture of the setup link for {url} is in {args.qr}. It holds the keys: delete it once it is read.")
    text, name = (LINK + code, "link") if args.link else (code, "code")
    if args.copy:
        subprocess.run(["pbcopy"], input=text.encode(), check=True)
        # Never the code itself: --copy exists so it does not reach a
        # terminal, a scrollback buffer or a screen recording.
        print(f"setup {name} for {url} is on the clipboard ({len(text)} characters)")
    elif args.link or not args.qr:
        print(text)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
