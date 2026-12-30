#!/usr/bin/env python3
"""Render rest equipment at six painted pixels per layout unit.

Install the pinned canvas dependency as for the wardrobe renderer.
Use python3 tools/art/rest_bar.py [--check] to write or verify the 14
transparent strips in TrainAssets. There are nine lights per strip.
"""
import argparse
from pathlib import Path
import subprocess


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Verify the app pictures without writing")
    args = parser.parse_args()
    renderer = Path(__file__).resolve().parent / "wardrobe/rest-bar.cjs"
    subprocess.run(["node", renderer, *(["--check"] if args.check else [])], check=True)


if __name__ == "__main__":
    main()
