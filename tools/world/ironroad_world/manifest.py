"""The §11.4/§11.5 manifest (world contract §11.4: "As the character contract
§11.5"): build the dict, write it, and verify a written one against the files
on disk (W-MAN-01). Deliberately independent of
`tools/character/ironroad_character/manifest.py` -- the same ~80-line shape,
copied and adjusted for this package's own toolchain (numpy + pytest only, no
scipy/scikit-image) rather than imported, so the two packages never share a
runtime dependency.

Every path recorded here is a repository-relative POSIX path, computed
against the worktree root (three parents up from this file:
`tools/world/ironroad_world/manifest.py` -> the repository root), regardless
of the caller's own current directory.
"""

from __future__ import annotations

import ast
import hashlib
import json
import platform
import sys
from pathlib import Path

import numpy as np

from .document import canonical_json
from .validate import Finding

__all__ = [
    "REPO_ROOT",
    "sha256_file",
    "sha256_hex",
    "toolchain_block",
    "pinned_versions",
    "installed_versions",
    "build_manifest",
    "write_manifest",
    "verify_manifest",
    "verify_all",
    "import_graph_report",
]

REPO_ROOT = Path(__file__).resolve().parents[3]
_PACKAGE_DIR = Path(__file__).resolve().parent
_REQUIREMENTS_PATH = _PACKAGE_DIR.parent / "requirements.txt"

_ALLOWED_TOP_LEVEL_IMPORTS = {"numpy"}


def _rel(path) -> str:
    p = Path(path).resolve()
    return p.relative_to(REPO_ROOT).as_posix()


