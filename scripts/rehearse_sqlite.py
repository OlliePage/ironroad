#!/usr/bin/env python3
"""Prompt for paths so a migration rehearsal never depends on shell escaping."""
from __future__ import annotations

import argparse
from pathlib import Path
import shlex
import subprocess


def main() -> int:
    argparse.ArgumentParser(description=__doc__).parse_args()
    try:
        database = input("Absolute path to the disposable .rehearsal.sqlite copy: ").strip()
        work_dir = input("Absolute build/cache directory (use the SSD on the SSD machine): ").strip()
        if not Path(database).is_absolute() or not Path(work_dir).is_absolute():
            print("Both paths must be absolute. Nothing was changed.")
            return 64
        print("The rehearsal modifies this disposable database copy and retains it for inspection.")
        if input("Type REHEARSE to continue: ").strip() != "REHEARSE":
            print("Cancelled. Nothing was changed.")
            return 0
    except (EOFError, KeyboardInterrupt):
        print("\nCancelled. Nothing was changed.")
        return 130
    command = [
        "bash", str(Path(__file__).resolve().with_name("rehearse-sqlite-migrations.sh")),
        database, "--confirm-disposable-copy", "--work-dir", work_dir,
    ]
    print(shlex.join(command), flush=True)
    return subprocess.run(command, check=False).returncode


if __name__ == "__main__":
    raise SystemExit(main())
