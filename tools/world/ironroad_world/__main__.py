"""`python -m ironroad_world <command> ...` (§11.2). See `cli.py`."""

from __future__ import annotations

from .cli import main

if __name__ == "__main__":
    raise SystemExit(main())
