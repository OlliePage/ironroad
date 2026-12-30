"""Stage the bundled body and immutable wardrobe objects. See docs/art/wardrobe-delivery.md."""
from __future__ import annotations

import argparse
import hashlib
import io
import json
from pathlib import Path
import re
import tempfile

from PIL import Image

import own_body as body
from wardrobe import require, safe


def digest(data):
    return hashlib.sha256(data).hexdigest()


def layers(book):
    """Keep slot ownership from the book. Neither hyphens nor stage suffixes identify an item."""
    seen = set()
    for pose, entries in book["pictures"].items():
        for layer in entries:
            safe(layer["name"])
            items = layer.get("items", []) if "slot" in layer else [None]
            require(items, f"{pose} has a slot with no item")
            for item in items:
                one = dict(layer, items=[safe(item)]) if "slot" in layer else layer
                for file in body.promised([one]):
                    path = f"{safe(pose)}/{file}"
                    require(path not in seen, f"Duplicate layer {path}")
                    seen.add(path)
                    yield path, item


def watch_pose(name: str) -> bool:
    return not name.startswith("RestRoad") or name == "RestRoadTallSitting"


def check_source(book, source, watch):
    sizes = {}
    if watch:
        # The full-resolution artwork owns the alignment check. Scaling changes the
        # alpha threshold at the rower's feet. Verify the compiled geometry separately.
        original = json.loads((body.ART / "book.json").read_bytes())
        expected = {p: layers for p, layers in original["pictures"].items() if watch_pose(p)}
        require(book["pictures"] == expected and book.get("scales") == dict.fromkeys(expected, 2),
                "Watch export needs this checkout's compiled 2× book with only seated portrait at rest")
        sizes = {p: tuple(n * 2 for n in body.stand_in(p).size) for p in expected}
        book, source = original, body.ART
    problems = body.problems(book, source)
    require(not problems, "\n".join(problems))
    return sizes


def export(source: Path, destination: Path, *, watch=False) -> str:
    """Publish a fresh directory only after the book and every image pass validation."""
    if destination.exists() or destination.is_symlink():
        raise FileExistsError(destination)
    source = source.resolve()
    raw = (source / "book.json").read_bytes()
    book = json.loads(raw)
    promised = dict(layers(book))
    require(promised, "Empty book")
    for path in promised:
        require((source / path).resolve().is_relative_to(source), f"Layer outside source: {path}")
    sizes = check_source(book, source, watch)

    with tempfile.TemporaryDirectory(dir=destination.parent) as staging:
        package = Path(staging) / "package"
        local = package / "local"
        remote = package / "remote"
        (remote / "objects").mkdir(parents=True)
        (remote / "catalogues").mkdir()
        (local / "own-body").mkdir(parents=True)
        (local / "own-body/book.json").write_bytes(raw)
        files = {}
        for path, item in promised.items():
            data = (source / path).read_bytes()
            require(len(data) <= 2 * 1024 * 1024, f"Layer exceeds the app's 2 MiB limit: {path}")
            with Image.open(io.BytesIO(data), formats=["PNG"]) as image:
                if watch:
                    require(image.size == sizes[Path(path).parent.name], f"Wrong Watch dimensions for {path}")
                image.verify()
            sha = digest(data)
            files[path] = dict(sha256=sha, bytes=len(data))
            if item is None:
                target = local / "own-body" / path
                target.parent.mkdir(exist_ok=True)
            else:
                files[path]["item"] = item
                target = remote / f"objects/{sha}.png"
                if target.exists():
                    continue
            target.write_bytes(data)
        index = dict(schema=1, bookSHA256=digest(raw), files=files)
        encoded = json.dumps(index, sort_keys=True, separators=(",", ":")).encode()
        version = digest(encoded)
        (local / "wardrobe.json").write_bytes(encoded)
        (remote / f"catalogues/{version}.json").write_bytes(encoded)
        package.rename(destination)
    return version


def plan(local: Path, *, device="phone", poses=(), items=(), levels=None, cache=None) -> dict:
    """Report missing, unique objects for the selected outfit without network access."""
    raw = (local / "own-body/book.json").read_bytes()
    index = json.loads((local / "wardrobe.json").read_bytes())
    require(index["schema"] == 1 and index["bookSHA256"] == digest(raw), "Wrong schema or book")
    book = json.loads(raw)
    pictures = book["pictures"]
    allowed = [p for p in pictures if device != "watch" or watch_pose(p)]
    slots = {item: layer["slot"] for layers in pictures.values() for layer in layers
             if "slot" in layer for item in layer["items"]}
    worn = {}
    for item in items:
        item = book.get("sharedFits", {}).get(item, item)
        require(item in slots, f"No drawing of {item}")
        slot = slots[item]
        require(slot not in worn, f"Already wearing an item on {slot}")
        worn[slot] = item
    missing = {}
    for pose in poses or allowed:
        require(pose in allowed, f"{pose} is unavailable on {device}")
        for file in body.files(pictures[pose], levels or {}, worn):
            path = f"{pose}/{file}"
            info = index["files"][path]
            sha = info["sha256"]
            require(re.fullmatch("[0-9a-f]{64}", sha), f"Bad digest for {path}")
            if "item" not in info:
                require(digest((local / "own-body" / path).read_bytes()) == sha, f"Damaged base layer {path}")
                continue
            obj = f"objects/{sha}.png"
            if cache:
                cached = cache / obj
                if cached.is_file() and cached.stat().st_size == info["bytes"] and digest(cached.read_bytes()) == sha:
                    continue
            missing[obj] = info["bytes"]
    return dict(bytes=sum(missing.values()), downloads=sorted(missing))


def level(pair):
    skill, _, value = pair.partition("=")
    if skill not in body.SKILLS or not value.isdecimal() or not 1 <= int(value) <= 99:
        raise argparse.ArgumentTypeError("Choose a lifting skill and level, for example chest=51")
    return skill, int(value)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    actions = parser.add_subparsers(dest="action", required=True)
    build = actions.add_parser("export", help="stage a fresh package without uploading it")
    build.add_argument("destination", type=Path)
    build.add_argument("--source", type=Path, default=body.ART)
    build.add_argument("--watch", action="store_true", help="require the compiled Watch own-body folder as source")
    select = actions.add_parser("plan", help="measure missing objects for a device and outfit")
    select.add_argument("local", type=Path)
    select.add_argument("--device", choices=("phone", "pad", "watch"), default="phone")
    select.add_argument("--pose", action="append", default=[])
    select.add_argument("--wear", action="append", default=[])
    select.add_argument("--level", action="append", type=level, default=[])
    select.add_argument("--cache", type=Path)
    args = parser.parse_args()
    try:
        if args.action == "export":
            print(export(args.source, args.destination, watch=args.watch))
        else:
            print(json.dumps(plan(args.local, device=args.device, poses=args.pose, items=args.wear,
                                  levels=dict(args.level), cache=args.cache), indent=2))
    except (OSError, ValueError, KeyError, SyntaxError) as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
