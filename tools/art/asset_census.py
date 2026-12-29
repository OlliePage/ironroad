#!/usr/bin/env python3
"""Recompute a pinned Git/source asset census without live data or artwork copies."""

from __future__ import annotations

import argparse
from collections import Counter
import csv
import hashlib
import io
import json
from pathlib import Path, PurePosixPath
import posixpath
import re
import sqlite3
import subprocess


BASELINE = "244250e0eb31e10862acdc63a2d83de0f6aec8d6"
OUTPUT = "docs/art/2026-10-15-asset-census"
LEGACY_MEDIA = {".ttf", ".png", ".glb", ".svg", ".gif", ".mov", ".mp4"}
MEDIA = LEGACY_MEDIA | {".jpg", ".jpeg", ".pdf", ".usdz", ".gltf", ".obj", ".fbx", ".webp", ".heic",
                        ".wav", ".mp3", ".m4a", ".aac", ".flac", ".ogg"}


def is_media(path):
    return PurePosixPath(path).suffix.lower() in MEDIA


def exercise_mapping(source):
    pairs = re.findall(r'"([^"\n]+)"\s*:\s*"(Exercise[^"\n]+)"', source)
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f"Duplicate exercise ID: {key}")
        result[key] = value
    return result


def native_rows(paths, read):
    known = set(paths)
    rows = []
    for path in sorted(known):
        parent = PurePosixPath(path).parent
        if ".xcassets/" not in path or not path.endswith("/Contents.json") or parent.suffix not in {".imageset", ".appiconset", ".symbolset"}:
            continue
        document = json.loads(read(path))
        files = []
        for image in document.get("images", []) + document.get("symbols", []):
            if not image.get("filename"):
                continue
            resource = str(parent / image["filename"])
            if resource not in known:
                raise ValueError(f"Missing native resource: {resource}")
            files.append(resource)
        rows.append({"asset_name": parent.stem, "catalogue_path": path,
                     "asset_type": parent.suffix[1:], "files": ";".join(sorted(set(files)))})
    return rows


def read_items(content):
    """Only the supplied bundled Git bytes enter this isolated connection."""
    before = hashlib.sha256(content).digest()
    connection = sqlite3.connect(":memory:")
    try:
        connection.deserialize(content)
        connection.execute("PRAGMA query_only=ON")
        connection.execute("PRAGMA trusted_schema=OFF")

        def authorise(action, first, _second, _database, _trigger):
            if action == sqlite3.SQLITE_READ:
                return sqlite3.SQLITE_OK if first in {"item", "sqlite_master", "sqlite_schema"} else sqlite3.SQLITE_DENY
            return sqlite3.SQLITE_OK if action in {sqlite3.SQLITE_SELECT, sqlite3.SQLITE_FUNCTION} else sqlite3.SQLITE_DENY

        connection.set_authorizer(authorise)
        schema = connection.execute("SELECT type FROM sqlite_schema WHERE name = 'item'").fetchone()
        if schema != ("table",):
            raise ValueError("Bundled item input must be a static table")
        connection.row_factory = sqlite3.Row
        rows = [dict(row) for row in connection.execute(
            "SELECT id, position, name, kind, asset_name FROM item ORDER BY id")]
        if hashlib.sha256(content).digest() != before:
            raise ValueError("Bundled source bytes changed")
        return rows
    finally:
        connection.close()


def item_coverage(items, native_names, overrides):
    resolved = {item["id"]: overrides.get(item["id"], item["asset_name"]) for item in items}
    uses = Counter(resolved.values())
    return [{"item_id": item["id"], "name": item["name"], "kind": item["kind"],
             "catalogue_asset": item["asset_name"], "resolved_asset": resolved[item["id"]],
             "resolution": "explicit_override" if item["id"] in overrides else "catalogue_asset",
             "native_present": resolved[item["id"]] in native_names,
             "reuse_count": uses[resolved[item["id"]]]} for item in sorted(items, key=lambda row: row["id"])]


