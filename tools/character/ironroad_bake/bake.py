"""One bake: appearance.json + profile.json -> bake_id ->
design/assets/character/bakes/<bake_id>/{atlas.json, sheet.png} (design "The bake,
frame by frame" and "Atlas format, schema 1", plan Task 6).
"""

from __future__ import annotations

import json
import multiprocessing
import time
from contextlib import nullcontext
from dataclasses import replace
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
_RIM_PX = 2  # the aura rim's width in the finished sprite
# Small enough that the last units end together, large enough that handing them out costs nothing.
_FRAMES_PER_UNIT = 4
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
    garment = repo_root / "design" / "assets" / "character" / "garments" / item_id / f"{item_id}.manifest.json"
    if garment.exists():
        return garment
    return repo_root / "design" / "assets" / "character" / "props" / item_id / f"{item_id}.manifest.json"


def _fingerprint(path: Path) -> str:
    return _read_json(path)["fingerprint"]


def _compute_bake_id(repo_root: Path, key: str, profile: profile_mod.Profile, worn: dict) -> str:
    body_fp = _fingerprint(repo_root / "design" / "assets" / "character" / "body" / "base_body.manifest.json")
    clips_fp = _fingerprint(repo_root / "design" / "assets" / "character" / "body" / "clips.manifest.json")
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
    `src` is partly transparent -- the aura rim -- go through the float64 maths (the same
    fancy-index trick `aura.rim_outline` uses): "over" leaves `dst` unchanged exactly wherever `src`
    is transparent, and is `src` exactly wherever it is opaque."""
    alpha = src[..., 3]
    out = np.where((alpha == 255)[..., None], src, dst)
    mask = (alpha > 0) & (alpha < 255)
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


def _downsample(ss_canvas: np.ndarray, ss: int) -> np.ndarray:
    """`render._downsample_premultiplied(ss_canvas, ss)`, bit for bit, summed in whole numbers a row
    and a column of each block at a time."""

    def summed(values: np.ndarray) -> np.ndarray:
        rows = sum(values[k::ss] for k in range(1, ss)) + values[0::ss]
        return sum(rows[:, k::ss] for k in range(1, ss)) + rows[:, 0::ss]

    alpha = ss_canvas[..., 3].astype(np.uint32)
    alpha_sum = summed(alpha)
    colour_sum = np.where(alpha_sum == 0, 1, alpha_sum).astype(np.float64)
    out = np.empty((*alpha_sum.shape, 4), dtype=np.uint8)
    for channel in range(3):
        # Never above 255, so there is nothing to clip.
        out[..., channel] = np.round(summed(ss_canvas[..., channel] * alpha) / colour_sum)
    out[..., 3] = np.round(alpha_sum / (ss * ss))
    return out


# --------------------------------------------------------------------------
# Per-frame layer rendering
# --------------------------------------------------------------------------


class _View:
    """One yaw of a bake. It keeps what every frame seen from there shares: the ground's shadow and
    glow, the halo's disc, the camp props, and where the atlas's fixed points land."""

    def __init__(self, camera: render.Camera, origin: tuple[float, float], canvas_w: int, canvas_h: int, a: float, tier_layers: tuple[str, ...]):
        self.camera = camera
        self.origin = origin
        self.canvas_w, self.canvas_h = canvas_w, canvas_h
        self.a = a
        self.tier_layers = tier_layers
        ss = _SUPERSAMPLE
        self.ss_camera = render.Camera(yaw_deg=camera.yaw_deg, elevation_deg=camera.elevation_deg, pixels_per_metre=camera.pixels_per_metre * ss)
        self._ground: tuple | None = None
        self._halo: tuple | None = None
        self._props: tuple | None = None

    def _under(self, ground: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
        """The contact shadow, pool and cast at `ground`, at the supersampled size and at the final
        one. The ground is a child of `root`, which never moves in the bake (§1.6)."""
        if self._ground is None or not np.array_equal(self._ground[0], ground):
            ss = _SUPERSAMPLE
            canvas = np.zeros((self.canvas_h * ss, self.canvas_w * ss, 4), dtype=np.uint8)
            where = (canvas, self.ss_camera, self.origin, self.ss_camera.pixels_per_metre, ground)
            aura.contact_shadow(*where)
            if "pool" in self.tier_layers:
                aura.pool(*where, self.a)
            if "cast" in self.tier_layers:
                aura.cast(*where, self.a)
            self._ground = (np.array(ground), canvas, _downsample(canvas, ss))
        return self._ground[1], self._ground[2]

    def _with_halo(self, layer: compose.Layer, centre: np.ndarray) -> tuple[list, list]:
        """`layer`'s batches and materials with the halo's disc after them.

        Appended, not prepended: raster.rasterize's z-test only overwrites a pixel on a *strictly*
        smaller depth, and its tie-break keeps the *lower* index in F. A literal depth tie -- the
        disc's edge exactly on the head's surface -- so resolves in the body's favour, consistent
        with §6's "sits behind the head". In every other pixel the real depths decide."""
        if self._halo is None:
            materials: list[raster.Material] = []
            self._halo = (_halo_batches(materials, *aura.halo_disc(np.zeros(3), self.camera)), materials)
        disc, colours = self._halo
        first = len(layer.materials)
        placed = [replace(b, V=centre + b.V, material_index=first + b.material_index) for b in disc]
        return layer.batches + placed, layer.materials + colours

    def character(self, geo: dict, key_hex: str, frame: int, reduce_motion: bool) -> np.ndarray:
        ss = _SUPERSAMPLE
        under, under_final = self._under(geo["sockets"]["ground"])
        final = under_final.copy()
        layer = geo["character"]
        batches, materials = layer.batches, layer.materials
        if geo["halo_visible"] and "halo" in self.tier_layers:
            batches, materials = self._with_halo(layer, geo["sockets"]["halo"])
        width, height = self.canvas_w * ss, self.canvas_h * ss
        if batches:
            V, F, N, UV, MPT = _flatten_batches(batches)
            # Room for the rim, and for the second pixel of a mote on the last row or column.
            window = raster.covered_window(V, self.ss_camera, width, height, self.origin, margin=_RIM_PX * ss + 2, align=ss)
            geom = raster.rasterize(
                V, F, self.ss_camera, width, height, self.origin,
                normals=N, uvs=UV, materials_per_tri=MPT, materials=materials, textures=layer.textures, window=window,
            )
            # Rim must outline the character's own silhouette, not the canvas
            # the aura pool/cast have already extended -- both are gold, so on
            # the composited canvas rim_outline's dilate-then-subtract finds the
            # POOL's outer edge instead and draws a ring around that (measured:
            # 36% of ring pixels landed over 6px from any character pixel).
            # Drawing it onto `geom` (character alpha only) before compositing
            # fixes the mask; compositing `geom` last still puts the rim
            # visually on top of pool/cast wherever they overlap.
            if "rim" in self.tier_layers:
                aura.rim_outline(geom, self.a, width_px=_RIM_PX * ss)
        else:
            window = (0, 0, width, height)
            geom = np.zeros((height, width, 4), dtype=np.uint8)
        x0, y0, x1, y1 = window
        canvas = _composite_over(under[y0:y1, x0:x1], geom)

        if "motes" in self.tier_layers:
            # Same bug, same fix: bound motes by the character's own alpha
            # (`geom`), not the pool-extended canvas (measured: 79% of mote
            # pixels landed off the character). Drawn onto the composited
            # canvas, on top of everything, once the bounds are right.
            covered = geom[..., 3] > 0
            rows = np.flatnonzero(covered.any(axis=1))
            cols = np.flatnonzero(covered.any(axis=0))
            bounds = (0, 0, width, height)
            if rows.size:
                bounds = (x0 + int(cols[0]), y0 + int(rows[0]), x0 + int(cols[-1]), y0 + int(rows[-1]))
            aura.motes(canvas, key_hex, bounds, self.a, frame, reduce_motion, corner=(x0, y0))

        final[y0 // ss : y1 // ss, x0 // ss : x1 // ss] = _downsample(canvas, ss)
        return final

    def props(self, geo: dict) -> np.ndarray | None:
        """The camp props' layer. They stand on children of `root`, so from one yaw a set of them is
        drawn once and used until the set changes."""
        layer = geo["props"]
        if layer is None or not layer.batches:
            return None
        V, F, N, UV, MPT = _flatten_batches(layer.batches)
        if self._props is None or not np.array_equal(self._props[0], V):
            ss = _SUPERSAMPLE
            width, height = self.canvas_w * ss, self.canvas_h * ss
            x0, y0, x1, y1 = window = raster.covered_window(V, self.ss_camera, width, height, self.origin, margin=0, align=ss)
            geom = raster.rasterize(
                V, F, self.ss_camera, width, height, self.origin,
                normals=N, uvs=UV, materials_per_tri=MPT, materials=layer.materials, textures=layer.textures, window=window,
            )
            final = np.zeros((self.canvas_h, self.canvas_w, 4), dtype=np.uint8)
            final[y0 // ss : y1 // ss, x0 // ss : x1 // ss] = _downsample(geom, ss)
            self._props = (V, final)
        return self._props[1]


# --------------------------------------------------------------------------
# One work unit -- a few frames of one clip, from every yaw, because posing
# and dressing a frame is the same from all of them. `--jobs` parallelises
# over these. Shared by the serial path (called directly, in a loop) and the
# parallel path (called in a worker process via `_worker_call`), so the two
# paths cannot drift.
# --------------------------------------------------------------------------


class _Studio:
    """Everything a unit needs that no unit changes: loaded once per process."""

    def __init__(self, repo_root, worn: dict, levels: dict, profile_path, a: float, tier_layers, key: str):
        self.assets = compose.load_assets(Path(repo_root), worn)
        self.rig = compose.build_rig(self.assets.body)
        self.state = compose.appearance_state(levels, worn)
        self.profile = profile_mod.load_profile(Path(profile_path))
        self.key = key
        canvas_w, canvas_h = profile_mod.canvas_size(self.profile)
        self.views = {}
        for yaw in self.profile.yaws_deg:
            camera = render.Camera(yaw_deg=float(yaw), elevation_deg=self.profile.elevation_deg, pixels_per_metre=self.profile.pixels_per_metre)
            self.views[yaw] = _View(camera, _render_volume_origin(camera), canvas_w, canvas_h, a, tier_layers)

    def shoot(self, clip_name: str, frames: tuple[int, ...]) -> list[dict]:
        """For each frame, by yaw: `(halo_px, (sprite, origin), (sprite, origin) | None)`, the character
        and then its props."""
        shots = []
        for frame in frames:
            posed = compose.pose_frame(self.assets, self.rig, self.state, clip_name, frame)
            by_yaw = {}
            for yaw, view in self.views.items():
                geo = compose.facing(posed, view.camera)
                props = view.props(geo)
                by_yaw[yaw] = (
                    _project_px(geo["sockets"]["halo"], view.camera, view.origin, self.profile.pixels_per_metre),
                    atlas_mod.crop(view.character(geo, self.key, frame, self.profile.reduce_motion)),
                    atlas_mod.crop(props) if props is not None else None,
                )
            shots.append(by_yaw)
        return shots


# Populated once per worker *process* by `_init_worker` (spawn, not fork --
# see `bake`'s docstring): a fresh interpreter imports this module, calls
# `_init_worker` once, and every subsequent `_worker_call` in that process
# reuses the same studio rather than loading it again per unit.
_WORKER: dict = {}


def _init_worker(*studio) -> None:
    _WORKER["studio"] = _Studio(*studio)


def _worker_call(unit):
    return _WORKER["studio"].shoot(*unit)


# --------------------------------------------------------------------------
# The bake
# --------------------------------------------------------------------------


def _lay_out(frames_by_clip: dict[str, list[int]], yaws: tuple[int, ...], shots: list[dict]) -> tuple[list[dict], int, list[np.ndarray]]:
    """`(clips, how many sprites, sheets)`: the atlas's `clips` entries over the packed sheets.
    `shots` has every clip's frames one after another; the sprites are packed clip by clip, yaw by yaw,
    frame by frame, a frame's character before its props."""
    sprites: list[np.ndarray] = []
    pending: list[tuple[dict, str, tuple[int, int]]] = []
    clips_out: list[dict] = []
    left = iter(shots)
    for clip_name, frames in frames_by_clip.items():
        clip_meta = contract.clip_by_name(clip_name)
        shot = [next(left) for _ in frames]
        by_yaw: dict[str, list[dict]] = {}
        for yaw in yaws:
            entries = by_yaw[str(yaw)] = []
            for frame, seen in zip(frames, shot):
                halo_px, character, props = seen[yaw]
                entry = {"frame": frame, "halo": halo_px, "character": None, "props": None}
                for layer_key, cropped in (("character", character), ("props", props)):
                    if cropped is not None:
                        sprites.append(cropped[0])
                        pending.append((entry, layer_key, cropped[1]))
                entries.append(entry)
        clips_out.append({
            "name": clip_name,
            "kind": clip_meta.kind,
            "frames": clip_meta.frames,
            "fps": contract.FPS,
            "sampled_frames": frames,
            "markers": dict(clip_meta.markers),
            "root_motion_z_m_per_cycle": clip_meta.root_motion_z,
            "frames_by_yaw": by_yaw,
        })

    rects, sheets = atlas_mod.pack(sprites, max_width=_MAX_SHEET_WIDTH, max_height=_MAX_SHEET_HEIGHT)
    for (entry, layer_key, origin), rect in zip(pending, rects):
        entry[layer_key] = {
            "x": rect["x"], "y": rect["y"], "w": rect["w"], "h": rect["h"], "page": rect["page"],
            "origin": [origin[0], origin[1]],
        }
    return clips_out, len(sprites), sheets


def bake(appearance_path, profile_path, out_root=None, force: bool = False, jobs: int = 1) -> Path:
    """Bake one `(appearance, profile)` pair (design "The bake, frame by frame"): read inputs,
    compute the bake id, skip if already baked (unless `force`), else render every `(clip, frame,
    yaw)` per the profile, pack the sprites and write `atlas.json`/`sheet.png` under
    `out_root/<bake_id>/`. Returns that directory. Prints the bake id, sprite count and wall time.

    `jobs` (default 1, serial) distributes units of a few frames, each seen from every yaw, across a
    `multiprocessing` pool of that many worker processes, each loading the assets once
    (`_init_worker`) and reusing them for every unit it's given; the pages of the finished sheet are
    then compressed in the same pool. Uses the `spawn` start method rather than the (faster to start)
    `fork`: this numpy build's BLAS is Accelerate, and forking a process that has already called into
    Accelerate is a known source of deadlocks/crashes in the child on macOS -- spawn re-imports
    cleanly instead. `pool.map` preserves input order in its result list regardless of which worker
    finishes which unit first, and the caller below still reassembles the atlas by iterating
    `clip_names`/`profile.yaws_deg` in their own fixed order -- so packing order, and therefore every
    byte of `sheet_<n>.png`/`atlas.json`, does not depend on `jobs` at all."""
    appearance_path = Path(appearance_path)
    profile_path = Path(profile_path)
    out_root = Path(out_root) if out_root is not None else REPO_ROOT / "design" / "assets" / "character" / "bakes"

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
    frames_by_clip = {name: profile_mod.sampled_frames(contract.clip_by_name(name), profile) for name in clip_names}
    units = [
        (name, tuple(frames[i : i + _FRAMES_PER_UNIT])) for name, frames in frames_by_clip.items() for i in range(0, len(frames), _FRAMES_PER_UNIT)
    ]
    studio = (str(REPO_ROOT), worn, levels, str(profile_path), a, tier_layers, key)

    with multiprocessing.get_context("spawn").Pool(jobs, _init_worker, studio) if jobs and jobs > 1 else nullcontext() as pool:
        # One at a time: a worker that finishes early takes the next unit, and nobody is left with a queue.
        shots = pool.map(_worker_call, units, chunksize=1) if pool else [here.shoot(*unit) for here in [_Studio(*studio)] for unit in units]
        clips_out, sprites, sheets = _lay_out(frames_by_clip, profile.yaws_deg, [shot for unit in shots for shot in unit])
        ground_by_yaw, sockets_by_yaw = {}, {}
        for yaw in profile.yaws_deg:
            camera = render.Camera(yaw_deg=float(yaw), elevation_deg=profile.elevation_deg, pixels_per_metre=profile.pixels_per_metre)
            place = (camera, _render_volume_origin(camera), profile.pixels_per_metre)
            ground_by_yaw[str(yaw)] = _project_px((0.0, 0.0, 0.0), *place)
            sockets_by_yaw[str(yaw)] = {name: _project_px(_root_child_position(name), *place) for name in _ROOT_CHILD_SOCKETS}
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
        atlas_mod.write_atlas(out_dir, atlas_dict, sheets, pool)

    elapsed = time.perf_counter() - start
    print(f"{bake_id}: {sprites} sprites, {elapsed:.1f}s -> {out_dir}")
    return out_dir
