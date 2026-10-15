#!/usr/bin/env python3
"""Read-only integrity check of PR #303 inputs; never imports legacy sources."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path, PurePosixPath
import re
import stat


SOURCE_COMMIT = "ffad7a3739e00bc26df1da646849833d5be79f6c"
MANIFEST = Path(__file__).with_name("traveller-source-inputs-ffad7a3.json")
MANIFEST_SHA256 = "d9177394479da70d82ed897b7c469380994d41416c13a2bf18756833dc7d7c0d"
ROLE_ROOT = {
    "legacy-code": "source",
    "rebuild-data": "source",
    "provenance-record": "source",
    "projection-reference": "references",
    "retained-reference": "references",
    "rejected-reference": "references",
    "retained-checkpoint": "blend",
}


class PreflightError(ValueError):
    """An input or the pinned manifest cannot be verified."""


def validate_manifest(manifest):
    """Validate path and role boundaries before reading any caller input."""
    if not isinstance(manifest, dict) or manifest.get("schema_version") != 1:
        raise PreflightError("Unsupported manifest schema")
    if manifest.get("source_commit") != SOURCE_COMMIT:
        raise PreflightError("Manifest source commit is not the immutable checkpoint")
    entries = manifest.get("entries")
    if not isinstance(entries, list) or not entries:
        raise PreflightError("Manifest has no input entries")
    seen = set()
    for entry in entries:
        if not isinstance(entry, dict):
            raise PreflightError("Malformed manifest entry")
        role, root, path = (entry.get(k) for k in ("role", "root", "path"))
        if not isinstance(role, str) or role not in ROLE_ROOT or root != ROLE_ROOT[role]:
            raise PreflightError("Invalid role or role/root pair")
        if not isinstance(path, str) or not path or "\\" in path or "\x00" in path:
            raise PreflightError("Invalid manifest path")
        if root == "blend":
            safe = path == "."
        else:
            pure = PurePosixPath(path)
            safe = path != "." and not pure.is_absolute() and str(pure) == path and not ({".", ".."} & set(pure.parts))
        if not safe:
            raise PreflightError(f"Unsafe manifest path: {path}")
        identity = (root, path)
        if identity in seen:
            raise PreflightError(f"Duplicate input identity: {root}/{path}")
        seen.add(identity)
        if root == "references" and "rejected" in path and role != "rejected-reference":
            raise PreflightError("Rejected reference cannot be relabelled")
        size, sha = entry.get("bytes"), entry.get("sha256")
        if type(size) is not int or size < 0 or not isinstance(sha, str) or not re.fullmatch(r"[0-9a-f]{64}", sha):
            raise PreflightError(f"Invalid byte/hash pin: {root}/{path}")
    return entries


def load_manifest(path=MANIFEST):
    """Expected pins are reviewed constants, never computed from caller inputs."""
    try:
        with Path(path).open("rb") as stream:
            raw = stream.read(131073)
        if len(raw) > 131072 or hashlib.sha256(raw).hexdigest() != MANIFEST_SHA256:
            raise PreflightError("Pinned manifest SHA-256 mismatch; no automatic pin refresh")
        manifest = json.loads(raw)
    except (OSError, ValueError) as exc:
        raise PreflightError(f"Cannot verify pinned manifest: {exc}") from exc
    entries = validate_manifest(manifest)
    if len(entries) != 69 or sum(e["bytes"] for e in entries) != 66672011:
        raise PreflightError("Pinned closure must contain 69 inputs / 66,672,011 bytes")
    return manifest


def _root(path, label, directory):
    path = Path(path)
    if not path.is_absolute():
        raise PreflightError(f"{label} root must be absolute")
    resolved = path.resolve(strict=True)
    if directory and not resolved.is_dir():
        raise PreflightError(f"{label} root must be a directory")
    return resolved


def _verify_file(path, root, entry):
    resolved = path.resolve(strict=True)
    if not resolved.is_relative_to(root):
        raise PreflightError("input symlink escapes declared root")
    before = resolved.stat()
    if not stat.S_ISREG(before.st_mode):
        raise PreflightError("input must be a regular file")
    if before.st_size != entry["bytes"]:
        raise PreflightError(f"size mismatch: expected {entry['bytes']}, found {before.st_size}")
    digest, count = hashlib.sha256(), 0
    with resolved.open("rb") as stream:
        # Bound a growing or substituted file to its pin plus one byte.
        while count <= entry["bytes"]:
            chunk = stream.read(min(1048576, entry["bytes"] + 1 - count))
            if not chunk:
                break
            digest.update(chunk)
            count += len(chunk)
    after = resolved.stat()
    identity = lambda s: (s.st_dev, s.st_ino, s.st_size, s.st_mtime_ns, s.st_ctime_ns)
    if identity(before) != identity(after):
        raise PreflightError("input changed during verification; freeze source and retry")
    if count != entry["bytes"]:
        raise PreflightError("size mismatch while reading input")
    if digest.hexdigest() != entry["sha256"]:
        raise PreflightError("SHA-256 mismatch")


def check_inputs(manifest, source_root, references, blend):
    """Hash declared inputs only; extra files, caches and environment are unqualified."""
    entries = validate_manifest(manifest)
    result = {"checked": 0, "bytes": 0, "roles": {}, "errors": []}
    roots = {}
    for name, path, label, directory in [
        ("source", source_root, "source", True),
        ("references", references, "references", True),
        ("blend", blend, "retained-checkpoint", False),
    ]:
        try:
            roots[name] = _root(path, label, directory)
        except (OSError, RuntimeError, PreflightError) as exc:
            result["errors"].append(f"{label} root: {exc}")
    if result["errors"]:
        return result
    roles = Counter()
    for entry in entries:
        base = roots[entry["root"]]
        target = base if entry["root"] == "blend" else base / entry["path"]
        containment = base.parent if entry["root"] == "blend" else base
        label = f"{entry['role']} {entry['root']}/{entry['path']}"
        try:
            _verify_file(target, containment, entry)
        except (OSError, RuntimeError, PreflightError) as exc:
            result["errors"].append(f"{label}: {exc}")
        else:
            result["checked"] += 1
            result["bytes"] += entry["bytes"]
            roles[entry["role"]] += 1
    result["roles"] = dict(sorted(roles.items()))
    return result


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check-inputs", action="store_true", help="Default and only mode; no output files or processes")
    parser.add_argument("--source-root", type=Path, required=True, help="Absolute existing historical root with original relative layout")
    parser.add_argument("--references", type=Path, required=True, help="Absolute existing directory of all 15 recorded reference files")
    parser.add_argument("--blend", type=Path, required=True, help="Absolute retained v5 file; not a legacy rebuild input")
    args = parser.parse_args(argv)
    try:
        result = check_inputs(load_manifest(), args.source_root, args.references, args.blend)
    except PreflightError as exc:
        print(f"Input integrity FAIL: {exc}")
        return 1
    if result["errors"]:
        print("Input integrity FAIL")
        for error in result["errors"]:
            print(f"  {error}")
        return 1
    print(f"Input integrity PASS: {result['checked']} files / {result['bytes']:,} bytes")
    print(f"Pinned source: {SOURCE_COMMIT}; roles:")
    for role, count in result["roles"].items():
        print(f"  {role}: {count}")
    print("v5: retained-only; rejected references: preservation-only; no visual approval.")
    print("Environment/rebuild/runtime: NOT QUALIFIED; extra files and caches unverified.")
    print("No historical imports, Blender launch or output files. No rebuild mode is provided.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
