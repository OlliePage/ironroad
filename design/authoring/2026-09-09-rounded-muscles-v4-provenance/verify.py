"""Verify preserved bytes and links without importing historical author code."""

from __future__ import annotations

import hashlib
import json
from pathlib import Path
import re
import struct
from urllib.parse import unquote, urlsplit


def main() -> None:
    directory = Path(__file__).resolve().parent
    root = directory.parents[2]
    manifest = json.loads((directory / "preservation.json").read_text())
    assert manifest["source_head"] == "ccfd98755eea4a211495464e15c1f857dc77f983"
    assert len(manifest["files"]) == 57
    total = 0
    mapped = {}
    for entry in manifest["files"]:
        path = root / entry["preserved_path"]
        assert path.is_relative_to(root)
        content = path.read_bytes()
        assert len(content) == entry["bytes"], path
        assert hashlib.sha256(content).hexdigest() == entry["sha256"], path
        assert entry["original_path"] not in mapped
        mapped[entry["original_path"]] = path
        total += len(content)
    assert total == manifest["copied_source_bytes"] <= manifest["copy_budget_bytes"]
    # Exact inherited v4 INPUTS: these records are actively read by input_hashes.
    author_inputs = {
        "tools/character/blender/lower_muscle_sculpt_v4.py",
        "tools/character/blender/lower_muscle_sculpt_v3.py",
        "tools/character/blender/lower_muscle_sculpt.py",
        "tools/character/blender/lower_muscle_study.py",
        "tools/character/blender/body.py",
        "tools/character/blender/_rig.py",
        "tools/character/ironroad_character/contract.py",
        "tools/character/ironroad_character/gltf.py",
        "tools/character/ironroad_character/mathutil.py",
        "tools/character/ironroad_character/appearance.py",
        "design/style/character.png",
        "design/authoring/2026-09-08-lower-muscles-v2/muscles.source.glb",
        "design/authoring/2026-09-08-lower-muscles-v2/study.json",
        "design/authoring/2026-09-09-lower-muscles-v3/muscles.source.glb",
        "design/authoring/2026-09-09-lower-muscles-v3/study.json",
    }
    assert author_inputs <= mapped.keys(), author_inputs - mapped.keys()
    package = root / "design/authoring/2026-09-09-rounded-muscles-v4"
    recorded_inputs = json.loads((package / "study.json").read_text())["authoring"]["inputs"]
    assert recorded_inputs.keys() == author_inputs
    for original, expected in recorded_inputs.items():
        assert hashlib.sha256(mapped[original].read_bytes()).hexdigest() == expected, original
    package_entries = [e for e in manifest["files"] if e["role"] == "unchanged-v4-package"]
    assert len(package_entries) == manifest["package_files"] == 33
    assert {p.resolve() for p in package.rglob("*") if p.is_file()} == {
        (root / e["preserved_path"]).resolve() for e in package_entries
    }
    approval = (package / "approval.md").read_text()
    pins = re.findall(
        r"\| `([^`]+)`(?: \(repository-relative\))? \| `([0-9a-f]{64})` \|",
        approval,
    )
    assert len(pins) == 7
    for original, expected in pins:
        original = original if original.startswith("tools/") else str(package.relative_to(root) / original)
        assert hashlib.sha256(mapped[original].read_bytes()).hexdigest() == expected, original
    source = (package / "muscles.source.glb").read_bytes()
    json_length = struct.unpack_from("<I", source, 12)[0]
    document = json.loads(source[20 : 20 + json_length])
    assert len(document["skins"][0]["joints"]) == 26
    assert document["meshes"][0]["extras"]["targetNames"] == [
        "ir_mass_upper", "ir_mass_lower", "ir_lean", "src_corner_upper_lean",
        "src_corner_lower_lean", "artist_leg_quads", "artist_leg_hamstrings",
        "artist_leg_glutes", "artist_leg_calves",
    ]
    documents = list(package.rglob("*.md")) + list(package.rglob("*.html"))
    documents += [directory / "README.md", package.parent / "2026-09-09-lower-muscles-v3/index.html"]
    links = 0
    for path in documents:
        content = path.read_text()
        targets = re.findall(r"(?:src|href)=[\"']([^\"']+)", content)
        targets += re.findall(r"\]\(([^)]+)\)", content)
        for target in targets:
            parsed = urlsplit(target)
            if parsed.scheme or not parsed.path:
                continue
            resolved = (path.parent / unquote(parsed.path)).resolve()
            assert resolved.is_relative_to(root) and resolved.exists(), (path, target)
            links += 1
    print(f"Preservation: 57 files / {total:,} bytes; 15 author inputs; 7 approval pins; 26 joints / 9 targets; {links} local links pass.")


if __name__ == "__main__":
    main()
