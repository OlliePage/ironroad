"""`python -m ironroad_bake bake <appearance.json> <profile.json> [--out DIR] [--force]`
(design "Why a separate package": "the punch card's wording `python -m
ironroad_character bake` becomes `python -m ironroad_bake bake`")."""

from __future__ import annotations

import argparse
import os
from pathlib import Path

from . import bake as bake_mod

__all__ = ["main"]


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="ironroad_bake")
    sub = parser.add_subparsers(dest="command", required=True)

    bake_parser = sub.add_parser("bake", help="Bake one appearance/profile pair into a sprite atlas")
    bake_parser.add_argument("appearance", type=Path, help="Path to an appearance.json")
    bake_parser.add_argument("profile", type=Path, help="Path to a bake_profile.json")
    bake_parser.add_argument("--out", type=Path, default=None, help="Output root (default: design/assets/character/bakes)")
    bake_parser.add_argument("--force", action="store_true", help="Rebake even if the bake id already exists")
    bake_parser.add_argument(
        "--jobs", type=int, default=os.cpu_count() or 1,
        help="Worker processes to render a few frames each in parallel (default: os.cpu_count())",
    )

    args = parser.parse_args(argv)

    if args.command == "bake":
        bake_mod.bake(args.appearance, args.profile, out_root=args.out, force=args.force, jobs=args.jobs)
        return 0

    parser.error(f"unknown command {args.command!r}")
    return 2
