#!/usr/bin/env python3
"""Replace the original owner's names with yours, before signing or deploying.

    python3 tools/scripts/personalise.py --bundle-id com.example.ironroad \\
        --team-id ABCDE12345 --fly-app example-ironroad

--bundle-id  your app's identifier; Apple needs it to be unique to you
--team-id    your Apple Developer Team ID (developer.apple.com, Membership)
--fly-app    the name your server will have, giving https://<name>.fly.dev, or
--server     your server's host name if it is not on Fly, such as game.example.com

Give any of them; run it again for the rest. Run it before your server first
starts: the bundle identifier is written into the database's own rules.
"""

import argparse
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SKIP = {".git", ".build", "DerivedData", "docs", ".venv"}
# The instructions name the old values on purpose, and SetupCodeTests holds an
# encoded example that contains the old address.
KEEP = {"README.md", "setup.md", "CLAUDE.md", "AGENTS.md", "personalise.py", "SetupCodeTests.swift"}


def matching(pattern):
    def check(value):
        if not re.fullmatch(pattern, value):
            raise argparse.ArgumentTypeError(f"'{value}' is not in the expected form")
        return value
    return check


parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
parser.add_argument("--bundle-id", type=matching(r"[A-Za-z][A-Za-z0-9-]*(\.[A-Za-z0-9-]+)+"))
parser.add_argument("--team-id", type=matching(r"[A-Z0-9]{10}"))
where = parser.add_mutually_exclusive_group()
where.add_argument("--fly-app", type=matching(r"[a-z0-9][a-z0-9-]{1,40}"))
where.add_argument("--server", type=matching(r"[a-z0-9-]+(\.[a-z0-9-]+)+"))
args = parser.parse_args()

changes = {}
if args.bundle_id:
    changes["uk.co.ollie.ironroad"] = args.bundle_id
    changes["bundleIdPrefix: uk.co.ollie"] = "bundleIdPrefix: " + args.bundle_id.rpartition(".")[0]
if args.team_id:
    changes["4YXXQUP56L"] = args.team_id
if args.fly_app or args.server:
    host = args.server or f"{args.fly_app}.fly.dev"
    changes["ironroad-dev.fly.dev"] = "dev-" + host
    changes["ironroad.fly.dev"] = host
if args.fly_app:
    changes['app = "ironroad"'] = f'app = "{args.fly_app}"'
    changes['app = "ironroad-dev"'] = f'app = "dev-{args.fly_app}"'
if not changes:
    parser.error("nothing to change; see --help")
# One pass, and never inside a longer name: a new name may contain an old one,
# as jo-ironroad.fly.dev does.
old_names = re.compile(r"(?<![\w-])(?:" + "|".join(map(re.escape, changes)) + ")")

changed = 0
for path in ROOT.rglob("*"):
    if path.name in KEEP or SKIP & set(path.relative_to(ROOT).parts) or path.is_symlink() or not path.is_file():
        continue
    try:
        with path.open(encoding="utf-8", newline="") as file:
            before = file.read()
    except UnicodeDecodeError:
        continue
    after = old_names.sub(lambda found: changes[found.group()], before)
    if after != before:
        with path.open("w", encoding="utf-8", newline="") as file:
            file.write(after)
        changed += 1
print(f"Changed {changed} files." if changed else "Nothing left to change: this copy already has other names.")
