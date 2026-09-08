"""Prepare an honest authoring reel from the stage-two source and existing clips.

Run with the character Python environment, not Blender's Python. The existing
loader, morph and skinning code calculate the mesh; Blender only draws cached
positions. No built asset, garment, source or application file is written.
"""
from __future__ import annotations

import argparse
from dataclasses import asdict, dataclass
import hashlib
import json
import math
from pathlib import Path
import subprocess
import sys
import tempfile

import numpy as np

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools/character"))
FPS = 30
FRAMES = 630
SOURCE = ROOT / "assets/character/sources/base_body.source.glb"
CLIPS = ROOT / "assets/character/body/clips.glb"
RENDERER = Path(__file__).with_name("body_demo_blender.py")
VERIFIER = Path(__file__).with_name("verify_body_movie.swift")
PREVIEW_FRAMES = (0, 180, 420, 629)
REQUIRED_TARGETS = {
    "ir_mass_upper", "ir_mass_lower", "ir_lean",
    "src_corner_upper_lean", "src_corner_lower_lean",
}


@dataclass(frozen=True)
class Sample:
    frame: int
    chapter: str
    clip_frame: int | None
    upper: float
    lower: float
    definition: float
    walk_blend: float
    yaw_degrees: float


def smooth(value: float) -> float:
    value = min(1.0, max(0.0, value))
    return value * value * (3.0 - 2.0 * value)


def channel(seconds: float, start: float, end: float) -> float:
    # Contract §12: display channels on the 0.025 lattice.
    return round(smooth((seconds - start) / (end - start)) * 40) / 40


def sample_at(frame: int) -> Sample:
    if not isinstance(frame, int) or not 0 <= frame < FRAMES:
        raise ValueError(f"frame must be an integer in [0, {FRAMES - 1}]")
    if frame < 180:
        return Sample(frame, "Turnaround", None, 0, 0, 0, 0,
                      25 + 360 * smooth(frame / 179))
    age = (frame - 360) / FPS
    return Sample(
        frame, "Walk in place" if frame < 360 else "Growth while walking",
        (frame - 180) % 32,
        channel(age, .6, 2.4), channel(age, 3.6, 5.4), channel(age, 6, 7.6),
        smooth((frame - 180) / 6), 25,
    )


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def input_hashes() -> dict[str, str]:
    inputs = [SOURCE, CLIPS, Path(__file__), RENDERER, VERIFIER]
    inputs += sorted((ROOT / "tools/character/ironroad_character").glob("*.py"))
    return {str(p.relative_to(ROOT)): sha256(p) for p in inputs}


class BodyStudy:
    def __init__(self, source: Path = SOURCE):
        from ironroad_character import body, gltf, skinning

        raw = gltf.read_glb(source)
        authoring = raw.extras.get("ironroad", raw.extras).get("authoring", {})
        if authoring.get("stage") != 2 or authoring.get("art_approved") is not False:
            raise ValueError("The reel requires an explicitly unapproved stage-two source")
        if len(raw.primitives) != 1 or set(raw.primitives[0].targets) != REQUIRED_TARGETS:
            raise ValueError("The reel requires the keyed anatomical source, not a mannequin")
        self.document = body.sculpted_body({"source": raw})
        self.primitive = self.document.primitives[0]
        self.skeleton = self.document.skeleton
        self.clips = {c.name: c for c in gltf.read_glb(CLIPS).clips}
        if any(len(self.clips[name].times) != 32
               for name in ("walk", "walk_heavy", "walk_light")):
            raise ValueError("The registered gait changed; review this reel's sampling")
        self.inverse_bind = skinning.inverse_bind(self.skeleton)

    def vertices(self, sample: Sample) -> np.ndarray:
        from ironroad_character import animation, mathutil, morph, skinning

        p, skel = self.primitive, self.skeleton
        shaped = morph.evaluate(p, sample.upper, sample.lower, sample.definition)
        if sample.clip_frame is None:
            return shaped
        rotations, root = animation.compose_pose(
            self.clips, "walk", sample.clip_frame,
            sample.upper, sample.lower, sample.definition, 1.0,
        )
        if not np.array_equal(root, np.zeros(3)):
            raise ValueError("Authoring reel must keep root motion in-place")
        # Six-frame transition from the actual rest pose, not a new authored clip.
        identities = np.tile(mathutil.q_identity(), (len(skel.names), 1))
        rotations = mathutil.q_slerp(identities, rotations, sample.walk_blend)
        offsets = None
        hips = self.clips["walk"].hips_translation
        if hips is not None:
            offsets = np.zeros((len(skel.names), 3))
            offsets[list(skel.names).index("hips")] = hips[sample.clip_frame] * sample.walk_blend
        wr, wp = skinning.forward_kinematics(skel, rotations, root_translation=root,
                                            joint_offsets=offsets)
        return skinning.linear_blend(shaped, p.joints, p.weights, wr, wp, self.inverse_bind)


def validate_output(directory: Path) -> Path:
    directory = directory.resolve()
    for protected in (ROOT / "assets", ROOT / "Apps", ROOT / "tools", ROOT / "docs"):
        if directory == protected or protected in directory.parents:
            raise ValueError("Authoring outputs must not replace assets, app, tools or docs")
    if directory == ROOT or directory in ROOT.parents:
        raise ValueError("Choose a dedicated authoring output directory")
    outputs = ["body-demo.mp4", "demo.json", "render.json", "poster.png", "walk.png", "growth.png"]
    outputs += [f"preview-{frame:03}.png" for frame in PREVIEW_FRAMES]
    for filename in outputs:
        if (directory / filename).exists() or (directory / filename).is_symlink():
            raise ValueError(f"Output already exists: {directory / filename}; use a new directory")
    return directory


