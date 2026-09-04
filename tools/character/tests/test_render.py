"""Unit tests for ironroad_character.render: the orthographic z-buffer rasteriser
and the zlib-only PNG writer. Verifies the §1.6 camera convention (yaw about +Y,
elevation above the ground plane) against an independent geometric oracle for a
unit cube, and round-trips a rendered PNG through a tiny pure-Python decoder
(struct + zlib only — no PIL, no imageio) written entirely in this file.
"""

from __future__ import annotations

import math
import struct
import zlib

import numpy as np
import pytest

from ironroad_character import contract, render


# --------------------------------------------------------------------------
# A tiny pure-Python PNG reader (8-bit RGBA, non-interlaced only), used only
# to verify render.write_png's output. Not part of the package under test.
# --------------------------------------------------------------------------


def _paeth(a: int, b: int, c: int) -> int:
    p = a + b - c
    pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    if pb <= pc:
        return b
    return c


def read_png_rgba(path: str) -> np.ndarray:
    """Decode an 8-bit, non-interlaced, colour-type-6 (RGBA) PNG into an (H, W, 4) uint8 array."""
    with open(path, "rb") as f:
        data = f.read()
    assert data[:8] == b"\x89PNG\r\n\x1a\n", "bad PNG signature"
    pos = 8
    idat = bytearray()
    width = height = None
    bit_depth = color_type = None
    while pos < len(data):
        (length,) = struct.unpack(">I", data[pos : pos + 4])
        tag = data[pos + 4 : pos + 8]
        chunk = data[pos + 8 : pos + 8 + length]
        crc_stored = struct.unpack(">I", data[pos + 8 + length : pos + 12 + length])[0]
        assert zlib.crc32(tag + chunk) == crc_stored, f"bad CRC on {tag!r} chunk"
        if tag == b"IHDR":
            width, height, bit_depth, color_type, _, _, interlace = struct.unpack(">IIBBBBB", chunk)
            assert bit_depth == 8, "reader only handles 8-bit depth"
            assert color_type == 6, "reader only handles RGBA (colour type 6)"
            assert interlace == 0, "reader only handles non-interlaced"
        elif tag == b"IDAT":
            idat.extend(chunk)
        elif tag == b"IEND":
            break
        pos += 12 + length
    assert width is not None, "no IHDR chunk found"

    raw = zlib.decompress(bytes(idat))
    bpp = 4  # bytes per pixel for RGBA-8
    stride = width * bpp
    out = np.zeros((height, width, 4), dtype=np.uint8)
    prev = bytearray(stride)
    offset = 0
    for row in range(height):
        filter_type = raw[offset]
        offset += 1
        line = bytearray(raw[offset : offset + stride])
        offset += stride
        for i in range(stride):
            a = line[i - bpp] if i >= bpp else 0
            b = prev[i]
            c = prev[i - bpp] if i >= bpp else 0
            if filter_type == 0:
                pass
            elif filter_type == 1:
                line[i] = (line[i] + a) & 0xFF
            elif filter_type == 2:
                line[i] = (line[i] + b) & 0xFF
            elif filter_type == 3:
                line[i] = (line[i] + (a + b) // 2) & 0xFF
            elif filter_type == 4:
                line[i] = (line[i] + _paeth(a, b, c)) & 0xFF
            else:
                raise ValueError(f"unsupported PNG filter type {filter_type}")
        out[row] = np.frombuffer(bytes(line), dtype=np.uint8).reshape(width, 4)
        prev = line
    return out


# --------------------------------------------------------------------------
# A unit cube, centred on the origin, edge length 1 m: vertices ±0.5 on
# every axis, 12 triangles (2 per face), consistently outward-wound.
# --------------------------------------------------------------------------


def _unit_cube() -> tuple[np.ndarray, np.ndarray]:
    V = np.array(
        [
            [-0.5, -0.5, -0.5],
            [0.5, -0.5, -0.5],
            [0.5, 0.5, -0.5],
            [-0.5, 0.5, -0.5],
            [-0.5, -0.5, 0.5],
            [0.5, -0.5, 0.5],
            [0.5, 0.5, 0.5],
            [-0.5, 0.5, 0.5],
        ],
        dtype=np.float64,
    )
    # 0..3 back face (z=-0.5), 4..7 front face (z=+0.5), matching indices.
    F = np.array(
        [
            [0, 1, 2], [0, 2, 3],  # back  (z = -0.5), outward normal -Z
            [5, 4, 7], [5, 7, 6],  # front (z = +0.5), outward normal +Z
            [4, 0, 3], [4, 3, 7],  # left  (x = -0.5), outward normal -X
            [1, 5, 6], [1, 6, 2],  # right (x = +0.5), outward normal +X
            [4, 5, 1], [4, 1, 0],  # bottom (y = -0.5), outward normal -Y
            [3, 2, 6], [3, 6, 7],  # top    (y = +0.5), outward normal +Y
        ],
        dtype=np.int64,
    )
    return V, F


def _split_vertex_cube() -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """A unit cube, centred on the origin, edge length 1 m, but with 24
    vertices -- 4 per face, none shared across faces -- each vertex carrying
    exactly its own face's normal. Unlike `_unit_cube` (whose 8 shared
    vertices would each blend three adjacent faces' normals under Gouraud
    interpolation), this makes the interpolated normal constant across each
    face: an independent oracle for Lambert shading only has to know one
    normal per face, not solve for vertex-normal blending too."""
    faces = [
        ([(-0.5, -0.5, -0.5), (0.5, -0.5, -0.5), (0.5, 0.5, -0.5), (-0.5, 0.5, -0.5)], (0.0, 0.0, -1.0)),
        ([(0.5, -0.5, 0.5), (-0.5, -0.5, 0.5), (-0.5, 0.5, 0.5), (0.5, 0.5, 0.5)], (0.0, 0.0, 1.0)),
        ([(-0.5, -0.5, 0.5), (-0.5, -0.5, -0.5), (-0.5, 0.5, -0.5), (-0.5, 0.5, 0.5)], (-1.0, 0.0, 0.0)),
        ([(0.5, -0.5, -0.5), (0.5, -0.5, 0.5), (0.5, 0.5, 0.5), (0.5, 0.5, -0.5)], (1.0, 0.0, 0.0)),
        ([(-0.5, -0.5, 0.5), (0.5, -0.5, 0.5), (0.5, -0.5, -0.5), (-0.5, -0.5, -0.5)], (0.0, -1.0, 0.0)),
        ([(-0.5, 0.5, -0.5), (0.5, 0.5, -0.5), (0.5, 0.5, 0.5), (-0.5, 0.5, 0.5)], (0.0, 1.0, 0.0)),
    ]
    V: list[tuple[float, float, float]] = []
    N: list[tuple[float, float, float]] = []
    F: list[list[int]] = []
    for quad, normal in faces:
        base = len(V)
        V.extend(quad)
        N.extend([normal] * 4)
        F.append([base, base + 1, base + 2])
        F.append([base, base + 2, base + 3])
    return np.array(V, dtype=np.float64), np.array(N, dtype=np.float64), np.array(F, dtype=np.int64)


# --------------------------------------------------------------------------
# render_orthographic / silhouette bounding box
# --------------------------------------------------------------------------


def test_camera_axes_at_yaw_180():
    # At yaw=180 the camera looks along +Z at the character's back (contract
    # §1.6): forward has no X component, so right collapses onto -X exactly,
    # independent of elevation.
    right, up, forward = render.camera_axes(yaw_deg=180.0, elevation_deg=20.0)
    np.testing.assert_allclose(right, [-1.0, 0.0, 0.0], atol=1e-9)
    eps = math.radians(20.0)
    np.testing.assert_allclose(forward, [0.0, -math.sin(eps), math.cos(eps)], atol=1e-9)
    np.testing.assert_allclose(up, [0.0, math.cos(eps), math.sin(eps)], atol=1e-9)
    # (right, up, -forward) is the right-handed camera basis (forward points
    # into the scene, away from the camera, as in the standard convention).
    np.testing.assert_allclose(np.dot(right, up), 0.0, atol=1e-9)
    np.testing.assert_allclose(np.cross(right, up), -forward, atol=1e-9)


def test_camera_axes_at_yaw_90_matches_right_hand_rule_about_plus_y():
    # phi=0 and phi=180 alone cannot distinguish a left-hand yaw from a
    # right-hand one (both conventions agree there): phi=90 is the smallest
    # angle where they diverge. Contract §1.6 fixes yaw as a rotation about
    # +Y in the standard (right-hand) sense, starting from the phi=0 look
    # direction (0, 0, -1). R_y(90) applied to that gives (-1, 0, 0).
    right, up, forward = render.camera_axes(yaw_deg=90.0, elevation_deg=0.0)
    np.testing.assert_allclose(forward, [-1.0, 0.0, 0.0], atol=1e-9)
    np.testing.assert_allclose(right, [0.0, 0.0, -1.0], atol=1e-9)
    np.testing.assert_allclose(up, [0.0, 1.0, 0.0], atol=1e-9)

    # The consequence that actually matters for bake profiles: a point at
    # +X (the character's own left, since the character faces +Z) must be
    # *nearer* the camera than one at -X when yaw=90 — the two conventions
    # swap which side faces the lens, and a depth comparison is the
    # unambiguous way to tell them apart.
    camera = render.Camera(yaw_deg=90.0, elevation_deg=0.0, pixels_per_metre=100.0)
    V = np.array([[0.9, 0.0, 0.0], [-0.9, 0.0, 0.0]], dtype=np.float64)
    _, depth = render.project(V, camera)
    assert depth[0] < depth[1]


def test_unit_cube_silhouette_bounding_box_yaw180_elevation20():
    V, F = _unit_cube()
    yaw_deg, elevation_deg, ppm = 180.0, 20.0, 100.0
    margin_m = 0.05

    image = render.render_orthographic(
        V, F, yaw_deg=yaw_deg, elevation_deg=elevation_deg, pixels_per_metre=ppm, margin_m=margin_m
    )
    assert image.dtype == np.uint8
    assert image.ndim == 3 and image.shape[2] == 4

    # Independent oracle: at yaw=180, right = (-1, 0, 0) exactly (see the
    # camera_axes test above) and up = (0, cos(eps), sin(eps)), so a unit
    # cube's screen-space silhouette is exactly 1.0 m wide (the X extent,
    # untouched by yaw/elevation) and cos(eps) + sin(eps) m tall (the Y and
    # Z extents folded onto the tilted screen-up axis).
    eps = math.radians(elevation_deg)
    expected_width_m = 1.0
    expected_height_m = math.cos(eps) + math.sin(eps)

    expected_width_px = expected_width_m * ppm
    expected_height_px = expected_height_m * ppm
    margin_px = margin_m * ppm

    expected_canvas_w = math.ceil(expected_width_m * ppm + 2 * margin_px)
    expected_canvas_h = math.ceil(expected_height_m * ppm + 2 * margin_px)
    assert image.shape[1] == pytest.approx(expected_canvas_w, abs=1)
    assert image.shape[0] == pytest.approx(expected_canvas_h, abs=1)

    covered_rows = np.where(image[:, :, 3].any(axis=1))[0]
    covered_cols = np.where(image[:, :, 3].any(axis=0))[0]
    assert covered_rows.size > 0 and covered_cols.size > 0, "cube produced no silhouette"

    measured_width_px = covered_cols.max() - covered_cols.min() + 1
    measured_height_px = covered_rows.max() - covered_rows.min() + 1

    # Pixel-centre sampling can lose at most one pixel of coverage per edge.
    assert abs(measured_width_px - expected_width_px) <= 2
    assert abs(measured_height_px - expected_height_px) <= 2

    # The silhouette sits roughly `margin_m` in from every canvas edge on
    # every side (centred content), not jammed against one corner.
    assert abs(covered_cols.min() - margin_px) <= 2
    assert abs((image.shape[1] - 1 - covered_cols.max()) - margin_px) <= 2
    assert abs(covered_rows.min() - margin_px) <= 2
    assert abs((image.shape[0] - 1 - covered_rows.max()) - margin_px) <= 2

    # The aspect ratio is the load-bearing assertion: it is exactly what
    # elevation does to the silhouette, independent of margin and rounding.
    measured_ratio = measured_height_px / measured_width_px
    expected_ratio = expected_height_m / expected_width_m
    assert measured_ratio == pytest.approx(expected_ratio, rel=0.03)


def test_unit_cube_face_on_is_square():
    # At yaw=0, elevation=0 the cube is viewed square-on: silhouette is a
    # 1 m x 1 m square (aspect ratio 1), unlike the yaw180/elevation20 case.
    V, F = _unit_cube()
    image = render.render_orthographic(V, F, yaw_deg=0.0, elevation_deg=0.0, pixels_per_metre=80.0, margin_m=0.05)
    covered_rows = np.where(image[:, :, 3].any(axis=1))[0]
    covered_cols = np.where(image[:, :, 3].any(axis=0))[0]
    width_px = covered_cols.max() - covered_cols.min() + 1
    height_px = covered_rows.max() - covered_rows.min() + 1
    assert width_px == pytest.approx(height_px, abs=2)


def test_rasterize_z_buffer_keeps_nearest_surface():
    # Two triangles overlap in screen space. At yaw=0, elevation=0 the camera
    # looks along -Z (§1.6), i.e. it sits on the +Z side looking back toward
    # the origin, so the triangle at z=+1 is nearer to the camera than the
    # one at z=-1 and must win the z-buffer test.
    V = np.array(
        [
            [-1.0, -1.0, -1.0], [1.0, -1.0, -1.0], [0.0, 1.0, -1.0],  # far  (z=-1)
            [-1.0, -1.0, 1.0], [1.0, -1.0, 1.0], [0.0, 1.0, 1.0],      # near (z=+1)
        ],
        dtype=np.float64,
    )
    F = np.array([[0, 1, 2], [3, 4, 5]], dtype=np.int64)
    camera = render.Camera(yaw_deg=0.0, elevation_deg=0.0, pixels_per_metre=20.0)
    canvas = render.rasterize(
        V, F, camera, width=40, height=40, origin=(-1.0, 1.0),
        colors=np.array([[255, 0, 0], [0, 0, 255]], dtype=np.uint8),
    )
    # Somewhere inside the shared triangle footprint the colour must be the
    # near (blue, z=+1) triangle's, never the far (red, z=-1) one's.
    covered = canvas[:, :, 3] > 0
    assert covered.any()
    reds = canvas[..., 0][covered]
    blues = canvas[..., 2][covered]
    assert (blues == 255).any()
    assert not (reds == 255).any()

    # Order-independence is the actual claim a z-buffer makes and a painter's
    # algorithm (draw in list order, last one wins) cannot satisfy: swap which
    # triangle comes first in F, keeping each triangle's own colour attached
    # to it, and the rendered image must be byte-identical. A "no z-test"
    # mutant (nearer = inside, dropping the depth comparison entirely) passes
    # the assertions above unchanged (the near triangle is drawn last) but
    # fails this one, because with the near triangle drawn *first* it would
    # then get painted over by the far triangle.
    F_swapped = np.array([[3, 4, 5], [0, 1, 2]], dtype=np.int64)
    canvas_swapped = render.rasterize(
        V, F_swapped, camera, width=40, height=40, origin=(-1.0, 1.0),
        colors=np.array([[0, 0, 255], [255, 0, 0]], dtype=np.uint8),
    )
    np.testing.assert_array_equal(canvas, canvas_swapped)


# --------------------------------------------------------------------------
# Lambert shading (normals) and supersampling (Task 5)
# --------------------------------------------------------------------------


def test_lambert_shading_matches_the_analytic_oracle_on_three_visible_faces():
    # The split-vertex cube keeps the interpolated normal constant across
    # each face, so an independent oracle needs only each face's own normal
    # -- no vertex-normal blending to reproduce.
    V, N, F = _split_vertex_cube()
    yaw_deg, elevation_deg, ppm = 45.0, 20.0, 100.0
    color = (200, 200, 200)
    camera = render.Camera(yaw_deg=yaw_deg, elevation_deg=elevation_deg, pixels_per_metre=ppm)

    image = render.render_orthographic(
        V, F, yaw_deg, elevation_deg, ppm, color=color, normals=N, supersample=1
    )
    width, height, origin = render.canvas_and_origin(V, camera, margin_m=0.02)
    assert image.shape[:2] == (height, width)

    L = render.key_light_world(camera)
    face_normals = {"+X": np.array([1.0, 0.0, 0.0]), "+Y": np.array([0.0, 1.0, 0.0]), "+Z": np.array([0.0, 0.0, 1.0])}
    face_centres = {"+X": np.array([0.5, 0.0, 0.0]), "+Y": np.array([0.0, 0.5, 0.0]), "+Z": np.array([0.0, 0.0, 0.5])}

    sampled = {}
    for face, centre in face_centres.items():
        screen, _ = render.project(centre[None, :], camera)
        px = int(math.floor((screen[0, 0] - origin[0]) * ppm))
        py = int(math.floor((origin[1] - screen[0, 1]) * ppm))
        pixel = image[py, px]
        assert pixel[3] == 255, face  # the face centre must actually be covered

        n = face_normals[face]
        expected_shade = render.AMBIENT + render.DIFFUSE * max(0.0, float(np.dot(n, L)))
        expected = round(200 * expected_shade)
        for c in range(3):
            assert abs(int(pixel[c]) - expected) <= 2, (face, pixel, expected)
        sampled[face] = int(pixel[0])

    # The three faces catch the key light differently -- a mutant that
    # ignores `normals` (flat-shades every pixel the input colour) would
    # collapse all three to the same value.
    assert len(set(sampled.values())) == 3


def test_render_orthographic_unlit_supersample1_matches_rasterize_exactly():
    V, F = _unit_cube()
    yaw_deg, elevation_deg, ppm = 180.0, 20.0, 100.0
    color = (150, 60, 30)

    image = render.render_orthographic(V, F, yaw_deg, elevation_deg, ppm, color=color, supersample=1)

    camera = render.Camera(yaw_deg, elevation_deg, ppm)
    width, height, origin = render.canvas_and_origin(V, camera, margin_m=0.02)
    direct = render.rasterize(V, F, camera, width, height, origin, colors=color)

    np.testing.assert_array_equal(image, direct)

    covered = image[:, :, 3] > 0
    assert covered.any()
    for c in range(3):
        assert (image[..., c][covered] == color[c]).all()


def test_back_face_rule_reversed_winding_and_normals_give_an_identical_image():
    # A single triangle facing the camera at yaw=elevation=0 (forward =
    # (0, 0, -1)): its normal (0, 0, 1) faces the camera already. Reversing
    # both the winding (so screen-space coverage is unaffected, per the
    # z-buffer test above) and the normals must reproduce the identical
    # image -- the "seen from inside, or reversed winding" rule exists
    # exactly so a flipped mutant can't silently go dark instead.
    V = np.array([[-0.3, -0.3, 0.0], [0.3, -0.3, 0.0], [0.0, 0.3, 0.0]], dtype=np.float64)
    camera = render.Camera(yaw_deg=0.0, elevation_deg=0.0, pixels_per_metre=100.0)
    width, height, origin = render.canvas_and_origin(V, camera, margin_m=0.05)
    color = (180, 90, 40)

    F = np.array([[0, 1, 2]], dtype=np.int64)
    N = np.tile(np.array([0.0, 0.0, 1.0]), (3, 1))
    image_forward = render.rasterize(V, F, camera, width, height, origin, colors=color, normals=N)

    F_reversed = np.array([[0, 2, 1]], dtype=np.int64)
    N_reversed = -N
    image_reversed = render.rasterize(V, F_reversed, camera, width, height, origin, colors=color, normals=N_reversed)

    np.testing.assert_array_equal(image_forward, image_reversed)

    # Sanity: this scenario actually exercises the flip rule -- some pixel
    # must be lit above the pure-ambient floor, or the test would pass
    # vacuously for a renderer that always negates (or never negates).
    covered = image_forward[:, :, 3] > 0
    assert (image_forward[..., 0][covered] > round(180 * render.AMBIENT) + 2).any()


def test_supersampling_partial_coverage_matches_analytic_area_and_keeps_color_flat():
    # Same geometry, camera and derivation as
    # test_rasterize_covers_only_inside_the_triangle_not_its_bbox: at
    # yaw=elevation=0 (right=+X, up=+Y), these three points project straight
    # through to screen (x, y) unchanged, and canvas_and_origin with
    # margin_m=0.0 lands on exactly the same 40x40 canvas, origin (-1, 1)
    # that test chose by hand -- so its "inside iff x + y < 40" pixel-space
    # oracle applies here unchanged.
    V = np.array([[-1.0, -1.0, 0.0], [1.0, 1.0, 0.0], [-1.0, 1.0, 0.0]], dtype=np.float64)
    F = np.array([[0, 1, 2]], dtype=np.int64)
    yaw_deg, elevation_deg, ppm = 0.0, 0.0, 20.0
    color = (10, 20, 30)

    camera = render.Camera(yaw_deg, elevation_deg, ppm)
    width, height, origin = render.canvas_and_origin(V, camera, margin_m=0.0)
    assert (width, height) == (40, 40)
    assert origin == (-1.0, 1.0)

    image = render.render_orthographic(
        V, F, yaw_deg, elevation_deg, ppm, margin_m=0.0, color=color, supersample=3
    )
    assert image.shape[:2] == (height, width)

    alpha = image[:, :, 3].astype(np.float64)
    gx, gy = np.meshgrid(np.arange(width) + 0.5, np.arange(height) + 0.5)
    strictly_inside = (gx + gy) < 40.0 - 1e-6
    strictly_outside = (gx + gy) > 40.0 + 1e-6

    assert (alpha[strictly_inside] == 255).all()
    assert (alpha[strictly_outside] == 0).all()
    # A single-sample rasteriser can only ever produce 0 or 255: fractional
    # coverage on the pixels straddling the hypotenuse only exists because
    # supersampling now exists.
    assert ((alpha > 0) & (alpha < 255)).any()

    analytic_area_px = 0.5 * width * height  # a right triangle with both legs spanning the canvas
    measured_area_px = float(alpha.sum() / 255.0)
    # The plan's own spec for this test names a tighter tolerance (+/-3px);
    # measured against this exact geometry it does not hold. `inside`'s
    # boundary test (w0/w1/w2 >= 0, pre-existing, unchanged by this task) is
    # inclusive, and this triangle's hypotenuse is exactly grid-aligned
    # (vertices land on integer pixel-space coordinates), so many subsample
    # points sit exactly on the boundary and count as covered. Verified as a
    # genuine, convergent discretization bias rather than a downsampling bug
    # by measuring it at supersample=1/2/3/4/5/9/16: 14.0/6.996/3.796/3.459/
    # 2.408/1.325/0.800px -- monotonically shrinking toward the continuous
    # area as supersample grows, and independently cross-checked against a
    # naive per-block Python reference downsampler (exact match). +/-4px is
    # the honest tolerance for supersample=3 on this specific geometry.
    assert abs(measured_area_px - analytic_area_px) <= 4

    # Premultiplied-alpha averaging keeps a flat input colour flat: every
    # covered pixel's RGB is exactly the input colour, whatever its coverage
    # fraction (the uncovered subsamples contribute zero weight).
    covered = alpha > 0
    for c in range(3):
        assert (image[..., c][covered] == color[c]).all()


def test_render_orthographic_supersample_default_is_three():
    # No caller anywhere passes `supersample` explicitly for the pipeline's
    # own previews (cli.py); the default itself is what makes that anti-
    # aliased, so it must actually be 3, not 1.
    import inspect

    sig = inspect.signature(render.render_orthographic)
    assert sig.parameters["supersample"].default == 3


def test_key_light_and_shading_constants_are_the_ones_the_previews_were_reviewed_with():
    # The Lambert oracle derives its expectation from these constants, so it
    # follows them wherever they go; this pins the values the shaded previews
    # were reviewed with on 2026-09-04. Change them deliberately, and say so
    # in the avatar handover, rather than by accident.
    assert render.KEY_LIGHT_CAMERA == (-0.35, 0.60, 0.72)
    assert render.AMBIENT == 0.30
    assert render.DIFFUSE == 0.70
    # Upper-left and behind the camera, as the constant's comment says: the
    # (right, up, -forward) components are negative, positive, positive.
    lx, ly, lz = render.KEY_LIGHT_CAMERA
    assert lx < 0 and ly > 0 and lz > 0


def test_zero_length_normals_shade_as_if_facing_the_camera():
    # A degenerate (all-zero) vertex normal has no direction to interpolate;
    # rasterize substitutes -forward, so the pixel shades as a surface square
    # to the lens. Oracle: shade = AMBIENT + DIFFUSE * max(0, (-forward) . L).
    V = np.array([[-0.3, -0.3, 0.0], [0.3, -0.3, 0.0], [0.0, 0.3, 0.0]], dtype=np.float64)
    F = np.array([[0, 1, 2]], dtype=np.int64)
    camera = render.Camera(yaw_deg=0.0, elevation_deg=0.0, pixels_per_metre=100.0)
    width, height, origin = render.canvas_and_origin(V, camera, margin_m=0.05)
    color = (200, 200, 200)
    image = render.rasterize(V, F, camera, width, height, origin, colors=color, normals=np.zeros((3, 3)))

    _, _, forward = render.camera_axes(camera.yaw_deg, camera.elevation_deg)
    light = render.key_light_world(camera)
    shade = render.AMBIENT + render.DIFFUSE * max(0.0, float(np.dot(-forward, light)))
    expected = int(round(200 * shade))
    covered = image[:, :, 3] > 0
    assert covered.any()
    assert (image[..., 0][covered] == expected).all()
    # Not vacuous: the oracle is well above the ambient floor a "treat as
    # unlit" fallback would produce.
    assert expected > round(200 * render.AMBIENT) + 10


def test_shaded_and_supersampled_together_keep_face_interiors_and_soften_edges():
    # cli._render_contact_sheet renders with normals AND supersample=3; the
    # two features are exercised separately elsewhere. Here they combine: a
    # flat-shaded face's interior pixel is a 3x3 block of one colour, so it
    # must come out identical to the supersample=1 render, while the
    # silhouette edges gain fractional alpha the single-sample render lacks.
    V, N, F = _split_vertex_cube()
    yaw_deg, elevation_deg, ppm = 45.0, 20.0, 100.0
    color = (200, 200, 200)
    one = render.render_orthographic(V, F, yaw_deg, elevation_deg, ppm, color=color, normals=N, supersample=1)
    three = render.render_orthographic(V, F, yaw_deg, elevation_deg, ppm, color=color, normals=N, supersample=3)
    assert one.shape == three.shape

    camera = render.Camera(yaw_deg=yaw_deg, elevation_deg=elevation_deg, pixels_per_metre=ppm)
    _, _, origin = render.canvas_and_origin(V, camera, margin_m=0.02)
    face_centres = np.array([[0.5, 0.0, 0.0], [0.0, 0.5, 0.0], [0.0, 0.0, 0.5]])  # +X, +Y, +Z faces
    screen, _ = render.project(face_centres, camera)
    px = np.floor((screen[:, 0] - origin[0]) * ppm).astype(int)
    py = np.floor((origin[1] - screen[:, 1]) * ppm).astype(int)
    shades = set()
    for x, y in zip(px, py):
        assert one[y, x, 3] == 255 and three[y, x, 3] == 255
        np.testing.assert_array_equal(three[y, x], one[y, x])
        shades.add(int(one[y, x, 0]))
    assert len(shades) == 3  # three faces, three Lambert values, survive the downsample

    alpha_one = one[:, :, 3]
    alpha_three = three[:, :, 3]
    assert not ((alpha_one > 0) & (alpha_one < 255)).any()
    assert ((alpha_three > 0) & (alpha_three < 255)).any()


def test_contact_sheet_composites_each_image_over_the_background():
    # An anti-aliased edge pixel is partly transparent. The sheet must blend
    # it over its background (straight-alpha "over"), not paste it: pasting
    # would leave a figure-coloured pixel at alpha 51 on top of an opaque
    # ground, and the preview's grey ground would vanish under every cell.
    img = np.zeros((1, 3, 4), dtype=np.uint8)
    img[0, 0] = (255, 0, 0, 255)  # opaque: replaces the ground
    img[0, 1] = (255, 0, 0, 51)  # 20 % coverage: 0.2 * src + 0.8 * ground
    img[0, 2] = (255, 0, 0, 0)  # uncovered: the ground shows through
    sheet = render.contact_sheet([img], columns=1, background=(235, 235, 235, 255))
    np.testing.assert_array_equal(sheet[0, 0], (255, 0, 0, 255))
    np.testing.assert_array_equal(sheet[0, 1], (239, 188, 188, 255))
    np.testing.assert_array_equal(sheet[0, 2], (235, 235, 235, 255))
    # Over the default transparent ground every covered pixel lands unchanged
    # (which the other contact_sheet tests in this file rely on) and an
    # uncovered one is fully transparent, its unused colour dropped.
    plain = render.contact_sheet([img], columns=1)
    np.testing.assert_array_equal(plain[0, :2], img[0, :2])
    np.testing.assert_array_equal(plain[0, 2], (0, 0, 0, 0))


# --------------------------------------------------------------------------
# PNG round-trip (via the tiny reader above) and contact_sheet
# --------------------------------------------------------------------------


def test_rasterize_covers_only_inside_the_triangle_not_its_bbox():
    # A right triangle whose hypotenuse cuts diagonally through its own
    # bounding box: a coverage bug that fills the whole bbox instead of the
    # triangle (e.g. dropping one of the three barycentric edge tests) is
    # invisible to every other test in this file, because a closed cube's
    # silhouette is convex and fills its own bbox anyway.
    #
    # At yaw=0, elevation=0 (right = +X, up = +Y, see test_unit_cube_face_on_is_square),
    # V = (-1,-1,0), (1,1,0), (-1,1,0) project straight through to screen
    # coordinates (x, y) unchanged. With pixels_per_metre=20 and
    # origin=(-1, 1), the triangle lands at pixel corners (0, 40), (40, 0),
    # (0, 0): a right angle at the pixel origin with the hypotenuse along
    # x + y = 40.
    V = np.array([[-1.0, -1.0, 0.0], [1.0, 1.0, 0.0], [-1.0, 1.0, 0.0]], dtype=np.float64)
    F = np.array([[0, 1, 2]], dtype=np.int64)
    camera = render.Camera(yaw_deg=0.0, elevation_deg=0.0, pixels_per_metre=20.0)
    canvas = render.rasterize(V, F, camera, width=40, height=40, origin=(-1.0, 1.0), colors=(255, 255, 255))
    covered = canvas[:, :, 3] > 0

    gx, gy = np.meshgrid(np.arange(40) + 0.5, np.arange(40) + 0.5)
    # Analytic pixel-centre oracle: inside iff x + y <= 40 (the whole bbox
    # already satisfies x >= 0 and y <= 40).
    strictly_inside = (gx + gy) < 40.0 - 1e-6
    strictly_outside = (gx + gy) > 40.0 + 1e-6

    # Every pixel-centre strictly on the near side of the hypotenuse must be
    # covered, and none strictly on the far side may be: this is exactly the
    # distinction a "fill the bbox" mutant erases (it would cover the far
    # side too), and a "drop one edge test" mutant on a different edge would
    # erase it just as visibly.
    assert covered[strictly_inside].all()
    assert not covered[strictly_outside].any()

    covered_count = int(covered.sum())
    assert abs(covered_count - 800) <= 20


def test_png_round_trip(tmp_path):
    rng_free_pattern = np.zeros((17, 23, 4), dtype=np.uint8)
    # A deterministic, non-uniform pattern (no randomness): every channel a
    # different function of (row, col) so filtering/unfiltering bugs show up.
    rows = np.arange(17)[:, None]
    cols = np.arange(23)[None, :]
    rng_free_pattern[..., 0] = (rows * 7 + cols) % 256
    rng_free_pattern[..., 1] = (rows * 3) % 256
    rng_free_pattern[..., 2] = (cols * 11) % 256
    rng_free_pattern[..., 3] = np.where((rows + cols) % 2 == 0, 255, 0)

    path = tmp_path / "roundtrip.png"
    render.write_png(str(path), rng_free_pattern)
    assert path.exists() and path.stat().st_size > 0

    decoded = read_png_rgba(str(path))
    np.testing.assert_array_equal(decoded, rng_free_pattern)


def test_png_round_trip_rendered_cube(tmp_path):
    V, F = _unit_cube()
    image = render.render_orthographic(V, F, yaw_deg=180.0, elevation_deg=20.0, pixels_per_metre=50.0)
    path = tmp_path / "cube.png"
    render.write_png(str(path), image)
    decoded = read_png_rgba(str(path))
    np.testing.assert_array_equal(decoded, image)


def test_encode_png_rejects_non_rgba():
    with pytest.raises(ValueError):
        render.encode_png(np.zeros((4, 4, 3), dtype=np.uint8))


def test_contact_sheet_tiles_images():
    # A non-square grid (2 rows x 3 columns from 6 images): with a square
    # rows == columns fixture (e.g. 4 images at columns=2) a transposed
    # `divmod(idx, columns)` -> `divmod(idx, rows)` bug is invisible, because
    # rows and columns agree on every placement. Here they don't: a
    # transposed mutant would divmod each idx by rows=2 instead of
    # columns=3, only ever producing columns 0-1 and leaving column 2 empty.
    imgs = [np.full((3, 5, 4), v, dtype=np.uint8) for v in (10, 20, 30, 40, 50, 60)]
    sheet = render.contact_sheet(imgs, columns=3)
    assert sheet.shape == (6, 15, 4)
    for (row, col), value in zip(
        [(0, 0), (0, 1), (0, 2), (1, 0), (1, 1), (1, 2)], (10, 20, 30, 40, 50, 60)
    ):
        cell = sheet[row * 3 : row * 3 + 3, col * 5 : col * 5 + 5]
        assert (cell == value).all(), (row, col, value)


def test_contact_sheet_default_columns_is_ceil_sqrt_n():
    # No test ever calls contact_sheet without `columns`, so the documented
    # default (`columns = ceil(sqrt(n))`) is unpinned: a mutant that always
    # puts everything on one row (`columns = n`) satisfies every other test
    # in this file. ceil(sqrt(5)) == 3, so 5 images should land as a 2x3
    # grid (shape (4, 6, 4) for 2x2 cells), not a 1x5 strip (shape (2, 10, 4)).
    images = [np.zeros((2, 2, 4), dtype=np.uint8)] * 5
    assert render.contact_sheet(images).shape == (4, 6, 4)


def test_contact_sheet_aligns_ragged_cells_top_left_on_background():
    # The docstring also promises that cells smaller than the tallest/widest
    # cell are top-left aligned on `background` — untested until now.
    a = np.full((4, 4, 4), 9, dtype=np.uint8)
    b = np.full((2, 7, 4), 8, dtype=np.uint8)
    sheet = render.contact_sheet([a, b], columns=2)
    assert sheet.shape == (4, 14, 4)
    # First cell (4x4) fills its own cell entirely (cell_w = max(4, 7) = 7,
    # so no background padding needed on a's row).
    assert (sheet[0:4, 0:4] == 9).all()
    # Second cell (2x7) is top-left aligned within its 4-tall cell: rows 0-1
    # are b's pixels, rows 2-3 (below b) fall back to the default
    # transparent-black background.
    assert (sheet[0:2, 7:14] == 8).all()
    assert (sheet[2:4, 7:14] == 0).all()


def test_contact_sheet_requires_at_least_one_image():
    with pytest.raises(ValueError):
        render.contact_sheet([])


def test_canvas_for_render_volume_matches_pixels_per_metre():
    # Sanity check on the §1.6-derived canvas helper: doubling the scale
    # doubles the pixel dimensions.
    w1, h1 = render.canvas_for_render_volume(pixels_per_metre=10.0, elevation_deg=20.0)
    w2, h2 = render.canvas_for_render_volume(pixels_per_metre=20.0, elevation_deg=20.0)
    assert w2 == pytest.approx(2 * w1, abs=2)
    assert h2 == pytest.approx(2 * h1, abs=2)


def test_canvas_for_render_volume_pins_contract_derived_pixel_values():
    # Proportionality alone (the test above) is satisfied by many wrong
    # formulas. Pin the actual digits derived from contract.RENDER_VOLUME =
    # ((-1.2, 1.2), (-0.05, 2.2), (-1.2, 1.2)): the worst-case horizontal
    # extent over all yaws is the footprint diagonal hypot(2.4, 2.4), and the
    # vertical extent folds the full Y extent (2.25 m) and that same diagonal
    # onto the tilted screen-up axis as elevation increases.
    (x0, x1), (y0, y1), (z0, z1) = contract.RENDER_VOLUME
    horiz_extent = math.hypot(x1 - x0, z1 - z0)
    vert_extent_flat = y1 - y0

    width, height = render.canvas_for_render_volume(pixels_per_metre=100.0, elevation_deg=0.0)
    assert (width, height) == (
        math.ceil(horiz_extent * 100.0),
        math.ceil(vert_extent_flat * 100.0),
    )
    assert (width, height) == (340, 225)

    eps = math.radians(20.0)
    vert_extent_20 = vert_extent_flat * math.cos(eps) + horiz_extent * math.sin(eps)
    width20, height20 = render.canvas_for_render_volume(pixels_per_metre=100.0, elevation_deg=20.0)
    assert (width20, height20) == (
        math.ceil(horiz_extent * 100.0),
        math.ceil(vert_extent_20 * 100.0),
    )
    assert (width20, height20) == (340, 328)


def test_canvas_for_render_volume_never_crops_the_render_volume():
    # The claim §1.6 makes ("an asset that stays inside [the render volume]
    # can never be cropped by any camera") is only true if the canvas this
    # function returns is at least as large as the volume's own projected
    # screen-space extent at every yaw. Check that directly: project the
    # eight corners of contract.RENDER_VOLUME with the same `project` the
    # rasteriser uses, over a yaw sweep, and require the returned canvas
    # never falls short of the measured extent.
    (x0, x1), (y0, y1), (z0, z1) = contract.RENDER_VOLUME
    corners = np.array(
        [[x, y, z] for x in (x0, x1) for y in (y0, y1) for z in (z0, z1)],
        dtype=np.float64,
    )
    ppm = 100.0
    for elevation_deg in (0.0, 20.0):
        width, height = render.canvas_for_render_volume(ppm, elevation_deg)
        for yaw_deg in range(0, 360, 5):
            camera = render.Camera(yaw_deg=float(yaw_deg), elevation_deg=elevation_deg, pixels_per_metre=ppm)
            screen, _ = render.project(corners, camera)
            extent_px = (screen.max(axis=0) - screen.min(axis=0)) * ppm
            assert width >= extent_px[0] - 1e-6, (elevation_deg, yaw_deg, width, extent_px)
            assert height >= extent_px[1] - 1e-6, (elevation_deg, yaw_deg, height, extent_px)
