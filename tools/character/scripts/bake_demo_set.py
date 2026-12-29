"""Bakes the five demo appearances for both profiles and copies the result
into `app/sources/iOS/Resources/Bakes/`, with an `index.json` the Swift side reads
(design "Demo set", plan Task 7).

    .venv/bin/python tools/character/scripts/bake_demo_set.py

`index.json`'s shape matches `BakeIndex`/`BakeIndex.Entry` in
`app/sources/Shared/Avatar/BakeStore.swift` exactly (that Decodable was designed
before this writer existed, so this follows it rather than the other way
round): top level `schema`/`default_bake_id`/`bakes` (a map keyed by bake
id, not a list), each entry `appearance_key`/`profile_id`/
`body_fingerprint`/`clips_fingerprint`/`worn_fingerprints` (by slot id)/
`camp_fingerprints` (by prop id)/`profile_sha256`. Bake folders land at
`Bakes/<bake_id>/{atlas.json,sheet_0.png,sheet_1.png,...}` (one sheet file
per page, M5), matching how `BundledBakeStore` resolves them.

Journey bakes are the expensive ones (Gate 1's target: under a minute
per key on this machine); this script reports each bake's wall time and
sprite count and does not silently shrink a profile if one runs long -- it
bakes with every core (`--jobs`, default `os.cpu_count()`) instead.
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools" / "character"))

from ironroad_character import contract  # noqa: E402
from ironroad_bake import bake as bake_mod  # noqa: E402
from ironroad_bake import profile as profile_mod  # noqa: E402

APPEARANCE_IDS = ("preview", "preview_tunic", "appendix_a", "novice", "veteran")
PROFILE_IDS = ("journey", "equipment")


def _count_sprites(atlas_dict: dict) -> int:
    n = 0
    for clip_entry in atlas_dict["clips"]:
        for frames in clip_entry["frames_by_yaw"].values():
            for frame_entry in frames:
                if frame_entry["character"] is not None:
                    n += 1
                if frame_entry["props"] is not None:
                    n += 1
    return n


def _fingerprints_for_worn(repo_root: Path, worn: dict) -> dict:
    """`{slot_id: fingerprint}` for every occupied §2.8 slot in `worn` (BakeIndex.Entry's
    `worn_fingerprints`, keyed by slot id -- an empty `worn` gives `{}`, matching `preview.json`)."""
    return {slot: bake_mod._fingerprint(bake_mod._item_manifest_path(repo_root, item_id)) for slot, item_id in worn.items() if item_id}


def _camp_fingerprints(repo_root: Path) -> dict:
    """`{prop_id: fingerprint}` for every §2.14 camp prop, in the shape `BakeIndex.Entry`'s
    `camp_fingerprints` wants (a map keyed by prop id, not the plan's original ordered list)."""
    return {p.id: bake_mod._fingerprint(bake_mod._item_manifest_path(repo_root, p.id)) for p in contract.CAMP_PROPS}


def build_entry(repo_root: Path, appearance_key: str, profile_id: str, worn: dict, profile_sha256: str, body_fp: str, clips_fp: str, camp_fps: dict) -> dict:
    """One `BakeIndex.Entry` (see the Swift `CodingKeys` quoted in this module's and the test's
    docstrings): every field name here is one of those keys, none renamed or added."""
    return {
        "appearance_key": appearance_key,
        "profile_id": profile_id,
        "body_fingerprint": body_fp,
        "clips_fingerprint": clips_fp,
        "worn_fingerprints": _fingerprints_for_worn(repo_root, worn),
        "camp_fingerprints": dict(camp_fps),
        "profile_sha256": profile_sha256,
    }


def build_index(bakes: dict[str, dict], default_bake_id: str | None) -> dict:
    """The top-level `BakeIndex`: `schema`, `default_bake_id`, `bakes` (a map keyed by bake id)."""
    return {"schema": 1, "default_bake_id": default_bake_id, "bakes": bakes}


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--jobs", type=int, default=os.cpu_count() or 1, help="Worker processes per bake (default: os.cpu_count())")
    args = parser.parse_args(argv)

    bakes_root = ROOT / "design" / "assets" / "character" / "bakes"
    dest_root = ROOT / "app/sources" / "iOS" / "Resources" / "Bakes"
    dest_root.mkdir(parents=True, exist_ok=True)

    body_fp = bake_mod._fingerprint(ROOT / "design" / "assets" / "character" / "body" / "base_body.manifest.json")
    clips_fp = bake_mod._fingerprint(ROOT / "design" / "assets" / "character" / "body" / "clips.manifest.json")
    camp_fps = _camp_fingerprints(ROOT)

    bakes_map: dict[str, dict] = {}
    default_bake_id: str | None = None
    over_a_minute = []

    for appearance_id in APPEARANCE_IDS:
        appearance_path = ROOT / "design" / "assets" / "character" / "appearances" / f"{appearance_id}.json"
        appearance_input = json.loads(appearance_path.read_text(encoding="utf-8"))
        worn = appearance_input.get("worn", {}) or {}

        for profile_id in PROFILE_IDS:
            profile_path = ROOT / "design" / "assets" / "character" / "profiles" / f"{profile_id}.json"
            start = time.perf_counter()
            out_dir = bake_mod.bake(appearance_path, profile_path, out_root=bakes_root, jobs=args.jobs)
            elapsed = time.perf_counter() - start

            atlas_dict = json.loads((out_dir / "atlas.json").read_text())
            bake_id = atlas_dict["bake_id"]
            n_sprites = _count_sprites(atlas_dict)
            per_sprite_ms = (elapsed / n_sprites * 1000.0) if n_sprites else 0.0
            print(
                f"{appearance_id} x {profile_id}: bake_id={bake_id} "
                f"elapsed={elapsed:.1f}s sprites={n_sprites} ({per_sprite_ms:.1f} ms/sprite) -> {out_dir}",
                flush=True,
            )
            if profile_id == "journey" and elapsed > 60.0:
                over_a_minute.append((appearance_id, profile_id, elapsed, per_sprite_ms))

            dest_dir = dest_root / bake_id
            dest_dir.mkdir(parents=True, exist_ok=True)
            shutil.copy2(out_dir / "atlas.json", dest_dir / "atlas.json")
            # M5: one file per page, named by atlas["sheets"], not a single
            # hard-coded "sheet.png" (stale since bake.py started paging).
            for sheet_meta in atlas_dict["sheets"]:
                shutil.copy2(out_dir / sheet_meta["file"], dest_dir / sheet_meta["file"])

            profile_sha256 = profile_mod.load_profile(profile_path).sha256
            bakes_map[bake_id] = build_entry(ROOT, atlas_dict["appearance_key"], profile_id, worn, profile_sha256, body_fp, clips_fp, camp_fps)

            # The tunic journey bake is the bundle's default and one of the three
            # bakes committed (see .gitignore): a garment on the map is the
            # better fallback than the bare body.
            if appearance_id == "preview_tunic" and profile_id == "journey":
                default_bake_id = bake_id

    index = build_index(bakes_map, default_bake_id)
    index_path = dest_root / "index.json"
    index_path.write_text(json.dumps(index, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(f"wrote {index_path} ({len(bakes_map)} bakes)", flush=True)

    if over_a_minute:
        print("\nJourney bakes over Gate 1's minute (not silently shrunk):", flush=True)
        for appearance_id, profile_id, elapsed, per_sprite_ms in over_a_minute:
            print(f"  {appearance_id} x {profile_id}: {elapsed:.1f}s ({per_sprite_ms:.1f} ms/sprite)", flush=True)

    return 0


if __name__ == "__main__":
    sys.exit(main())
