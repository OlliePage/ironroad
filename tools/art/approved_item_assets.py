"""Read-only integrity check for the approved Armoury art package.

Uses only the Python standard library. The default package is resolved from
this script's repository; --package accepts a relocated copy. No database,
image conversion, copy, synchronization, or catalogue import is performed.
"""
from __future__ import annotations

import argparse
from collections import Counter
import csv
import hashlib
import json
from pathlib import Path, PurePosixPath
import re
import struct
import sys
import zlib


DEFAULT_PACKAGE = Path(__file__).resolve().parents[2] / "design/items/approved/armoury-v1"
ASSET_ID = re.compile(r"[a-z][a-z0-9]*(?:_[a-z0-9]+)*\Z")
SHA256 = re.compile(r"[0-9a-f]{64}\Z")
SLOTS = ("head", "body", "legs", "hands", "feet")
WORN_SLOTS = frozenset(("head", "cape", "neck", "ammunition", "weapon", "body",
                        "shield", "legs", "hands", "feet", "ring"))
CSV_COLUMNS = (
    "asset_id", "display_name", "art_category", "equipment_slot", "art_set_id",
    "theme", "store_id", "object_key", "sha256", "byte_length", "width", "height",
    "mime_type", "approval_id", "approval_status", "game_item_id", "runtime_ready",
)
ASSET_FIELDS = set(CSV_COLUMNS) | {
    "prompt_key", "prompt_sha256", "source_image", "source_prompt", "source_design_status",
}


def relative_path(value: object, *, allow_dot: bool = False) -> PurePosixPath:
    """Accept portable relative paths, without traversal or platform ambiguity."""
    if not isinstance(value, str) or not value or "\\" in value or ":" in value or "\0" in value:
        raise ValueError("must be a portable relative path")
    if allow_dot and value == ".":
        return PurePosixPath(value)
    path = PurePosixPath(value)
    if path.is_absolute() or any(part in ("", ".", "..") for part in value.split("/")):
        raise ValueError("must be relative and contain no empty, '.' or '..' components")
    return path


def contained_path(root: Path, value: object, *, directory: bool = False) -> Path:
    """Resolve symlinks before containment checks or reading file content."""
    relative = relative_path(value, allow_dot=directory)
    target = (root / relative).resolve(strict=True)
    try:
        target.relative_to(root)
    except ValueError as error:
        raise ValueError("resolves outside its containing directory") from error
    if directory and not target.is_dir():
        raise ValueError("must resolve to a directory")
    if not directory and not target.is_file():
        raise ValueError("must resolve to a regular file")
    return target


def file_digest(path: Path) -> tuple[str, int, bytes]:
    digest = hashlib.sha256()
    size = 0
    header = b""
    with path.open("rb") as handle:
        while chunk := handle.read(1024 * 1024):
            if not header:
                header = chunk[:33]
            digest.update(chunk)
            size += len(chunk)
    return digest.hexdigest(), size, header


def png_dimensions(header: bytes) -> tuple[int, int]:
    if (len(header) != 33 or header[:8] != b"\x89PNG\r\n\x1a\n"
            or header[8:16] != b"\0\0\0\rIHDR"):
        raise ValueError("missing PNG signature or first IHDR chunk")
    if zlib.crc32(header[12:29]) != struct.unpack(">I", header[29:33])[0]:
        raise ValueError("PNG IHDR checksum is invalid")
    width, height = struct.unpack(">II", header[16:24])
    if width == 0 or height == 0:
        raise ValueError("PNG dimensions must be positive")
    return width, height


def csv_value(value: object) -> str:
    if value is None:
        return ""
    if isinstance(value, bool):
        return "1" if value else "0"
    return str(value)


