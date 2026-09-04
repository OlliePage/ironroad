"""Appendix E bake profile loading and validation, canvas derivation and
frame sampling (design "Inputs", plan Task 3).
"""

from __future__ import annotations

import json
from dataclasses import dataclass
from pathlib import Path

from ironroad_character import contract, mathutil, render

__all__ = ["Profile", "load_profile", "canvas_size", "sampled_frames"]

_CLIP_NAMES = frozenset(c.name for c in contract.CLIPS)


@dataclass(frozen=True)
class Profile:
    """A loaded, validated Appendix E bake profile, plus the design's optional
    `clips` extension (§11.4: a profile field the contract does not define is
    a product decision, not a contract violation)."""

    contract: str
    id: str
    yaws_deg: tuple[int, ...]
    elevation_deg: float
    pixels_per_metre: float
    frames: dict
    reduce_motion: bool
    canvas: str
    clips: tuple[str, ...] | None
    sha256: str
    path: Path


def _fail(path, message: str) -> None:
    raise ValueError(f"load_profile({path}): {message}")


def _validate(data: dict, path) -> None:
    if data.get("kind") != "bake_profile":
        _fail(path, f"kind must be 'bake_profile', got {data.get('kind')!r}")

    yaws = data.get("yaws_deg")
    if not isinstance(yaws, list) or len(yaws) == 0 or not all(isinstance(y, int) and not isinstance(y, bool) for y in yaws):
        _fail(path, f"yaws_deg must be a non-empty list of ints, got {yaws!r}")

    elevation = data.get("elevation_deg")
    if not isinstance(elevation, (int, float)) or isinstance(elevation, bool):
        _fail(path, f"elevation_deg must be a number, got {elevation!r}")

    ppm = data.get("pixels_per_metre")
    if not isinstance(ppm, (int, float)) or isinstance(ppm, bool) or ppm <= 0:
        _fail(path, f"pixels_per_metre must be > 0, got {ppm!r}")

    frames = data.get("frames")
    if not isinstance(frames, dict):
        _fail(path, f"frames must be an object, got {frames!r}")
    has_all = "all" in frames
    has_stride = "stride" in frames
    if has_all and has_stride:
        _fail(path, f"frames must be either {{'all': true}} or {{'stride': n}}, not both: {frames!r}")
    if has_all:
        if frames["all"] is not True:
            _fail(path, f"frames.all must be true, got {frames['all']!r}")
    elif has_stride:
        stride = frames["stride"]
        if not isinstance(stride, int) or isinstance(stride, bool) or stride < 1:
            _fail(path, f"frames.stride must be an int >= 1, got {stride!r}")
    else:
        _fail(path, f"frames must be {{'all': true}} or {{'stride': n}}, got {frames!r}")

    reduce_motion = data.get("reduce_motion")
    if not isinstance(reduce_motion, bool):
        _fail(path, f"reduce_motion must be a bool, got {reduce_motion!r}")

    if data.get("canvas") != "derived":
        _fail(path, f"canvas must be the literal 'derived', got {data.get('canvas')!r}")

    clips = data.get("clips")
    if clips is not None:
        if not isinstance(clips, list) or not all(isinstance(c, str) for c in clips):
            _fail(path, f"clips must be a list of clip names, got {clips!r}")
        unknown = [c for c in clips if c not in _CLIP_NAMES]
        if unknown:
            _fail(path, f"clips names not in the registry: {unknown!r}")


def load_profile(path) -> Profile:
    """Load and validate a bake profile (Appendix E, plus the `clips` extension)."""
    path = Path(path)
    raw = path.read_bytes()
    data = json.loads(raw)
    _validate(data, path)
    clips = data.get("clips")
    return Profile(
        contract=data["contract"],
        id=data["id"],
        yaws_deg=tuple(data["yaws_deg"]),
        elevation_deg=float(data["elevation_deg"]),
        pixels_per_metre=float(data["pixels_per_metre"]),
        frames=dict(data["frames"]),
        reduce_motion=bool(data["reduce_motion"]),
        canvas=data["canvas"],
        clips=tuple(clips) if clips is not None else None,
        sha256=mathutil.sha256_hex(raw),
        path=path,
    )


def canvas_size(profile: Profile) -> tuple[int, int]:
    """`(width, height)` pixels for `profile` (Appendix E's "canvas: derived", §1.6)."""
    return render.canvas_for_render_volume(profile.pixels_per_metre, profile.elevation_deg)


def sampled_frames(clip_meta: contract.Clip, profile: Profile) -> list[int]:
    """The frames of `clip_meta` (a `contract.Clip`) `profile` samples (design "The bake, frame
    by frame" step 1, `frames.stride` note): under `reduce_motion`, frame 0 of an idle clip and
    nothing of any other clip (§8.6); otherwise every frame (`frames.all`) or `0, s, 2s, ...` plus
    every marker frame plus, for a `once` clip, its last frame (the clip holds it)."""
    if profile.reduce_motion:
        return [0] if clip_meta.kind == "loop" and clip_meta.name.startswith("idle_") else []
    if profile.frames.get("all"):
        return list(range(clip_meta.frames))
    stride = profile.frames["stride"]
    frames = set(range(0, clip_meta.frames, stride))
    frames.update(clip_meta.markers.values())
    if clip_meta.kind == "once":
        frames.add(clip_meta.frames - 1)
    return sorted(frames)
