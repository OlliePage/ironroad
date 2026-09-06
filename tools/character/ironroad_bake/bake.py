"""One bake: appearance.json + profile.json -> bake_id ->
assets/character/bakes/<bake_id>/{atlas.json, sheet.png} (design "The bake,
frame by frame" and "Atlas format, schema 1", plan Task 6).
"""

from __future__ import annotations

import json
import multiprocessing
import time
from pathlib import Path

import numpy as np

from ironroad_character import appearance as appearance_mod
from ironroad_character import contract, render
from . import atlas as atlas_mod
from . import aura
from . import compose
from . import profile as profile_mod
from . import raster

__all__ = ["bake", "REPO_ROOT"]

REPO_ROOT = Path(__file__).resolve().parents[3]
_SUPERSAMPLE = 3
# M5: a page is at most this large (the GPU texture-size limit, and a sane
# decoded-memory bound); overridable per call by monkeypatching these two
# names (used by tests that force paging on a tiny sprite set).
_MAX_SHEET_WIDTH = atlas_mod.DEFAULT_MAX_WIDTH
_MAX_SHEET_HEIGHT = atlas_mod.DEFAULT_MAX_HEIGHT
_ROOT_CHILD_SOCKETS = ("pet", "fire", "bedroll", "pack_ground")


# --------------------------------------------------------------------------
# Fingerprints (§9.5): read straight from the committed manifests.
# --------------------------------------------------------------------------


def _read_json(path) -> dict:
    return json.loads(Path(path).read_text(encoding="utf-8"))


def _item_manifest_path(repo_root: Path, item_id: str) -> Path:
    garment = repo_root / "assets" / "character" / "garments" / item_id / f"{item_id}.manifest.json"
    if garment.exists():
        return garment
    return repo_root / "assets" / "character" / "props" / item_id / f"{item_id}.manifest.json"


def _fingerprint(path: Path) -> str:
    return _read_json(path)["fingerprint"]


def _compute_bake_id(repo_root: Path, key: str, profile: profile_mod.Profile, worn: dict) -> str:
    body_fp = _fingerprint(repo_root / "assets" / "character" / "body" / "base_body.manifest.json")
    clips_fp = _fingerprint(repo_root / "assets" / "character" / "body" / "clips.manifest.json")
    worn_fps = [_fingerprint(_item_manifest_path(repo_root, worn[slot.id])) for slot in contract.SLOTS if worn.get(slot.id)]
    camp_fps = [_fingerprint(_item_manifest_path(repo_root, p.id)) for p in contract.CAMP_PROPS]
    return appearance_mod.bake_id(key, profile.sha256, body_fp, clips_fp, worn_fps, camp_fps)


# --------------------------------------------------------------------------
# Camera / canvas
# --------------------------------------------------------------------------


def _render_volume_origin(camera: render.Camera) -> tuple[float, float]:
    """The screen-metre origin (top-left of pixel (0,0)) for the §1.6-derived render-volume
    canvas at `camera`'s yaw/elevation: the render volume's own 8 corners, centred within the
    (possibly slightly larger, from `canvas_for_render_volume`'s ceiling) canvas -- the design
    names the canvas *size* formula but not this centring choice; this module's own resolution of
    that gap, reported as such."""
    (x0, x1), (y0, y1), (z0, z1) = contract.RENDER_VOLUME
    corners = np.array([[x, y, z] for x in (x0, x1) for y in (y0, y1) for z in (z0, z1)], dtype=np.float64)
    screen, _ = render.project(corners, camera)
    lo = screen.min(axis=0)
    hi = screen.max(axis=0)
    width, height = render.canvas_for_render_volume(camera.pixels_per_metre, camera.elevation_deg)
    extra_w = width / camera.pixels_per_metre - (hi[0] - lo[0])
    extra_h = height / camera.pixels_per_metre - (hi[1] - lo[1])
    return (float(lo[0] - extra_w / 2.0), float(hi[1] + extra_h / 2.0))


