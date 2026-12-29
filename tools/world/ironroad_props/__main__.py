"""Builds the props and the pictures that check them.

    python -m ironroad_props build --out DIR [name ...]
        writes each model as a .usdz, and `props.json` with what it holds
    python -m ironroad_props sheet --models DIR --out FILE.png
        draws every model in DIR beside the approved picture, at its size
    python -m ironroad_props stretch --models DIR --out FILE.png [--quick]
        draws a stretch of road made of them beside the approved picture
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

import numpy as np

from . import cards, props, usd
from .bake import Model, bake

LIMIT = 24          # triangles for anything there are thousands of


def build(out: Path, names: list[str]) -> None:
    out.mkdir(parents=True, exist_ok=True)
    listing = out / "props.json"
    rows = json.loads(listing.read_text()) if listing.exists() else {}
    wanted = [(prop.name, prop.assets, prop.limit, lambda prop=prop: bake(prop.name, prop.build(), prop.pixels, prop.bump))
              for prop in props.PROPS + props.GROWTH]
    wanted += [(f"{kind}_{look}", (f"{kind}_{look}",), LIMIT, lambda kind=kind, look=look: cards.plant(kind, look))
               for kind in cards.KINDS for look in range(3)]
    wanted += [(name, assets, 1500, make) for name, (assets, make) in cards.SPRUCES.items()]
    wanted += [("campfire", ("fire",), 600, cards.campfire)]
    for name, assets, limit, make in wanted:
        if names and name not in names:
            continue
        model = make()
        if model.triangles > limit:
            raise SystemExit(f"{name}: {model.triangles} triangles, limit {limit}")
        path = usd.write(model, out)
        (out / f"{name}.model").write_bytes(pickle.dumps(model))
        rows[name] = {
            "file": path.name, "assets": list(assets), "heightMM": round(model.height * 1000),
            "reachMM": round(model.reach * 1000), "triangles": model.triangles, "materials": 2 if model.glow.any() else 1,
            "bytes": path.stat().st_size,
        }
        print(f"{name}: {model.triangles} triangles, {path.stat().st_size // 1024} KB", flush=True)
    listing.write_text(json.dumps(rows, indent=1, sort_keys=True) + "\n")


def stretch(models: Path, quick: bool) -> bytes:
    from . import png, view
    from .sheet import APPROVED
    from .stretch import stretch as drawn
    made: dict[str, Model] = {path.stem: pickle.loads(path.read_bytes()) for path in models.glob("*.model")}
    image, cost, layers = drawn(made, view.PICTURE / 2 if quick else view.PICTURE, 1 if quick else 2)
    print(", ".join(f"{what} {count:,}" for what, count in cost.items()), f"= {sum(cost.values()):,} triangles of 160,000;",
          f"{layers[0]:.2f} cards over a pixel (1.5), {layers[1]:.2f} over the thickest quarter (4)")
    approved = png.read(APPROVED)[300:1590, 37:814]        # The opening, without its frame.
    if quick:
        approved = approved[::2, ::2]
    high = min(len(approved), len(image))
    gap = np.zeros((high, 8, 3), np.uint8)
    return png.encode(np.concatenate([approved[:high, :image.shape[1]], gap, image[:high]], axis=1))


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
    four = jobs.add_parser("stretch")
    four.add_argument("--models", type=Path, required=True)
    four.add_argument("--out", type=Path, required=True)
    four.add_argument("--quick", action="store_true")
    three = jobs.add_parser("install")
    three.add_argument("--models", type=Path, required=True)
    three.add_argument("--approved", required=True)
    three.add_argument("names", nargs="+")
    args = parser.parse_args()
    if args.job == "build":
        build(args.out, args.names)
    elif args.job == "stretch":
        args.out.write_bytes(stretch(args.models, args.quick))
    elif args.job == "install":
        install(args.models, args.approved, args.names)
    else:
        from .sheet import sheet
        args.out.write_bytes(sheet(args.models))


if __name__ == "__main__":
    main()