def prepare(cache: Path, study: BodyStudy) -> dict:
    frames = np.stack([study.vertices(sample_at(i)) for i in range(FRAMES)]).astype(np.float32)
    if not np.all(np.isfinite(frames)):
        raise ValueError("Non-finite posed source geometry")
    p = study.primitive
    material = study.document.materials[p.material]
    texture = material.get("baseColorTexture")
    if not isinstance(texture, bytes) or not texture.startswith(b"\x89PNG"):
        raise ValueError("The source's embedded skin texture is required")
    (cache / "skin.png").write_bytes(texture)
    np.savez_compressed(cache / "frames.npz", vertices=frames, faces=p.indices, uv=p.texcoords)
    record = {
        "schema": 1, "kind": "authoring-preview", "art_approved": False,
        "in_game": False, "fps": FPS, "frames": FRAMES, "duration_seconds": FRAMES / FPS,
        "root_motion": "in-place; authored root travel is not applied",
        "bearing": 1, "stature_metres": 1.8,
        "camera": {"orthographic_height_metres": 4.05, "fixed_scale": True},
        "vertices": len(p.positions), "triangles": len(p.indices),
        "material": {"baseColorFactor": list(material.get("baseColorFactor", (1, 1, 1, 1))),
                     "metallicFactor": material.get("metallicFactor", 0),
                     "roughnessFactor": material.get("roughnessFactor", 1)},
        "embedded_texture_sha256": hashlib.sha256(texture).hexdigest(),
        "pose_cache_sha256": sha256(cache / "frames.npz"),
        "bounds_metres": {"min": frames.min(axis=(0, 1)).tolist(),
                          "max": frames.max(axis=(0, 1)).tolist()},
        "samples": [asdict(sample_at(i)) for i in range(FRAMES)],
        "limitations": ["Unapproved anatomical study, not an app capture",
                        "Provisional face/UVs/material; coarse shoulder joins",
                        "Existing basic gait; no natural-motion or collision sign-off",
                        "No equipment, terrain, combat or phone integration"],
    }
    (cache / "study.json").write_text(json.dumps(record, indent=2) + "\n")
    return record


def verify_metrics(metrics: dict, width: int) -> None:
    expected = {"frames": FRAMES, "width": width, "height": width * 874 // 402}
    for key, value in expected.items():
        if metrics.get(key) != value:
            raise ValueError(f"Encoded movie {key}: expected {value}, got {metrics.get(key)}")
    duration = metrics.get("duration_seconds", -1)
    fps = metrics.get("fps", -1)
    if not math.isfinite(duration) or abs(duration - FRAMES / FPS) > .02:
        raise ValueError("Encoded movie duration is incomplete")
    if not math.isfinite(fps) or abs(fps - FPS) > .01:
        raise ValueError("Encoded movie frame rate is incorrect")
    if metrics.get("decoded_all_frames") is not True:
        raise ValueError("Every encoded frame must decode successfully")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--blender", type=Path,
                        default=Path("/Applications/Blender.app/Contents/MacOS/Blender"))
    parser.add_argument("--width", type=int, choices=(402, 804), default=804)
    parser.add_argument("--preview-only", action="store_true", help="Four composition stills; no completed reel")
    args = parser.parse_args()
    out = validate_output(args.out)
    out.mkdir(parents=True, exist_ok=True)
    before = input_hashes()
    print("Sampling the source through the existing morph/skin pipeline…", flush=True)
    with tempfile.TemporaryDirectory(prefix="ironroad-body-demo-") as cache_name:
        cache = Path(cache_name)
        record = prepare(cache, BodyStudy())
        record["inputs"] = before
        command = [str(args.blender), "--factory-startup", "-b", "--python-exit-code", "1",
                   "--python", str(RENDERER), "--", "--cache", str(cache), "--out", str(out),
                   "--width", str(args.width)]
        if args.preview_only:
            command.append("--preview-only")
        subprocess.run(command, check=True)
        render = json.loads((out / "render.json").read_text())
        expected = list(PREVIEW_FRAMES) if args.preview_only else list(range(FRAMES))
        if render["rendered_frames"] != expected:
            raise ValueError("Blender did not render every requested source frame")
        record["render"] = render
    if input_hashes() != before:
        raise ValueError("An input changed during rendering; do not accept this receipt")
    record["complete"] = False
    if not args.preview_only:
        movie = out / "body-demo.mp4"
        result = subprocess.run(["swift", str(VERIFIER), str(movie), str(out)],
                                check=True, capture_output=True, text=True)
        metrics = json.loads(result.stdout)
        verify_metrics(metrics, args.width)
        record["movie"] = {**metrics, "file": movie.name, "sha256": sha256(movie)}
        record["complete"] = True
    record["outputs"] = {p.name: sha256(p) for p in sorted(out.iterdir()) if p.suffix == ".png"}
    (out / "demo.json").write_text(json.dumps(record, indent=2) + "\n")
    print(f"{'Preview stills' if args.preview_only else 'Verified 21-second reel'}: {out}", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
