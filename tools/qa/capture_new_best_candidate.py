#!/usr/bin/env python3
"""Render external, unapproved artwork in the isolated DEBUG rosette route.

The runtime controller must transfer and boot the chosen simulator first.
This helper never boots, shuts down or deletes a device. Original image bytes
stay outside the app bundle and are removed from its temporary container after use.
"""
import argparse
import os
import hashlib
import json
import plistlib
import shutil
import subprocess
import tempfile
import time
from pathlib import Path

# Public execution always enters the shared owner before any producer or device effect.
if __name__ == '__main__' and '_IRONROAD_MANAGED_WORKER' not in globals():
    import runpy as _lifecycle_runpy
    raise SystemExit(_lifecycle_runpy.run_path(
        str(Path(__file__).resolve().parents[2] / 'tools/qa/lifecycle_adapter.py')
    )['entry']('new_best'))


def run(*args):
    print("+ " + " ".join(map(str, args)), flush=True)
    return subprocess.run(list(map(str, args)), check=True, capture_output=True, text=True).stdout.strip()


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--simulator", required=True)
    parser.add_argument("--app", type=Path, required=True)
    parser.add_argument("--candidate", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    volume = plistlib.loads(subprocess.run(["diskutil", "info", "-plist", "/Volumes/2TB_SSD_Storage"],
        check=True, capture_output=True).stdout)
    if volume.get("VolumeUUID") != "74D12A56-7E2E-3D69-8DC7-16D8FA0AA851":
        raise SystemExit("Expected external volume is unavailable")
    output = args.output.resolve()
    if not str(output).startswith("/Volumes/2TB_SSD_Storage/MacOffload/"):
        raise SystemExit("Output must stay on the verified SSD")
    devices = json.loads(run("xcrun", "simctl", "list", "devices", "--json"))
    selected = [d for group in devices["devices"].values() for d in group if d["udid"] == args.simulator]
    if len(selected) != 1 or selected[0]["state"] != "Booted":
        raise SystemExit("Controller-owned simulator must already be Booted")
    info = plistlib.loads((args.app / "Info.plist").read_bytes())
    bundle_id = info["CFBundleIdentifier"]
    original_hash = digest(args.candidate)
    output.mkdir(parents=True, exist_ok=True)
    if (output / "candidate-24-32pt.png").exists() or (output / "capture-manifest.json").exists():
        raise SystemExit("Use a fresh output directory; prior captures are preserved")
    run("xcrun", "simctl", "install", args.simulator, args.app)
    container = Path(run("xcrun", "simctl", "get_app_container", args.simulator, bundle_id, "data"))
    injected_dir = container / "tmp" / "ironroad-new-best-candidate-proof"
    injected_dir.mkdir(exist_ok=False)
    injected = injected_dir / args.candidate.name
    copied = False
    try:
        shutil.copy2(args.candidate, injected)
        if digest(injected) != original_hash:
            raise RuntimeError("Candidate copy did not verify")
        run("xcrun", "simctl", "launch", "--terminate-running-process", args.simulator, bundle_id,
            "--ironroad-ui-smoke", "--ironroad-new-best-candidate-proof", "--new-best-candidate-path", injected)
        time.sleep(3)
        # Registered run staging; a refused external destination has no fallback.
        with tempfile.TemporaryDirectory(prefix="ironroad-new-best-capture-", dir=os.environ['TMPDIR']) as stage:
            staged = Path(stage) / "candidate-24-32pt.png"
            run("xcrun", "simctl", "io", args.simulator, "screenshot", "--type=png", staged)
            destination = output / staged.name
            shutil.copy2(staged, destination)
            if digest(destination) != digest(staged):
                raise RuntimeError("Screenshot copy did not verify")
            copied = True
            receipt = {"simulator": args.simulator, "bundleID": bundle_id,
                "candidate": str(args.candidate.resolve()), "candidateSHA256": original_hash,
                "approval": "NOT APPROVED; production presentation OFF", "sizesPoints": [24, 32],
                "screenshot": str(destination), "screenshotSHA256": digest(destination),
                "temporaryScreenshotBytes": staged.stat().st_size,
                "temporaryScreenshotReason": "Registered owning-run staging",
                "injectedCandidatePath": str(injected), "injectedCandidateRemoved": True}
        if digest(args.candidate) != original_hash:
            raise RuntimeError("Original candidate changed")
    finally:
        if injected.exists() and digest(injected) == original_hash:
            injected.unlink()
        if injected_dir.exists() and not any(injected_dir.iterdir()):
            injected_dir.rmdir()
        subprocess.run(["xcrun", "simctl", "terminate", args.simulator, bundle_id], capture_output=True)
    if copied:
        receipt["injectedCandidateRemoved"] = not injected.exists()
        (output / "capture-manifest.json").write_text(json.dumps(receipt, indent=2) + "\n")
        if injected.exists():
            raise RuntimeError("Changed injection retained for controller review")
        print("Captured, hash-verified and removed temporary injection; controller retains runtime ownership.")


if __name__ == "__main__":
    main()
