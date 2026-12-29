"""Builds the props and the pictures that check them.

    python -m ironroad_props build --out DIR [name ...]
        writes each model as a .usdz, and `props.json` with what it holds
    python -m ironroad_props sheet --models DIR --out FILE.png
        draws every model in DIR beside the approved picture, at its size
    python -m ironroad_props install --models DIR --approved AD-nnn name ...
        puts models somebody has approved into the app, each with its rows

Needs numpy (`tools/world/requirements.txt`), and macOS for `usdcat` and
`sips`. Nothing is downloaded and nothing is read from outside the repository.
"""
from __future__ import annotations

import argparse
import json
import pickle
import shutil
from pathlib import Path

from . import props, usd
from .bake import bake


def build(out: Path, names: list[str]) -> None:
    out.mkdir(parents=True, exist_ok=True)
    listing = out / "props.json"
    rows = json.loads(listing.read_text()) if listing.exists() else {}
    for prop in props.PROPS + props.GROWTH:
        if names and prop.name not in names:
            continue
        model = bake(prop.name, prop.build(), prop.pixels, prop.bump)
        if model.triangles > prop.limit:
            raise SystemExit(f"{prop.name}: {model.triangles} triangles, limit {prop.limit}")
        path = usd.write(model, out)
        (out / f"{prop.name}.model").write_bytes(pickle.dumps(model))
        rows[prop.name] = {
            "file": path.name, "assets": list(prop.assets), "heightMM": round(model.height * 1000),
            "reachMM": round(model.reach * 1000), "triangles": model.triangles, "materials": 2 if model.glow.any() else 1,
            "bytes": path.stat().st_size,
        }
        print(f"{prop.name}: {model.triangles} triangles, {path.stat().st_size // 1024} KB", flush=True)
    listing.write_text(json.dumps(rows, indent=1, sort_keys=True) + "\n")


#: Where the phone finds its models, and the list it reads them from.
APP = Path(__file__).resolve().parents[3] / "Apps/iOS/Resources/WorldMeshes"


def install(models: Path, approved: str, names: list[str]) -> None:
    listing = APP / "WorldMeshes.json"
    register = json.loads(listing.read_text())
    made = json.loads((models / "props.json").read_text())
    for name in names:
        one = made[name]
        shutil.copyfile(models / one["file"], APP / one["file"])
        register["meshes"] = [row for row in register["meshes"] if row["asset"] not in one["assets"]] + [
            {"asset": asset, "file": one["file"], "heightMM": one["heightMM"], "triangles": one["triangles"],
             "materials": one["materials"], "approvedIn": approved} for asset in one["assets"]]
    register["meshes"].sort(key=lambda row: row["asset"])
    listing.write_text(json.dumps(register, indent=2) + "\n")


def main() -> None:
    parser = argparse.ArgumentParser(prog="ironroad_props", description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    jobs = parser.add_subparsers(dest="job", required=True)
    one = jobs.add_parser("build")
    one.add_argument("--out", type=Path, required=True)
    one.add_argument("names", nargs="*")
    two = jobs.add_parser("sheet")
    two.add_argument("--models", type=Path, required=True)
    two.add_argument("--out", type=Path, required=True)
    three = jobs.add_parser("install")
    three.add_argument("--models", type=Path, required=True)
    three.add_argument("--approved", required=True)
    three.add_argument("names", nargs="+")
    args = parser.parse_args()
    if args.job == "build":
        build(args.out, args.names)
    elif args.job == "install":
        install(args.models, args.approved, args.names)
    else:
        from .sheet import sheet
        args.out.write_bytes(sheet(args.models))


if __name__ == "__main__":
    main()
