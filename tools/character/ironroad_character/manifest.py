"""The §11.5 manifest: build the dict, write it, and verify a written one
against the files on disk (T-MAN-01/02).

Every path recorded here is a repository-relative POSIX path, computed
against the worktree root (three parents up from this file:
`tools/character/ironroad_character/manifest.py` -> the repository root),
regardless of the caller's own current directory.
"""

from __future__ import annotations

import ast
import json
import platform
import sys
from pathlib import Path

import numpy as np
import scipy
import skimage

from . import contract, mathutil
from .validate import Finding

__all__ = [
    "REPO_ROOT",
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

_ALLOWED_TOP_LEVEL_IMPORTS = {"numpy", "scipy", "skimage"}


def _rel(path) -> str:
    p = Path(path).resolve()
    return p.relative_to(REPO_ROOT).as_posix()


def _hash_entry(path) -> dict:
    p = Path(path)
    return {"path": _rel(p), "sha256": mathutil.sha256_file(p)}


def _module_files() -> list[Path]:
    """Every `.py` module of the `ironroad_character` package, sorted."""
    return sorted(p for p in _PACKAGE_DIR.glob("*.py") if p.name != "__pycache__")


def installed_versions() -> dict[str, str]:
    """The exact installed versions of the pinned toolchain packages."""
    return {
        "python": f"{sys.version_info.major}.{sys.version_info.minor}",
        "numpy": np.__version__,
        "scipy": scipy.__version__,
        "scikit-image": skimage.__version__,
    }


def pinned_versions(requirements_path=None) -> dict[str, str]:
    """The exact versions pinned in `requirements.txt` (§11.6): `name==version` lines, `#`-comments ignored."""
    path = Path(requirements_path) if requirements_path is not None else _REQUIREMENTS_PATH
    out: dict[str, str] = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.split("#", 1)[0].strip()
        if not line or "==" not in line:
            continue
        name, version = line.split("==", 1)
        out[name.strip()] = version.strip()
    return out


def toolchain_block() -> dict:
    """The manifest's `toolchain` block (§11.5): installed versions plus the platform tuple."""
    try:
        cfg = np.show_config(mode="dicts")
        blas = cfg.get("Build Dependencies", {}).get("blas", {}).get("name", "unknown")
    except Exception:
        blas = "unknown"
    versions = installed_versions()
    return {
        "python": versions["python"],
        "numpy": versions["numpy"],
        "scipy": versions["scipy"],
        "scikit-image": versions["scikit-image"],
        "platform": {
            "os": platform.system().lower(),
            "arch": platform.machine(),
            "blas": blas,
        },
    }


def _fingerprint(inputs: list[dict], toolchain: dict) -> str:
    """§11.5: SHA-256 of the concatenated input hashes (ordered by path) plus the canonical toolchain JSON."""
    ordered = sorted(inputs, key=lambda e: e["path"].encode("utf-8"))
    payload = "".join(e["sha256"] for e in ordered).encode("ascii")
    payload += mathutil.canonical_json(toolchain)
    return mathutil.sha256_hex(payload)


def build_manifest(
    *,
    kind: str,
    spec_path,
    source_paths=(),
    output_paths=(),
    preview_paths=(),
    include_body: bool = False,
    include_clips: bool = False,
    conformance: dict | None = None,
) -> dict:
    """Build the §11.5 manifest dict for one built asset.

    `spec_path` is the spec file that was built; `source_paths` are the
    artist source(s) it names; `output_paths` are every file the build
    wrote (glb + manifest itself, per §11.1's "outputs lists every built
    file" -- the manifest's own path is filled in by the caller if it wants
    to include itself, since it does not yet exist while this is computed);
    `include_body`/`include_clips` add `design/assets/character/body/base_body.glb`
    /`clips.glb` to `inputs` (garments, props and clips all include the
    body; garments and props also include clips, per §11.5).
    """
    spec_entry = _hash_entry(spec_path)
    inputs = [dict(spec_entry)]
    for src in source_paths:
        inputs.append(_hash_entry(src))
    inputs.append(_hash_entry(_REQUIREMENTS_PATH))
    for mod in _module_files():
        inputs.append(_hash_entry(mod))
    if include_body:
        inputs.append(_hash_entry(REPO_ROOT / "design" / "assets" / "character" / "body" / "base_body.glb"))
    if include_clips:
        inputs.append(_hash_entry(REPO_ROOT / "design" / "assets" / "character" / "body" / "clips.glb"))

    # §11.5: "inputs always includes the spec (exactly once...)" -- source
    # paths or the body/clips outputs could in principle coincide with the
    # spec path in a degenerate spec; de-duplicate by path defensively so
    # "exactly once" holds even then.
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

    manifest = {
        "contract": contract.CONTRACT_VERSION,
        "kind": kind,
        "spec": spec_entry,
        "inputs": inputs,
        "outputs": outputs,
        "previews": [_rel(p) for p in preview_paths],
        "conformance": dict(conformance or {}),
        "toolchain": toolchain,
        "fingerprint": fingerprint,
    }
    return manifest


def write_manifest(manifest: dict, path) -> None:
    """Write `manifest` as canonical, human-readable JSON at `path`."""
    Path(path).write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def verify_manifest(path) -> list[Finding]:
    """T-MAN-01/02 for the manifest at `path`: recompute every hash and the
    fingerprint from disk, and check the toolchain against the pin."""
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
        got = mathutil.sha256_file(full)
        if got != entry["sha256"]:
            hash_ok = False
            bad.append((entry["path"], f"expected {entry['sha256']}, got {got}"))
    findings.append(Finding("T-MAN-01-hashes", hash_ok, bad or "all match", "recomputed == recorded", f"manifest {path}: every input/output hash"))

    recomputed_fp = _fingerprint(manifest["inputs"], manifest["toolchain"])
    fp_ok = recomputed_fp == manifest["fingerprint"]
    findings.append(Finding("T-MAN-01", fp_ok, recomputed_fp, manifest["fingerprint"], f"manifest {path}: fingerprint"))

    pinned = pinned_versions()
    installed = installed_versions()
    manifest_tc = manifest["toolchain"]
    toolchain_ok = True
    mismatches = {}
    for key in ("python", "numpy", "scipy", "scikit-image"):
        pin_value = pinned.get(key) if key != "python" else pinned_python_major_minor()
        if installed.get(key) != pin_value or manifest_tc.get(key) != pin_value:
            toolchain_ok = False
            mismatches[key] = {"pin": pin_value, "installed": installed.get(key), "manifest": manifest_tc.get(key)}
    findings.append(Finding("T-MAN-02-toolchain", toolchain_ok, mismatches or "match", "installed == pin == manifest", f"manifest {path}: toolchain pin"))

    graph_ok, offenders = import_graph_report()
    findings.append(Finding("T-MAN-02-imports", graph_ok, offenders, sorted(_ALLOWED_TOP_LEVEL_IMPORTS), "import graph closed over numpy/scipy/skimage/stdlib"))

    return findings


def pinned_python_major_minor() -> str:
    """The `python` line of `requirements.txt` is not a `name==version` pip pin
    (Python itself is not installed by pip); §11.6 pins it as "major.minor" in
    prose. This repo's contract is 3.11, matching `installed_versions()['python']`."""
    return "3.11"


def verify_all(root=None) -> list[Finding]:
    """Run `verify_manifest` on every `*.manifest.json` under `design/assets/character`."""
    base = Path(root) if root is not None else (REPO_ROOT / "design" / "assets" / "character")
    findings: list[Finding] = []
    for path in sorted(base.rglob("*.manifest.json")):
        findings.extend(verify_manifest(path))
    return findings


def import_graph_report() -> tuple[bool, list[str]]:
    """T-MAN-02: every module of `ironroad_character` imports only the
    standard library, `numpy`, `scipy` or `skimage` (or `.`-relative
    siblings) at the top level. Returns `(ok, [offending import lines])`.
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
