"""Rebuild every character asset in dependency order: body, clips, the three
garments in parallel, then the props.

    .venv/bin/python tools/character/scripts/build_all.py

Run it once after the last module edit: every manifest hashes every module
of `ironroad_character`, so any `.py` change stales all of them. Garment
builds take about 12 minutes each (the T-ANM-07 corner x clip x frame
matrix); the three run side by side. Logs land in a temp directory whose
path is printed at the end.
"""
from __future__ import annotations

import os
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
PY = sys.executable
LOG = Path(tempfile.gettempdir()) / "ironroad-build-logs"
ENV = dict(os.environ, PYTHONPATH=str(ROOT / "tools" / "character"))

GARMENTS = ("tunic_linen", "cuirass_iron", "brigandine_leather")
PROPS = ("bedroll", "fire", "pack_ground", "pack_worn", "spear_ash")


def build(spec: str, log_name: str) -> subprocess.Popen:
    LOG.mkdir(parents=True, exist_ok=True)
    log = open(LOG / f"build_{log_name}.log", "w")
    return subprocess.Popen(
        [PY, "-m", "ironroad_character", "build", spec], cwd=ROOT, env=ENV, stdout=log, stderr=subprocess.STDOUT
    )


def run(spec: str, log_name: str) -> int:
    t0 = time.time()
    code = build(spec, log_name).wait()
    print(f"{log_name}: exit {code} in {time.time() - t0:.0f}s", flush=True)
    return code


def main() -> int:
    if run("design/assets/character/specs/body/base_body.spec.json", "body") != 0:
        return 1
    if run("design/assets/character/specs/clips/clips.spec.json", "clips") != 0:
        return 1
    t0 = time.time()
    procs = {g: build(f"design/assets/character/specs/garments/{g}.spec.json", g) for g in GARMENTS}
    codes = {g: p.wait() for g, p in procs.items()}
    print(f"garments: {codes} in {time.time() - t0:.0f}s", flush=True)
    failed = [g for g, c in codes.items() if c != 0]
    for p in PROPS:
        if run(f"design/assets/character/specs/props/{p}.spec.json", f"prop_{p}") != 0:
            failed.append(p)
    print("FAILED:", failed, "| logs:", LOG, flush=True)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