def verify_pin(read, path, expected):
    if hashlib.sha256(read(path)).hexdigest() != expected:
        raise ValueError(f"Hash mismatch: {path}")
    return 1


def classify_path(path, statuses):
    if path in statuses:
        return statuses[path]
    if "-provenance/source-tree/" in path or "/rejected" in path or "/archive/" in path:
        return "archival_source"
    if path.startswith("app/sources/") and ".xcassets/" in path:
        return "native_derivative_approval_not_joined"
    if path.startswith("design/reviews/"):
        return "review_evidence_not_runtime_proof"
    if path.startswith("design/concepts/"):
        return "candidate_or_historical_evidence"
    return "other_tracked_media"


def csv_bytes(rows, fields):
    output = io.StringIO(newline="")
    writer = csv.DictWriter(output, fieldnames=fields, lineterminator="\n")
    writer.writeheader()
    writer.writerows(sorted(rows, key=lambda row: tuple(str(row.get(field, "")) for field in fields)))
    return output.getvalue().encode()


def compare_outputs(expected, actual):
    return sorted(name for name in set(expected) | set(actual) if expected.get(name) != actual.get(name))


def json_bytes(value):
    return (json.dumps(value, indent=2, sort_keys=True, ensure_ascii=False) + "\n").encode()


class GitSource:
    """Stream hashes by immutable blob; retain no media cache or diagnostic copy."""
    def __init__(self, root, ref):
        self.root = root
        self.ref = subprocess.check_output(["git", "rev-parse", "--verify", ref + "^{commit}"], cwd=root).decode().strip()
        self.tree = {}
        listing = subprocess.check_output(["git", "ls-tree", "-r", "-l", "-z", self.ref], cwd=root)
        for entry in listing.split(b"\0"):
            if not entry:
                continue
            metadata, path = entry.split(b"\t", 1)
            mode, kind, oid, size = metadata.decode().split()
            if kind == "blob":
                self.tree[path.decode()] = {"mode": mode, "oid": oid, "bytes": int(size)}
        self.process = subprocess.Popen(["git", "cat-file", "--batch"], cwd=root, stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        self.stats = {}

    def close(self):
        self.process.stdin.close()
        self.process.stdout.close()
        if self.process.wait() != 0:
            raise ValueError("Git blob reader failed")

    def chunks(self, path):
        oid = self.tree[path]["oid"]
        self.process.stdin.write((oid + "\n").encode())
        self.process.stdin.flush()
        header = self.process.stdout.readline().decode().split()
        if len(header) != 3 or header[0] != oid or header[1] != "blob":
            raise ValueError(f"Invalid Git blob response: {path}")
        remaining = int(header[2])
        while remaining:
            chunk = self.process.stdout.read(min(1_048_576, remaining))
            if not chunk:
                raise ValueError(f"Truncated Git blob: {path}")
            remaining -= len(chunk)
            yield chunk
        if self.process.stdout.read(1) != b"\n":
            raise ValueError("Invalid Git blob delimiter")

    def read(self, path):
        return b"".join(self.chunks(path))

    def measure(self, path):
        oid = self.tree[path]["oid"]
        if oid not in self.stats:
            digest = hashlib.sha256()
            prefix = b""
            for chunk in self.chunks(path):
                digest.update(chunk)
                prefix = (prefix + chunk[:24])[:24]
            width = height = ""
            if prefix[:8] == b"\x89PNG\r\n\x1a\n" and len(prefix) >= 24:
                width, height = int.from_bytes(prefix[16:20], "big"), int.from_bytes(prefix[20:24], "big")
            self.stats[oid] = {"sha256": digest.hexdigest(), "width": width, "height": height}
        return self.stats[oid]


def project_scopes(source):
    """Read XcodeGen's explicit source paths/excludes, not compiled target proof."""
    scopes = []
    target = None
    in_targets = in_sources = excluding = False
    current = None
    for line in source.splitlines():
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        if line == "targets:":
            in_targets = True
            continue
        if not in_targets:
            continue
        match = re.fullmatch(r"  ([A-Za-z0-9_]+):", line)
        if match:
            target, in_sources = match[1], False
        elif re.fullmatch(r"    sources:", line):
            in_sources = True
        elif line.startswith("    ") and not line.startswith("      "):
            in_sources = False
        if not in_sources:
            continue
        match = re.fullmatch(r"      - path: (.+)", line)
        if match:
            # The project names its files from its own folder.
            path = match[1].strip('\"\'')
            current = {"target": target, "path": path[3:] if path.startswith("../") else "app/" + path, "excludes": []}
            scopes.append(current)
            excluding = False
        elif line.strip() == "excludes:":
            excluding = True
        elif excluding and line.startswith("          - "):
            current["excludes"].append(line.strip()[2:])
    return scopes


def declared_targets(path, scopes):
    targets = set()
    for entry in scopes:
        prefix = entry["path"].rstrip("/")
        if path != prefix and not path.startswith(prefix + "/"):
            continue
        relative = path[len(prefix):].lstrip("/")
        if not any(relative == excluded or relative.startswith(excluded.rstrip("/") + "/") for excluded in entry["excludes"]):
            targets.add(entry["target"])
    return ";".join(sorted(targets))


def build(root, ref, baseline, date):
    source, old = GitSource(root, ref), GitSource(root, baseline)
    try:
        outputs, historical = {}, []
        for path in sorted(old.tree):
            if not (path.startswith("docs/art/2026-09-23-asset-inventory/") or path == "docs/superpowers/plans/2026-09-23-game-asset-production.md"):
                continue
            name = PurePosixPath(path).name + (".historical.txt" if path.endswith(".md") else "")
            destination = "baseline/" + name
            content = old.read(path)
            outputs[destination] = content
            historical.append({"original_path": path, "preserved_path": destination, "bytes": len(content),
                               "sha256": hashlib.sha256(content).hexdigest(), "git_blob": old.tree[path]["oid"], "status": "inactive_dated_baseline"})
        if len(historical) != 10 or sum(row["bytes"] for row in historical) != 220_934:
            raise ValueError("Unexpected historical baseline scope")
        outputs["baseline-provenance.json"] = json_bytes({"source_commit": old.ref, "files": historical})
        native = native_rows(source.tree, source.read)
        scopes = project_scopes(source.read("app/project.yml").decode())
        for row in native:
            row["declared_targets"] = declared_targets(row["catalogue_path"], scopes)
            row["qualification"] = "source_declaration_only_not_native_build"
        names = {row["asset_name"] for row in native}
        content_path = "game/content/ironroad-content.sqlite"
        content = source.read(content_path)
        content_hash = hashlib.sha256(content).hexdigest()
        items = read_items(content)
        if source.measure(content_path)["sha256"] != content_hash:
            raise ValueError("Bundled source changed while querying")
        artwork = source.read("app/sources/Shared/ItemArtwork.swift").decode()
        overrides = dict(re.findall(r'case "([^"\n]+)": name = "([^"\n]+)"', artwork))
        if 'case "road_amulet": name = EquipmentArtAsset.roadAmulet.assetName' not in artwork or 'self == .roadAmulet ? "Item_road_amulet_compact"' not in artwork:
            raise ValueError("Unrecognised amulet resolver; review before regenerating")
        overrides["road_amulet"] = "Item_road_amulet_compact"
        item_rows = item_coverage(items, names, overrides)
        mapping = exercise_mapping(source.read("app/sources/Shared/ExercisePicture.swift").decode())
        missing = set(mapping.values()) - names
        if missing:
            raise ValueError(f"Missing exercise native names: {sorted(missing)}")
        statuses, pins = {}, []

        def pin(path, expected, status, basis):
            actual = source.measure(path)["sha256"]
            if actual != expected:
                raise ValueError(f"Hash mismatch: {path}")
            statuses[path] = status
            pins.append({"path": path, "sha256": actual, "status": status, "basis": basis})

        for pack in ("reward-potions-v1", "reward-fragments-v1", "equipment-pilot-v2", "armoury-runtime-v1"):
            pack_path = "design/items/approved/" + pack
            manifest = json.loads(source.read(pack_path + "/manifest.json"))
            for asset in manifest["assets"]:
                path = posixpath.normpath(pack_path + "/" + asset["source"])
                pin(path, asset["source_sha256"], "approved_source", pack + ": selected source only")
            exports_path = pack_path + "/runtime-exports.json"
            if exports_path in source.tree:
                for export in json.loads(source.read(exports_path))["exports"]:
                    for path in sorted(source.tree):
                        if path.startswith("app/sources/") and ".xcassets/" in path and path.endswith("/" + export["file"]):
                            pin(path, export["sha256"], "approved_native_derivative", pack + ": exact derivative hash; not device proof")
        lift_manifest = json.loads(source.read("docs/art/2026-09-28-approved-lift-art.json"))
        for lift in lift_manifest["lifts"]:
            pin(lift["runtime_path"], lift.get("runtime_sha256", lift["reviewed_icon_sha256"]),
                "provisionally_accepted_lift_native", "AD-036 accepts known visual flaws; not an anatomy pass")
        reward_provenance = json.loads(source.read("docs/art/2026-10-15-reward-candidate-preservation/provenance.json"))
        for selected in reward_provenance["selectedMasterMatches"]:
            pin(selected["candidate"], selected["sha256"], "selected_candidate_duplicate", "#398 exact selected candidate/master lineage")
            if source.measure(selected["approvedMaster"])["sha256"] != selected["sha256"]:
                raise ValueError("Selected reward master diverged")
        for manifest_path, status in (
            ("design/authoring/2026-09-09-rounded-muscles-v4-provenance/preservation.json", "preserved_character_source_not_runtime_approval"),
            ("design/concepts/records/exercises/held-candidates-2026-10-15/preservation.json", "QA HOLD"),
        ):
            manifest = json.loads(source.read(manifest_path))
            for entry in manifest["files"]:
                pin(entry["preserved_path"], entry["sha256"], status, manifest_path)
        visual_path = "design/style/approved-visuals.json"
        visual = json.loads(source.read(visual_path))
        for approved in visual.get("approvedAssets", []):
            for entry in approved.get("files", []):
                pin(entry["path"], entry["sha256"], "approved_visual_reference", visual_path)
        media = []
        for path, entry in sorted(source.tree.items()):
            if is_media(path):
                media.append({"path": path, "extension": PurePosixPath(path).suffix.lower(), "bytes": entry["bytes"],
                              **source.measure(path), "status": classify_path(path, statuses)})
        exercise_rows = [{"template_id": key, "asset_name": value, "native_present": value in names,
                          "AD036_manifest_member": value in {lift["asset_name"] for lift in lift_manifest["lifts"]},
                          "qualification": "source_mapping_only"} for key, value in sorted(mapping.items())]
        baseline_counts = json.loads(old.read("docs/art/2026-09-23-asset-inventory/census.json"))
        census = {
            "version": 1, "date": date, "source_commit": source.ref, "baseline_pr_head": old.ref,
            "bundled_catalogue": {"path": content_path, "git_blob": source.tree[content_path]["oid"], "bytes": len(content),
                                  "sha256": content_hash, "mode": "exact Git blob deserialised in memory; query_only ON; trusted_schema OFF; SELECT static item table only; bytes unchanged"},
            "counts": {"media_paths": len(media), "media_bytes": sum(row["bytes"] for row in media),
                       "unique_media_sha256": len({row["sha256"] for row in media}), "native_entries": len(native),
                       "native_unique_names": len(names), "registered_items": len(items),
                       "items_with_native_name": sum(row["native_present"] for row in item_rows),
                       "items_without_native_name": sum(not row["native_present"] for row in item_rows),
                       "exercise_id_mappings": len(mapping), "exercise_unique_assets": len(set(mapping.values())),
                       "AD036_lift_rows": len(lift_manifest["lifts"]), "verified_pin_rows": len(pins),
                       "registered_species_source": len(re.findall(r"\bSpecies\(", source.read("game/sources/IronroadCore/SpeciesRegistry.swift").decode()))},
            "media_scope": {"current_extensions": sorted(MEDIA), "legacy_extensions": sorted(LEGACY_MEDIA),
                            "current_legacy_scope_paths": sum(row["extension"] in LEGACY_MEDIA for row in media),
                            "current_legacy_scope_bytes": sum(row["bytes"] for row in media if row["extension"] in LEGACY_MEDIA),
                            "current_legacy_scope_unique_sha256": len({row["sha256"] for row in media if row["extension"] in LEGACY_MEDIA}),
                            "extensions_present": dict(sorted(Counter(row["extension"] for row in media).items())),
                            "dimension_scope": "PNG IHDR only; blank for other formats"},
            "native_by_catalogue": dict(sorted(Counter(next(p for p in row["catalogue_path"].split("/") if p.endswith(".xcassets")) for row in native).items())),
            "items_by_kind": dict(sorted(Counter(item["kind"] for item in items).items())),
            "baseline_counts": baseline_counts,
            "limits": ["Tracked bundled catalogue is source content, not a deployed/account database.",
                       "Native names/files and project source scopes do not prove compilation, Release exposure or physical presentation.",
                       "QA HOLD preservation does not approve art; AD-036 remains provisional appearance acceptance with known flaws.",
                       "Unjoined approval/provenance is unknown, not a new art commission or rejection.",
                       "Original dirty historical worktree is untouched; active plan supersedes retired proposal only."],
        }
        outputs["census.json"] = json_bytes(census)
        for filename, rows, fields in (
            ("media.csv", media, ["path", "extension", "status", "bytes", "sha256", "width", "height"]),
            ("native.csv", native, ["catalogue_path", "asset_name", "asset_type", "files", "declared_targets", "qualification"]),
            ("items.csv", item_rows, ["item_id", "name", "kind", "catalogue_asset", "resolved_asset", "resolution", "native_present", "reuse_count"]),
            ("exercises.csv", exercise_rows, ["template_id", "asset_name", "native_present", "AD036_manifest_member", "qualification"]),
            ("hash-evidence.csv", pins, ["path", "sha256", "status", "basis"]),
        ):
            outputs[filename] = csv_bytes(rows, fields)
        if sum(map(len, outputs.values())) > 2 * 1024 * 1024:
            raise ValueError("Generated census exceeds 2 MiB scope")
        return outputs
    finally:
        source.close()
        old.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ref", help="Immutable source commit; defaults to saved census source")
    parser.add_argument("--baseline", default=BASELINE)
    parser.add_argument("--date", help="Fixed census date; defaults to saved date")
    parser.add_argument("--output", default=OUTPUT)
    parser.add_argument("--check", action="store_true", help="Recompute without writes")
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[2]
    destination = (root / args.output).resolve()
    if not destination.is_relative_to(root):
        parser.error("Output must stay inside this repository")
    saved = json.loads((destination / "census.json").read_text()) if (destination / "census.json").exists() else {}
    ref, date = args.ref or saved.get("source_commit"), args.date or saved.get("date")
    if not ref or not date or not re.fullmatch(r"\d{4}-\d{2}-\d{2}", date):
        parser.error("First census needs --ref and a fixed --date")
    outputs = build(root, ref, args.baseline, date)
    if args.check:
        managed = {path.relative_to(destination).as_posix() for path in destination.rglob("*")
                   if path.is_file() and (path.is_relative_to(destination / "baseline")
                                         or path.suffix == ".csv"
                                         or path.name in {"census.json", "baseline-provenance.json"})}
        actual = {name: (destination / name).read_bytes() for name in managed}
        differences = compare_outputs(outputs, actual)
        if differences:
            print("Census differs: " + ", ".join(differences))
            return 1
        print(f"Census check: {len(outputs)} pinned outputs / {sum(map(len, outputs.values())):,} bytes match; no writes.")
    else:
        for name, content in outputs.items():
            path = destination / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(content)
        print(f"Census generated: {len(outputs)} outputs / {sum(map(len, outputs.values())):,} bytes; no media copies.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