def sha256_file(path) -> str:
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def sha256_hex(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def _hash_entry(path) -> dict:
    return {"path": _rel(path), "sha256": sha256_file(path)}


def _module_files() -> list[Path]:
    """Every `.py` module of the `ironroad_world` package, sorted."""
    return sorted(p for p in _PACKAGE_DIR.glob("*.py"))


def installed_versions() -> dict[str, str]:
    return {
        "python": f"{sys.version_info.major}.{sys.version_info.minor}",
        "numpy": np.__version__,
    }


def pinned_versions(requirements_path=None) -> dict[str, str]:
    """The exact versions pinned in `requirements.txt`: `name==version`
    lines, `#`-comments ignored."""
    path = Path(requirements_path) if requirements_path is not None else _REQUIREMENTS_PATH
    out: dict[str, str] = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.split("#", 1)[0].strip()
        if not line or "==" not in line:
            continue
        name, version = line.split("==", 1)
        out[name.strip()] = version.strip()
    return out


def pinned_python_major_minor() -> str:
    """§11.6-equivalent: Python is pinned "major.minor" in prose, not a pip
    line; this repo's contract is 3.11.
    """
    return "3.11"


def toolchain_block() -> dict:
    """The manifest's `toolchain` block: installed versions plus the
    platform tuple.
    """
    try:
        cfg = np.show_config(mode="dicts")
        blas = cfg.get("Build Dependencies", {}).get("blas", {}).get("name", "unknown")
    except Exception:
        blas = "unknown"
    versions = installed_versions()
    return {
        "python": versions["python"],
        "numpy": versions["numpy"],
        "platform": {
            "os": platform.system().lower(),
            "arch": platform.machine(),
            "blas": blas,
        },
    }


def _fingerprint(inputs: list[dict], toolchain: dict) -> str:
    """SHA-256 of the concatenated input hashes (ordered by path) plus the
    canonical toolchain JSON."""
    ordered = sorted(inputs, key=lambda e: e["path"].encode("utf-8"))
    payload = "".join(e["sha256"] for e in ordered).encode("ascii")
    payload += canonical_json(toolchain)
    return sha256_hex(payload)


def build_manifest(
    *,
    kind: str,
    contract_version: str,
    spec_path,
    source_paths=(),
    output_paths=(),
    preview_paths=(),
    conformance: dict | None = None,
) -> dict:
    """Build the manifest dict for one built asset (a region or a vista).

    `spec_path` is the spec (or region document, for a `compose`d vista) that
    was built; `source_paths` are any further inputs it names (for a vista,
    the region document it was composed from); `output_paths` are every file
    the build wrote. `contract_version` is the output document's own.
    """
    spec_entry = _hash_entry(spec_path)
    inputs = [dict(spec_entry)]
    for src in source_paths:
        inputs.append(_hash_entry(src))
    inputs.append(_hash_entry(_REQUIREMENTS_PATH))
    for mod in _module_files():
        inputs.append(_hash_entry(mod))

    # "inputs always includes the spec (exactly once...)": de-duplicate by
    # path defensively so "exactly once" holds even if a source path
    # coincided with the spec path.
    seen: set[str] = set()
    deduped: list[dict] = []
    for entry in inputs:
        if entry["path"] in seen:
            continue
        seen.add(entry["path"])
        deduped.append(entry)
    inputs = deduped

    outputs = [_hash_entry(p) for p in output_paths]
    toolchain = toolchain_block()
    fingerprint = _fingerprint(inputs, toolchain)

    return {
        "contract": contract_version,
        "kind": kind,
        "spec": spec_entry,
        "inputs": inputs,
        "outputs": outputs,
        "previews": [_rel(p) for p in preview_paths],
        "conformance": dict(conformance or {}),
        "toolchain": toolchain,
        "fingerprint": fingerprint,
    }


def write_manifest(manifest: dict, path) -> None:
    Path(path).write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def verify_manifest(path) -> list[Finding]:
    """W-MAN-01 for the manifest at `path`: recompute every hash and the
    fingerprint from disk, and check the toolchain against the pin.
    """
    findings: list[Finding] = []
    manifest = json.loads(Path(path).read_text(encoding="utf-8"))

    hash_ok = True
    bad = []
    for entry in [manifest["spec"], *manifest["inputs"], *manifest["outputs"]]:
        full = REPO_ROOT / entry["path"]
        if not full.exists():
            hash_ok = False
            bad.append((entry["path"], "missing"))
            continue
        got = sha256_file(full)
        if got != entry["sha256"]:
            hash_ok = False
            bad.append((entry["path"], f"expected {entry['sha256']}, got {got}"))
    findings.append(Finding("W-MAN-01", hash_ok, bad or "all match", "recomputed == recorded", f"manifest {path}: every input/output hash"))

    recomputed_fp = _fingerprint(manifest["inputs"], manifest["toolchain"])
    fp_ok = recomputed_fp == manifest["fingerprint"]
    findings.append(Finding("W-MAN-01", fp_ok, recomputed_fp, manifest["fingerprint"], f"manifest {path}: fingerprint"))

    pinned = pinned_versions()
    installed = installed_versions()
    manifest_tc = manifest["toolchain"]
    toolchain_ok = True
    mismatches = {}
    for key, pin_value in (("python", pinned_python_major_minor()), ("numpy", pinned.get("numpy"))):
        if installed.get(key) != pin_value or manifest_tc.get(key) != pin_value:
            toolchain_ok = False
            mismatches[key] = {"pin": pin_value, "installed": installed.get(key), "manifest": manifest_tc.get(key)}
    findings.append(Finding("W-MAN-01", toolchain_ok, mismatches or "match", "installed == pin == manifest", f"manifest {path}: toolchain pin"))

    graph_ok, offenders = import_graph_report()
    findings.append(Finding("W-MAN-01", graph_ok, offenders, sorted(_ALLOWED_TOP_LEVEL_IMPORTS), "import graph closed over numpy/stdlib"))

    return findings


def verify_all(root=None) -> list[Finding]:
    """Run `verify_manifest` on every `*.manifest.json` under `design/assets/world`."""
    base = Path(root) if root is not None else (REPO_ROOT / "design" / "assets" / "world")
    findings: list[Finding] = []
    for path in sorted(base.rglob("*.manifest.json")):
        findings.extend(verify_manifest(path))
    return findings


def import_graph_report() -> tuple[bool, list[str]]:
    """Every module of `ironroad_world` imports only the standard library or
    `numpy` (or `.`-relative siblings) at the top level. Returns `(ok,
    [offending import lines])`.
    """
    offenders: list[str] = []
    stdlib_names = set(sys.stdlib_module_names) if hasattr(sys, "stdlib_module_names") else set()
    for mod_path in _module_files():
        tree = ast.parse(mod_path.read_text(encoding="utf-8"), filename=str(mod_path))
        for node in ast.walk(tree):
            if isinstance(node, ast.Import):
                for alias in node.names:
                    top = alias.name.split(".")[0]
                    if top not in _ALLOWED_TOP_LEVEL_IMPORTS and top not in stdlib_names:
                        offenders.append(f"{mod_path.name}: import {alias.name}")
            elif isinstance(node, ast.ImportFrom):
                if node.level and node.level > 0:
                    continue  # relative import within the package
                top = (node.module or "").split(".")[0]
                if top and top not in _ALLOWED_TOP_LEVEL_IMPORTS and top not in stdlib_names:
                    offenders.append(f"{mod_path.name}: from {node.module} import ...")
    return (len(offenders) == 0, offenders)
