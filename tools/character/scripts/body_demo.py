"""Prepare an honest authoring reel from the stage-two source and existing clips.

Run with the character Python environment, not Blender's Python. The existing
loader, morph and skinning code calculate the mesh; Blender only draws cached
positions. No built asset, garment, source or application file is written.
"""
from __future__ import annotations

import argparse
from dataclasses import asdict, dataclass, replace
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
    clip_name: str = "walk"
    blend_from_idle: bool = False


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


def natural_sample_at(frame: int) -> Sample:
    """Same camera/growth experiment, with an authored idle instead of A-pose."""
    sample = sample_at(frame)
    if frame < 180:
        return replace(sample, chapter="Breathing turnaround", clip_name="idle_stand",
                       clip_frame=frame % 120, walk_blend=1)
    return replace(sample, blend_from_idle=True)


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def input_hashes(source: Path = SOURCE, clips_source: Path | None = None) -> dict[str, str]:
    inputs = [source.resolve(), CLIPS, Path(__file__), RENDERER, VERIFIER]
    if clips_source is not None:
        inputs.append(clips_source.resolve())
    inputs += sorted((ROOT / "tools/character/ironroad_character").glob("*.py"))
    return {str(p.relative_to(ROOT) if p.is_relative_to(ROOT) else p): sha256(p) for p in inputs}


def source_clips(document, skeleton) -> dict:
    """Accept only canonical four-clip authoring sources; never silently retarget."""
    from ironroad_character import mathutil

    other = document.skeleton
    if (other is None or other.names != skeleton.names or other.parents != skeleton.parents
            or not np.array_equal(np.asarray(other.rest_positions, dtype=np.float32),
                                  np.asarray(skeleton.rest_positions, dtype=np.float32))
            or other.rest_rotations is None
            or not np.allclose(other.rest_rotations,
                               np.tile(mathutil.q_identity(), (len(skeleton.names), 1)), atol=1e-8)):
        raise ValueError("Locomotion source must use the unchanged canonical identity-rest rig")
    clips = {clip.name: clip for clip in document.clips}
    expected = {"idle_stand": 120, "walk": 32, "walk_heavy": 32, "walk_light": 32}
    if set(clips) != set(expected) or len(document.clips) != 4:
        raise ValueError("Locomotion study requires exactly the four named source clips")
    for name, frames in expected.items():
        if len(clips[name].times) != frames or not np.allclose(
                clips[name].times, np.arange(frames) / FPS, atol=1e-6):
            raise ValueError(f"Source clip {name} must retain its registered frames at 30 fps")
        clip = clips[name]
        for joint, track in clip.rotations.items():
            if (joint not in skeleton.names or np.shape(track) != (frames, 4)
                    or not np.isfinite(track).all()
                    or not np.allclose(np.linalg.norm(track, axis=1), 1, atol=1e-5, rtol=0)):
                raise ValueError(f"Source clip {name} has invalid sampled rotations for {joint}")
        for channel, track in (("root", clip.root_translation), ("hips", clip.hips_translation)):
            if track is not None and (np.shape(track) != (frames, 3) or not np.isfinite(track).all()):
                raise ValueError(f"Source clip {name} has invalid sampled {channel} translations")
    return clips


def study_hips(clips: dict, name: str, frame: int, upper: float,
               lower: float, definition: float) -> np.ndarray:
    """Inspect candidate offsets consistently with the rotation gait weights.

    This preview-only rule is not a production translation-layer amendment.
    Missing translation tracks mean zero, including in either gait variant.
    """
    def value(clip_name):
        track = clips[clip_name].hips_translation
        return np.zeros(3) if track is None else track[frame]

    base = value(name)
    if name != "walk":
        return base
    heavy = (6 * upper + 4 * lower) / 10
    light = definition * (1 - heavy)
    return base + heavy * (value("walk_heavy") - base) + light * (value("walk_light") - base)


def validate_rest_stature(primitive) -> None:
    """Do not label an arbitrary candidate 1.80 m without checking its data."""
    from ironroad_character import morph

    for growth in morph.GRID27:
        vertices = morph.evaluate(primitive, *growth)
        if (not np.isfinite(vertices).all() or abs(vertices[:, 1].min()) > .001
                or abs(vertices[:, 1].max() - 1.8) > .001):
            raise ValueError(f"Candidate rest stature must remain grounded at 1.80 m through growth: {growth}")