def _project_px(world_point, camera: render.Camera, origin: tuple[float, float], ppm: float) -> list[float]:
    screen, _ = render.project(np.asarray([world_point], dtype=np.float64), camera)
    px = (screen[0, 0] - origin[0]) * ppm
    py = (origin[1] - screen[0, 1]) * ppm
    return [float(px), float(py)]


def _root_child_position(socket_short_name: str) -> np.ndarray:
    """Rest world position of `socket_<socket_short_name>` (a child of `root`, which never moves
    in the bake, §1.6): frame-independent, so `ground_by_yaw`/`sockets_by_yaw` only need computing
    once per yaw, not once per frame."""
    socket = next(s for s in contract.SOCKETS if s.name == f"socket_{socket_short_name}")
    return np.array(socket.position, dtype=np.float64)


# --------------------------------------------------------------------------
# Batches -> one rasterize() call
# --------------------------------------------------------------------------


def _flatten_batches(batches: list[compose.Batch]):
    Vs, Fs, Ns, UVs, MPT = [], [], [], [], []
    offset = 0
    for b in batches:
        n = b.V.shape[0]
        Vs.append(b.V)
        Fs.append(b.F + offset)
        Ns.append(b.normals if b.normals is not None else np.zeros((n, 3)))
        UVs.append(b.uvs if b.uvs is not None else np.zeros((n, 2)))
        MPT.append(np.full(b.F.shape[0], b.material_index, dtype=np.int64))
        offset += n
    return (
        np.concatenate(Vs, axis=0),
        np.concatenate(Fs, axis=0),
        np.concatenate(Ns, axis=0),
        np.concatenate(UVs, axis=0),
        np.concatenate(MPT, axis=0),
    )


def _halo_batches(materials: list, halo_V: np.ndarray, halo_F: np.ndarray, halo_C: np.ndarray) -> list[compose.Batch]:
    """One `Batch` per distinct halo band colour, each a fresh `unlit=True` material appended to
    `materials` in place (design step 4: the halo is z-tested with the rest of the scene but not
    shaded like it -- see raster.Material.unlit)."""
    color_to_idx: dict[tuple[int, int, int], int] = {}
    tri_mat_idx = np.empty(halo_F.shape[0], dtype=np.int64)
    for row in range(halo_F.shape[0]):
        c = tuple(int(x) for x in halo_C[row])
        if c not in color_to_idx:
            idx = len(materials)
            materials.append(raster.Material(base_color=(c[0] / 255.0, c[1] / 255.0, c[2] / 255.0, 1.0), unlit=True))
            color_to_idx[c] = idx
        tri_mat_idx[row] = color_to_idx[c]
    batches = []
    for mat_idx in sorted(set(tri_mat_idx.tolist())):
        mask = tri_mat_idx == mat_idx
        batches.append(compose.Batch(V=halo_V, F=halo_F[mask], normals=None, uvs=None, material_index=mat_idx))
    return batches


def _composite_over(dst: np.ndarray, src: np.ndarray) -> np.ndarray:
    """Straight-alpha "src over dst" (the same maths as render.contact_sheet). Only pixels where
    `src`'s own alpha is nonzero go through the float64 maths (the same fancy-index trick
    `aura.rim_outline` uses): wherever `src` is transparent, "over" leaves `dst` unchanged exactly,
    and on a render-volume-sized canvas the character's own silhouette is usually a small fraction
    of it."""
    out = dst.copy()
    mask = src[..., 3] > 0
    if not mask.any():
        return out
    d = dst[mask].astype(np.float64)
    s = src[mask].astype(np.float64)
    sa = s[:, 3:4] / 255.0
    da = d[:, 3:4] / 255.0
    out_a = sa + da * (1.0 - sa)
    safe_a = np.where(out_a == 0, 1.0, out_a)
    out_rgb = (s[:, :3] * sa + d[:, :3] * da * (1.0 - sa)) / safe_a
    blended = np.concatenate([out_rgb, out_a * 255.0], axis=-1)
    out[mask] = np.clip(np.round(blended), 0, 255).astype(np.uint8)
    return out


