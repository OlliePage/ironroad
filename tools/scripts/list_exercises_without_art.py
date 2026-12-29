#!/usr/bin/env python3
"""Read-only exercise artwork report on Fly; requires a deployed supporting binary."""

import argparse

from grant_item import run_server


def main() -> int:
    argparse.ArgumentParser(description=__doc__).parse_args()
    return run_server("list-exercises-without-art").returncode


if __name__ == "__main__":
    raise SystemExit(main())