def check(package: Path) -> list[str]:
    """Return every detected packaging problem; never modify the package."""
    problems: list[str] = []

    def require(condition: bool, context: str, message: str) -> None:
        if not condition:
            problems.append(f"{context}: {message}")

    try:
        root = package.resolve(strict=True)
        manifest_path = contained_path(root, "manifest.json")
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        if not isinstance(manifest, dict):
            raise ValueError("manifest must be an object")
    except (OSError, RuntimeError, ValueError) as error:
        return [f"manifest: {error}"]

    require(type(manifest.get("schema_version")) is int and manifest["schema_version"] == 1,
            "manifest", "schema_version must be 1")
    require(manifest.get("pack_id") == "armoury-v1", "manifest", "pack_id must be armoury-v1")
    require(type(manifest.get("expected_asset_count")) is int and manifest["expected_asset_count"] == 48,
            "manifest", "expected_asset_count must be 48")
    approval = manifest.get("approval")
    if not isinstance(approval, dict):
        problems.append("approval: must be an object")
        approval = {}
    for key, expected in (("id", "AD-032"), ("date", "2026-09-23"), ("scope", "artwork")):
        require(approval.get(key) == expected, "approval", f"{key} must be {expected}")

    stores: dict[str, Path] = {}
    store_rows = manifest.get("asset_stores")
    if not isinstance(store_rows, list) or not store_rows:
        problems.append("asset_stores: must be a non-empty list")
        store_rows = []
    for store in store_rows:
        if not isinstance(store, dict):
            problems.append("asset_stores: each store must be an object")
            continue
        store_id = store.get("store_id")
        if not isinstance(store_id, str) or not store_id:
            problems.append("asset_stores: store_id must be a non-empty string")
            continue
        if store_id in stores:
            problems.append(f"store {store_id}: duplicate store_id")
            continue
        require(store.get("type") == "directory", f"store {store_id}", "type must be directory")
        try:
            stores[store_id] = contained_path(root, store.get("base_path"), directory=True)
        except (OSError, RuntimeError, ValueError) as error:
            problems.append(f"store {store_id}: {error}")

    sets: dict[str, dict] = {}
    set_rows = manifest.get("art_sets")
    if not isinstance(set_rows, list):
        problems.append("art_sets: must be a list")
        set_rows = []
    require(len(set_rows) == 6, "art_sets", "must declare six sets")
    for art_set in set_rows:
        if not isinstance(art_set, dict):
            problems.append("art_sets: each set must be an object")
            continue
        set_id = art_set.get("set_id")
        if not isinstance(set_id, str) or not ASSET_ID.fullmatch(set_id):
            problems.append("art_sets: set_id must be snake_case")
            continue
        if set_id in sets:
            problems.append(f"set {set_id}: duplicate set_id")
            continue
        sets[set_id] = art_set
        require(isinstance(art_set.get("name"), str) and bool(art_set["name"].strip()),
                f"set {set_id}", "name must be non-empty")
        require(art_set.get("slots") == list(SLOTS), f"set {set_id}", "slots must be head/body/legs/hands/feet in order")
    require(Counter(str(row.get("theme")) for row in sets.values()) == {"Strength": 2, "Prayer": 2, "Endurance": 2},
            "art_sets", "must have two sets each for Strength, Prayer and Endurance")

    assets = manifest.get("assets")
    if not isinstance(assets, list):
        return problems + ["assets: must be a list"]
    require(len(assets) == 48, "assets", "must contain exactly 48 entries")
    ids: list[str] = []
    set_slots: dict[str, list[str | None]] = {set_id: [] for set_id in sets}
    valid_rows: list[dict] = []
    for index, asset in enumerate(assets):
        context = f"asset {index + 1}"
        if not isinstance(asset, dict):
            problems.append(f"{context}: must be an object")
            continue
        missing = ASSET_FIELDS - asset.keys()
        require(not missing, context, "missing fields: " + ", ".join(sorted(missing)))
        asset_id = asset.get("asset_id")
        if not isinstance(asset_id, str) or not ASSET_ID.fullmatch(asset_id):
            problems.append(f"{context}: asset_id must be snake_case")
            continue
        context = asset_id
        ids.append(asset_id)
        valid_rows.append(asset)
        for key in ("display_name", "art_category"):
            require(isinstance(asset.get(key), str) and bool(asset[key].strip()), context, f"{key} must be non-empty")
        slot = asset.get("equipment_slot")
        require(slot is None or isinstance(slot, str) and slot in WORN_SLOTS, context, "equipment_slot must be null or a WornSlot")
        set_id = asset.get("art_set_id")
        if set_id is not None:
            if not isinstance(set_id, str) or set_id not in sets:
                problems.append(f"{context}: art_set_id is not declared")
            else:
                set_slots[set_id].append(slot if isinstance(slot, str) else None)
                require(asset.get("theme") == sets[set_id].get("theme"), context, "theme differs from its art set")
        else:
            require(asset.get("theme") is None or isinstance(asset.get("theme"), str), context, "theme must be null or text")
        require(asset.get("game_item_id") is None, context, "game_item_id must remain null; these assets are not registered game items")
        require(asset.get("runtime_ready") is False, context, "runtime_ready must be false")
        require(asset.get("approval_id") == "AD-032", context, "approval_id must be AD-032")
        require(asset.get("approval_status") == "approved", context, "approval_status must be approved")
        require(asset.get("mime_type") == "image/png", context, "mime_type must be image/png")
        require(asset.get("source_design_status") in ("existing-concept", "new-proposed-art"), context, "invalid source_design_status")
        for key in ("source_image", "source_prompt"):
            try:
                relative_path(asset.get(key))
            except ValueError as error:
                problems.append(f"{context}: {key} {error}")
        for key in ("sha256", "prompt_sha256"):
            require(isinstance(asset.get(key), str) and bool(SHA256.fullmatch(asset[key])), context, f"{key} must be lowercase SHA-256")
        for key in ("byte_length", "width", "height"):
            require(type(asset.get(key)) is int and asset[key] > 0, context, f"{key} must be a positive integer")
        store_id = asset.get("store_id")
        if not isinstance(store_id, str) or store_id not in stores:
            problems.append(f"{context}: store_id has no valid directory store")
            continue
        for field, suffix, digest_key in (("object_key", ".png", "sha256"), ("prompt_key", ".prompt.txt", "prompt_sha256")):
            require(asset.get(field) == f"images/{asset_id}{suffix}", context, f"{field} must be images/{asset_id}{suffix}")
            try:
                path = contained_path(stores[store_id], asset.get(field))
                digest, size, header = file_digest(path)
                require(digest == asset.get(digest_key), context, f"{field} SHA-256 mismatch")
                if field == "object_key":
                    require(size == asset.get("byte_length"), context, "PNG byte_length mismatch")
                    require(png_dimensions(header) == (asset.get("width"), asset.get("height")), context, "PNG IHDR dimensions mismatch")
                else:
                    require(size > 0, context, "prompt file must be non-empty")
            except (OSError, RuntimeError, ValueError) as error:
                problems.append(f"{context}: {field}: {error}")

    require(len(ids) == len(set(ids)), "assets", "asset_id values must be unique")
    require(ids == sorted(ids), "assets", "entries must be sorted by asset_id")
    for set_id, slots in set_slots.items():
        require(Counter(slots) == Counter(SLOTS), f"set {set_id}", "must contain exactly one asset for each of head/body/legs/hands/feet")

    try:
        csv_path = contained_path(root, "catalogue.csv")
        with csv_path.open(encoding="utf-8", newline="") as handle:
            reader = csv.DictReader(handle)
            require(reader.fieldnames == list(CSV_COLUMNS), "catalogue.csv", "columns or column order differ from the manifest contract")
            csv_rows = list(reader)
        expected = [{key: csv_value(asset.get(key)) for key in CSV_COLUMNS} for asset in valid_rows]
        require(len(csv_rows) == 48, "catalogue.csv", "must contain 48 rows")
        require(csv_rows == expected, "catalogue.csv", "rows differ from sorted manifest values; null must be empty and false must be 0")
    except (OSError, RuntimeError, ValueError, csv.Error) as error:
        problems.append(f"catalogue.csv: {error}")
    return problems


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--package", type=Path, default=DEFAULT_PACKAGE,
                        help="package directory (defaults to the repository's approved armoury-v1 pack)")
    args = parser.parse_args()
    problems = check(args.package)
    if problems:
        for problem in problems:
            print(f"FAIL {problem}", file=sys.stderr)
        print(f"Approved item assets: {len(problems)} problem(s).", file=sys.stderr)
        return 1
    print("Approved item assets: PASS — 48 images and prompts, six complete sets, contained paths, hashes, PNG headers and CSV verified.")
    print(f"Package: {args.package.resolve()}")
    print("Artwork approval only; no registered game items or runtime readiness asserted.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