class BodyStudy:
    def __init__(self, source: Path = SOURCE, clips_source: Path | None = None):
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
        validate_rest_stature(self.primitive)
        self.clips = {c.name: c for c in gltf.read_glb(CLIPS).clips}
        self.clips_source = clips_source
        if clips_source is not None:
            # Source-only inspection. These four clips are not installed into
            # the 17-clip production set or represented as camp-chain compatible.
            self.clips.update(source_clips(gltf.read_glb(clips_source), self.skeleton))
        if any(len(self.clips[name].times) != 32
               for name in ("walk", "walk_heavy", "walk_light")):
            raise ValueError("The registered gait changed; review this reel's sampling")
        self.inverse_bind = skinning.inverse_bind(self.skeleton)

    def pose(self, sample: Sample) -> tuple[np.ndarray, np.ndarray]:
        """The exact joint world transforms used by the diagnostic mesh."""
        from ironroad_character import animation, mathutil, skinning

        skel = self.skeleton
        if sample.clip_frame is None:
            return skinning.forward_kinematics(skel,
                np.tile(mathutil.q_identity(), (len(skel.names), 1)))
        rotations, root = animation.compose_pose(
            self.clips, sample.clip_name, sample.clip_frame,
            sample.upper, sample.lower, sample.definition, 1.0,
        )
        if not np.array_equal(root, np.zeros(3)):
            raise ValueError("Authoring reel must keep root motion in-place")
        # Old rest-study mode blends from A-pose; locomotion-study mode blends
        # from the ongoing source idle. Never snap arms back out at walk start.
        start = np.tile(mathutil.q_identity(), (len(skel.names), 1))
        idle_frame = sample.frame % 120
        if sample.blend_from_idle and sample.walk_blend < 1:
            start, _ = animation.compose_pose(self.clips, "idle_stand", idle_frame,
                                             sample.upper, sample.lower, sample.definition, 1)
        rotations = mathutil.q_slerp(start, rotations, sample.walk_blend)
        offsets = np.zeros((len(skel.names), 3))
        value = study_hips(self.clips, sample.clip_name, sample.clip_frame,
                           sample.upper, sample.lower, sample.definition) * sample.walk_blend
        if sample.blend_from_idle:
            value = value + study_hips(self.clips, "idle_stand", idle_frame,
                                       sample.upper, sample.lower, sample.definition) * (1 - sample.walk_blend)
        offsets[list(skel.names).index("hips")] = value
        return skinning.forward_kinematics(skel, rotations, root_translation=root,
                                           joint_offsets=offsets)

    def vertices(self, sample: Sample) -> np.ndarray:
        from ironroad_character import morph, skinning

        p = self.primitive
        shaped = morph.evaluate(p, sample.upper, sample.lower, sample.definition)
        if sample.clip_frame is None:
            return shaped
        wr, wp = self.pose(sample)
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


def prepare(cache: Path, study: BodyStudy, natural_motion: bool = False) -> dict:
    if natural_motion and study.clips_source is None:
        raise ValueError("Natural-motion study requires an explicit authored locomotion source")
    samples = [(natural_sample_at if natural_motion else sample_at)(i) for i in range(FRAMES)]
    frames = np.stack([study.vertices(sample) for sample in samples]).astype(np.float32)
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
        "bearing": 1, "stature_metres": 1.8, "rest_stature_grid27_checked": True,
        "camera": {"orthographic_height_metres": 4.05, "fixed_scale": True},
        "vertices": len(p.positions), "triangles": len(p.indices),
        "material": {"baseColorFactor": list(material.get("baseColorFactor", (1, 1, 1, 1))),
                     "metallicFactor": material.get("metallicFactor", 0),
                     "roughnessFactor": material.get("roughnessFactor", 1)},
        "embedded_texture_sha256": hashlib.sha256(texture).hexdigest(),
        "pose_cache_sha256": sha256(cache / "frames.npz"),
        "bounds_metres": {"min": frames.min(axis=(0, 1)).tolist(),
                          "max": frames.max(axis=(0, 1)).tolist()},
        "motion_source": "four-clip authoring source" if study.clips_source else "existing shipped clips",
        "natural_motion_study": natural_motion,
        "samples": [asdict(sample) for sample in samples],
        "limitations": ["Unapproved anatomical study, not an app capture",
                        "Provisional face/UVs/material; no art sign-off",
                        "Motion study only; no natural-motion, camp-chain or collision sign-off",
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
    parser.add_argument("--source", type=Path, default=SOURCE, help="Explicit stage-two body source")
    parser.add_argument("--clips-source", type=Path, help="Canonical four-clip locomotion source")
    parser.add_argument("--natural-motion", action="store_true", help="Turn with breathing idle, then blend into walking")
    parser.add_argument("--blender", type=Path,
                        default=Path("/Applications/Blender.app/Contents/MacOS/Blender"))
    parser.add_argument("--width", type=int, choices=(402, 804), default=804)
    parser.add_argument("--preview-only", action="store_true", help="Four composition stills; no completed reel")
    args = parser.parse_args()
    out = validate_output(args.out)
    out.mkdir(parents=True, exist_ok=True)
    before = input_hashes(args.source, args.clips_source)
    print("Sampling the source through the existing morph/skin pipeline…", flush=True)
    with tempfile.TemporaryDirectory(prefix="ironroad-body-demo-") as cache_name:
        cache = Path(cache_name)
        record = prepare(cache, BodyStudy(args.source, args.clips_source), args.natural_motion)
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
    if input_hashes(args.source, args.clips_source) != before:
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