def _downsample_region(ss_canvas: np.ndarray, ss: int, margin_final_px: int = 4) -> np.ndarray:
    """`render._downsample_premultiplied(ss_canvas, ss)`, but the per-pixel averaging only runs
    over `ss_canvas`'s own alpha bbox (plus a margin, in final-resolution pixels, rounded outward
    to whole `ss`-sized blocks so every touched output pixel's full input block is included) --
    everywhere else in the returned canvas is left at zero, which is what the full downsample would
    produce there too, since `_downsample_premultiplied` computes each output pixel independently
    from its own `ss x ss` input block. On a render-volume-sized canvas the sprite itself is
    usually a small fraction of it, so this is the same "touch only what's covered" saving as
    `_composite_over`'s, just for the downsample step."""
    hs, ws = ss_canvas.shape[0], ss_canvas.shape[1]
    h, w = hs // ss, ws // ss
    out = np.zeros((h, w, 4), dtype=np.uint8)
    alpha_mask = ss_canvas[..., 3] > 0
    if not alpha_mask.any():
        return out
    rows = np.where(alpha_mask.any(axis=1))[0]
    cols = np.where(alpha_mask.any(axis=0))[0]
    margin = margin_final_px * ss
    y0 = max(((int(rows.min()) - margin) // ss) * ss, 0)
    x0 = max(((int(cols.min()) - margin) // ss) * ss, 0)
    y1 = min(-(-(int(rows.max()) + 1 + margin) // ss) * ss, hs)
    x1 = min(-(-(int(cols.max()) + 1 + margin) // ss) * ss, ws)
    out[y0 // ss : y1 // ss, x0 // ss : x1 // ss] = render._downsample_premultiplied(ss_canvas[y0:y1, x0:x1], ss)
    return out


# --------------------------------------------------------------------------
# Per-frame layer rendering
# --------------------------------------------------------------------------


def _render_character_layer(
    geo: dict, camera: render.Camera, origin: tuple[float, float], canvas_w: int, canvas_h: int,
    a: float, tier_layers: tuple[str, ...], key_hex: str, frame: int, reduce_motion: bool,
) -> np.ndarray:
    ss = _SUPERSAMPLE
    ss_camera = render.Camera(yaw_deg=camera.yaw_deg, elevation_deg=camera.elevation_deg, pixels_per_metre=camera.pixels_per_metre * ss)
    ss_ppm = ss_camera.pixels_per_metre
    canvas = np.zeros((canvas_h * ss, canvas_w * ss, 4), dtype=np.uint8)

    ground = geo["sockets"]["ground"]
    aura.contact_shadow(canvas, ss_camera, origin, ss_ppm, ground)
    if "pool" in tier_layers:
        aura.pool(canvas, ss_camera, origin, ss_ppm, ground, a)
    if "cast" in tier_layers:
        aura.cast(canvas, ss_camera, origin, ss_ppm, ground, a)

    layer = geo["character"]
    materials = list(layer.materials)
    batches = list(layer.batches)
    if geo["halo_visible"] and "halo" in tier_layers:
        halo_V, halo_F, halo_C = aura.halo_disc(geo["sockets"]["halo"], camera)
        # Appended, not prepended: raster.rasterize's z-test only overwrites
        # a pixel on a *strictly* smaller depth, and its tie-break keeps the
        # *lower* index in F (render.rasterize's sequential "<" test does the
        # same). Appending the halo's triangles after the body's means a
        # literal depth tie -- the disc's edge exactly coincident with the
        # head surface, which real geometry essentially never produces
        # exactly, but which is the only case this ordering actually
        # decides -- resolves in the body's favour, consistent with §6's
        # "sits behind the head" (the disc never wins a tie against it). In
        # every non-tied pixel the real computed depths decide it regardless
        # of this order.
        batches = batches + _halo_batches(materials, halo_V, halo_F, halo_C)

    geom = None
    if batches:
        V, F, N, UV, MPT = _flatten_batches(batches)
        geom = raster.rasterize(
            V, F, ss_camera, canvas.shape[1], canvas.shape[0], origin,
            normals=N, uvs=UV, materials_per_tri=MPT, materials=materials, textures=layer.textures,
        )
        # Rim must outline the character's own silhouette, not the canvas
        # the aura pool/cast have already extended -- both are gold, so on
        # the composited canvas rim_outline's dilate-then-subtract finds the
        # POOL's outer edge instead and draws a ring around that (measured:
        # 36% of ring pixels landed over 6px from any character pixel).
        # Drawing it onto `geom` (character alpha only) before compositing
        # fixes the mask; compositing `geom` last still puts the rim
        # visually on top of pool/cast wherever they overlap.
        if "rim" in tier_layers:
            aura.rim_outline(geom, a, width_px=2.0 * ss)
        canvas = _composite_over(canvas, geom)

    if "motes" in tier_layers:
        # Same bug, same fix: bound motes by the character's own alpha
        # (`geom`), not the pool-extended `canvas` (measured: 79% of mote
        # pixels landed off the character). Drawn onto the final composited
        # canvas, on top of everything, once the bounds are right.
        if geom is not None and (geom[..., 3] > 0).any():
            alpha_mask = geom[..., 3] > 0
            rows = np.where(alpha_mask.any(axis=1))[0]
            cols = np.where(alpha_mask.any(axis=0))[0]
            bounds = (int(cols.min()), int(rows.min()), int(cols.max()), int(rows.max()))
        else:
            bounds = (0, 0, canvas.shape[1], canvas.shape[0])
        aura.motes(canvas, key_hex, bounds, a, frame, reduce_motion)

    return _downsample_region(canvas, ss)


def _render_props_layer(geo: dict, camera: render.Camera, origin: tuple[float, float], canvas_w: int, canvas_h: int) -> np.ndarray | None:
    layer = geo["props"]
    if layer is None or not layer.batches:
        return None
    ss = _SUPERSAMPLE
    ss_camera = render.Camera(yaw_deg=camera.yaw_deg, elevation_deg=camera.elevation_deg, pixels_per_metre=camera.pixels_per_metre * ss)
    V, F, N, UV, MPT = _flatten_batches(layer.batches)
    geom = raster.rasterize(
        V, F, ss_camera, canvas_w * ss, canvas_h * ss, origin,
        normals=N, uvs=UV, materials_per_tri=MPT, materials=layer.materials, textures=layer.textures,
    )
    return _downsample_region(geom, ss)


# --------------------------------------------------------------------------
# One (clip, yaw) work unit -- the unit `--jobs` parallelises over. Shared by
# the serial path (called directly, in a loop) and the parallel path (called
# in a worker process via `_worker_call`), so the two paths cannot drift.
# --------------------------------------------------------------------------


def _process_clip_yaw(assets, rig, state, profile, clip_name: str, yaw, a: float, tier_layers, key: str, canvas_w: int, canvas_h: int):
    camera = render.Camera(yaw_deg=float(yaw), elevation_deg=profile.elevation_deg, pixels_per_metre=profile.pixels_per_metre)
    origin = _render_volume_origin(camera)
    clip_meta = contract.clip_by_name(clip_name)
    frames = profile_mod.sampled_frames(clip_meta, profile)
    ground_px = _project_px((0.0, 0.0, 0.0), camera, origin, profile.pixels_per_metre)
    sockets_px = {
        name: _project_px(_root_child_position(name), camera, origin, profile.pixels_per_metre) for name in _ROOT_CHILD_SOCKETS
    }

    frame_results = []
    for frame in frames:
        geo = compose.frame_geometry(assets, rig, state, clip_name, frame, float(yaw), profile)
        halo_px = _project_px(geo["sockets"]["halo"], camera, origin, profile.pixels_per_metre)
        char_full = _render_character_layer(geo, camera, origin, canvas_w, canvas_h, a, tier_layers, key, frame, profile.reduce_motion)
        props_full = _render_props_layer(geo, camera, origin, canvas_w, canvas_h)

        char_cropped, char_origin = atlas_mod.crop(char_full)
        props_entry = None
        if props_full is not None:
            props_cropped, props_origin = atlas_mod.crop(props_full)
            props_entry = (props_cropped, props_origin)
        frame_results.append((frame, halo_px, (char_cropped, char_origin), props_entry))

    return clip_name, yaw, frames, ground_px, sockets_px, frame_results


# Populated once per worker *process* by `_init_worker` (spawn, not fork --
# see `bake`'s docstring): a fresh interpreter imports this module, calls
# `_init_worker` once, and every subsequent `_worker_call` in that process
# reuses the same loaded assets/rig/state/profile rather than reloading them
# per work unit.
_WORKER: dict = {}


def _init_worker(repo_root: str, worn: dict, levels: dict, profile_path: str) -> None:
    assets = compose.load_assets(Path(repo_root), worn)
    _WORKER["assets"] = assets
    _WORKER["rig"] = compose.build_rig(assets.body)
    _WORKER["state"] = compose.appearance_state(levels, worn)
    _WORKER["profile"] = profile_mod.load_profile(Path(profile_path))


def _worker_call(args):
    clip_name, yaw, a, tier_layers, key, canvas_w, canvas_h = args
    return _process_clip_yaw(_WORKER["assets"], _WORKER["rig"], _WORKER["state"], _WORKER["profile"], clip_name, yaw, a, tier_layers, key, canvas_w, canvas_h)


# --------------------------------------------------------------------------
# The bake
# --------------------------------------------------------------------------


def bake(appearance_path, profile_path, out_root=None, force: bool = False, jobs: int = 1) -> Path:
    """Bake one `(appearance, profile)` pair (design "The bake, frame by frame"): read inputs,
    compute the bake id, skip if already baked (unless `force`), else render every `(clip, frame,
    yaw)` per the profile, pack the sprites and write `atlas.json`/`sheet.png` under
    `out_root/<bake_id>/`. Returns that directory. Prints the bake id, sprite count and wall time.

    `jobs` (default 1, serial) distributes work over `(clip, yaw)` units -- each with its own
    frame loop -- across a `multiprocessing` pool of that many worker processes, each loading the
    assets once (`_init_worker`) and reusing them for every unit it's given. Uses the `spawn` start
    method rather than the (faster to start) `fork`: this numpy build's BLAS is Accelerate, and
    forking a process that has already called into Accelerate is a known source of deadlocks/
    crashes in the child on macOS -- spawn re-imports cleanly instead. `pool.map` preserves input
    order in its result list regardless of which worker finishes which unit first, and the caller
    below still reassembles the atlas by iterating `clip_names`/`profile.yaws_deg` in their own
    fixed order rather than trusting that alone -- so packing order, and therefore every byte of
    `sheet.png`/`atlas.json`, does not depend on `jobs` at all."""
    appearance_path = Path(appearance_path)
    profile_path = Path(profile_path)
    out_root = Path(out_root) if out_root is not None else REPO_ROOT / "assets" / "character" / "bakes"

    appearance_input = _read_json(appearance_path)
    levels = appearance_input["levels"]
    worn = appearance_input.get("worn", {}) or {}
    profile = profile_mod.load_profile(profile_path)

    channels = appearance_mod.channels_from_levels(levels)
    aura_tier = appearance_mod.aura_tier(int(levels["prayer"]))
    key = appearance_mod.appearance_key(channels, worn, aura_tier)
    a = appearance_mod.display(channels["prayer"]) / 1000.0
    tier_layers = contract.AURA_TIERS[aura_tier].layers

    bake_id = _compute_bake_id(REPO_ROOT, key, profile, worn)
    out_dir = out_root / bake_id
    if (out_dir / "atlas.json").exists() and not force:
        print(f"{bake_id}: already baked at {out_dir}, skipping (--force to rebake)")
        return out_dir

    start = time.perf_counter()
    clip_names = list(profile.clips) if profile.clips else [c.name for c in contract.CLIPS]
    canvas_w, canvas_h = profile_mod.canvas_size(profile)
    work_units = [(clip_name, yaw, a, tier_layers, key, canvas_w, canvas_h) for clip_name in clip_names for yaw in profile.yaws_deg]

    if jobs and jobs > 1:
        ctx = multiprocessing.get_context("spawn")
        with ctx.Pool(processes=jobs, initializer=_init_worker, initargs=(str(REPO_ROOT), worn, levels, str(profile_path))) as pool:
            raw_results = pool.map(_worker_call, work_units)
    else:
        assets = compose.load_assets(REPO_ROOT, worn)
        rig = compose.build_rig(assets.body)
        state = compose.appearance_state(levels, worn)
        raw_results = [_process_clip_yaw(assets, rig, state, profile, *unit) for unit in work_units]

    results_by_clip_yaw = {(clip_name, yaw): result for (clip_name, yaw, *result) in raw_results}

    sprite_arrays: list[np.ndarray] = []
    pending: list[tuple[dict, str, tuple[int, int]]] = []
    ground_by_yaw: dict[str, list[float]] = {}
    sockets_by_yaw: dict[str, dict[str, list[float]]] = {}
    clips_out: list[dict] = []

    for clip_name in clip_names:
        clip_meta = contract.clip_by_name(clip_name)
        clip_entry = {
            "name": clip_name,
            "kind": clip_meta.kind,
            "frames": clip_meta.frames,
            "fps": contract.FPS,
            "sampled_frames": profile_mod.sampled_frames(clip_meta, profile),
            "markers": dict(clip_meta.markers),
            "root_motion_z_m_per_cycle": clip_meta.root_motion_z,
            "frames_by_yaw": {},
        }
        for yaw in profile.yaws_deg:
            frames, ground_px, sockets_px, frame_results = results_by_clip_yaw[(clip_name, yaw)]
            yaw_key = str(yaw)
            if yaw_key not in ground_by_yaw:
                ground_by_yaw[yaw_key] = ground_px
                sockets_by_yaw[yaw_key] = sockets_px

            frame_entries = []
            for frame, halo_px, (char_cropped, char_origin), props_entry in frame_results:
                frame_entry = {"frame": frame, "halo": halo_px, "character": None, "props": None}

                sprite_arrays.append(char_cropped)
                pending.append((frame_entry, "character", char_origin))

                if props_entry is not None:
                    props_cropped, props_origin = props_entry
                    sprite_arrays.append(props_cropped)
                    pending.append((frame_entry, "props", props_origin))

                frame_entries.append(frame_entry)

            clip_entry["frames_by_yaw"][yaw_key] = frame_entries
        clips_out.append(clip_entry)

    rects, sheets = atlas_mod.pack(sprite_arrays, max_width=_MAX_SHEET_WIDTH, max_height=_MAX_SHEET_HEIGHT)
    for (frame_entry, layer_key, origin), rect in zip(pending, rects):
        frame_entry[layer_key] = {
            "x": rect["x"], "y": rect["y"], "w": rect["w"], "h": rect["h"], "page": rect["page"],
            "origin": [origin[0], origin[1]],
        }

    sheets_meta = [{"file": f"sheet_{i}.png", "width": int(s.shape[1]), "height": int(s.shape[0])} for i, s in enumerate(sheets)]
    atlas_dict = {
        "schema": 1,
        "contract": contract.CONTRACT_VERSION,
        "bake_id": bake_id,
        "appearance_key": key,
        "appearance": appearance_input,
        "profile": _read_json(profile_path),
        "canvas": {"width": canvas_w, "height": canvas_h, "pixels_per_metre": profile.pixels_per_metre, "elevation_deg": profile.elevation_deg},
        "yaws_deg": list(profile.yaws_deg),
        "ground_by_yaw": ground_by_yaw,
        "sockets_by_yaw": sockets_by_yaw,
        "layers": ["character", "props"],
        "sheet": sheets_meta[0],  # page 0, kept for a reader that predates paging (M5)
        "sheets": sheets_meta,
        "clips": clips_out,
    }
    atlas_mod.write_atlas(out_dir, atlas_dict, sheets)

    elapsed = time.perf_counter() - start
    print(f"{bake_id}: {len(sprite_arrays)} sprites, {elapsed:.1f}s -> {out_dir}")
    return out_dir
