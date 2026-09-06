"""`python -m ironroad_character <command> ...` (§11.3). See `cli.py`."""

from __future__ import annotations

from .cli import main

if __name__ == "__main__":
    raise SystemExit(main())
