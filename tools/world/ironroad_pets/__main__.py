"""Builds the pets that walk the 3D road, and the sheet a person judges them by.

    python -m ironroad_pets build [name ...]     into design/assets/pets, one .glb each
    python -m ironroad_pets sheet --out FILE.png name

A pet is in the app when `PetModels.swift` names it and `app/project.yml` carries
its file. Needs numpy (`tools/world/requirements.txt`); nothing is downloaded.
"""
from __future__ import annotations

import argparse
from pathlib import Path

from . import deer, fox, glb, look, make, tortoise

PETS = {page.NAME: page for page in (fox, deer, tortoise)}
ASSETS = Path(__file__).resolve().parents[3] / "design" / "assets" / "pets"


def main() -> None:
    parser = argparse.ArgumentParser(prog="ironroad_pets", description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    jobs = parser.add_subparsers(dest="job", required=True)
    one = jobs.add_parser("build")
    one.add_argument("--out", type=Path, default=ASSETS)
    one.add_argument("names", nargs="*", choices=[*PETS, []])
    two = jobs.add_parser("sheet")
    two.add_argument("--out", type=Path, required=True)
    two.add_argument("name", choices=list(PETS))
    args = parser.parse_args()
    if args.job == "sheet":
        args.out.write_bytes(look.sheet(make.build(PETS[args.name]), PETS[args.name]))
        return
    args.out.mkdir(parents=True, exist_ok=True)
    for name in args.names or PETS:
        pet = make.build(PETS[name])
        data = glb.encode(pet)
        (args.out / f"{name}.glb").write_bytes(data)
        print(f"{name}: {len(pet.faces)} triangles, {len(pet.joints)} joints, {len(data) // 1024} KB", flush=True)


if __name__ == "__main__":
    main()
