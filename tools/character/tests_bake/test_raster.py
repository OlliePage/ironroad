"""Tests for ironroad_bake.raster: byte identity with the proof renderer when
unlit, the coplanar tie rule, Lambert/rim shading oracles, nearest-texel
texturing and a speed measurement on the committed body.
"""

from __future__ import annotations

import time
from pathlib import Path

import numpy as np
import pytest

from ironroad_character import gltf, render
from ironroad_bake import raster

REPO_ROOT = Path(__file__).resolve().parents[3]
BODY_PATH = REPO_ROOT / "design" / "assets" / "character" / "body" / "base_body.glb"

pytestmark_body = pytest.mark.skipif(not BODY_PATH.exists(), reason="committed base_body.glb not present")


# --------------------------------------------------------------------------
# Fixtures shared with tests/test_render.py's own cube helpers (copied, not
# imported: tests_bake is a standalone package per the plan).
# --------------------------------------------------------------------------


def _unit_cube() -> tuple[np.ndarray, np.ndarray]:
    V = np.array(
        [
            [-0.5, -0.5, -0.5], [0.5, -0.5, -0.5], [0.5, 0.5, -0.5], [-0.5, 0.5, -0.5],
            [-0.5, -0.5, 0.5], [0.5, -0.5, 0.5], [0.5, 0.5, 0.5], [-0.5, 0.5, 0.5],
        ],
        dtype=np.float64,
    )
    F = np.array(
        [
            [0, 1, 2], [0, 2, 3],
            [5, 4, 7], [5, 7, 6],
            [4, 0, 3], [4, 3, 7],
            [1, 5, 6], [1, 6, 2],
            [4, 5, 1], [4, 1, 0],
            [3, 2, 6], [3, 6, 7],
        ],
        dtype=np.int64,
    )
    return V, F


def _split_vertex_cube() -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    faces = [
        ([(-0.5, -0.5, -0.5), (0.5, -0.5, -0.5), (0.5, 0.5, -0.5), (-0.5, 0.5, -0.5)], (0.0, 0.0, -1.0)),
        ([(0.5, -0.5, 0.5), (-0.5, -0.5, 0.5), (-0.5, 0.5, 0.5), (0.5, 0.5, 0.5)], (0.0, 0.0, 1.0)),
        ([(-0.5, -0.5, 0.5), (-0.5, -0.5, -0.5), (-0.5, 0.5, -0.5), (-0.5, 0.5, 0.5)], (-1.0, 0.0, 0.0)),
        ([(0.5, -0.5, -0.5), (0.5, -0.5, 0.5), (0.5, 0.5, 0.5), (0.5, 0.5, -0.5)], (1.0, 0.0, 0.0)),
        ([(-0.5, -0.5, 0.5), (0.5, -0.5, 0.5), (0.5, -0.5, -0.5), (-0.5, -0.5, -0.5)], (0.0, -1.0, 0.0)),
        ([(-0.5, 0.5, -0.5), (0.5, 0.5, -0.5), (0.5, 0.5, 0.5), (-0.5, 0.5, 0.5)], (0.0, 1.0, 0.0)),
    ]
    V: list = []
    N: list = []
    F: list = []
    for quad, normal in faces:
        base = len(V)
        V.extend(quad)
        N.extend([normal] * 4)
        F.append([base, base + 1, base + 2])
        F.append([base, base + 2, base + 3])
    return np.array(V, dtype=np.float64), np.array(N, dtype=np.float64), np.array(F, dtype=np.int64)


# --------------------------------------------------------------------------
# Byte identity with render.rasterize (unlit)
# --------------------------------------------------------------------------


@pytest.mark.parametrize(
    "yaw_deg,elevation_deg,ppm",
    [(0.0, 0.0, 80.0), (180.0, 20.0, 100.0), (63.0, 12.0, 57.0)],
)
def test_unit_cube_byte_identical_to_render_rasterize(yaw_deg, elevation_deg, ppm):
    V, F = _unit_cube()
    camera = render.Camera(yaw_deg=yaw_deg, elevation_deg=elevation_deg, pixels_per_metre=ppm)
    width, height, origin = render.canvas_and_origin(V, camera, margin_m=0.05)
    color = (150, 60, 30)

    expected = render.rasterize(V, F, camera, width, height, origin, colors=color)
    got = raster.rasterize(V, F, camera, width, height, origin, colors=color)
    np.testing.assert_array_equal(got, expected)
    assert (expected[..., 3] > 0).any(), "sanity: the cube must actually be visible"


@pytest.mark.skipif(not BODY_PATH.exists(), reason="committed base_body.glb not present")
@pytest.mark.parametrize("yaw_deg", [0.0, 90.0, 180.0])
def test_body_byte_identical_to_render_rasterize(yaw_deg):
    body_doc = gltf.read_glb(BODY_PATH)
    prim = body_doc.primitives[0]
    V = np.asarray(prim.positions, dtype=np.float64)
    F = np.asarray(prim.indices, dtype=np.int64)
    camera = render.Camera(yaw_deg=yaw_deg, elevation_deg=12.0, pixels_per_metre=64.0)
    width, height, origin = render.canvas_and_origin(V, camera, margin_m=0.05)
    color = (150, 120, 100)

    expected = render.rasterize(V, F, camera, width, height, origin, colors=color)
    got = raster.rasterize(V, F, camera, width, height, origin, colors=color)
    np.testing.assert_array_equal(got, expected)


@pytest.mark.parametrize("seed", range(6))
def test_a_heap_of_triangles_is_byte_identical_whole_and_in_part(seed):
    # Every size from a speck that holds no pixel centre to one wider than the
    # canvas, some off its edges, slivers, and (on the odd seeds) corners on a
    # grid, which puts edges on pixel centres and triangles at equal depths.
    rng = np.random.default_rng(seed)
    V = rng.uniform(-0.7, 0.7, (150, 1, 3)) + rng.normal(size=(150, 3, 3)) * 10.0 ** rng.uniform(-4, 0, (150, 1, 1))
    if seed % 2:
        V = np.round(V * 32) / 32
    V = V.reshape(-1, 3)
    F = np.arange(450).reshape(-1, 3)
    F = np.concatenate([F, F[::3]])
    colors = rng.integers(0, 256, (F.shape[0], 3), dtype=np.uint8)
    camera = render.Camera(yaw_deg=[0.0, 45.0, 33.0][seed % 3], elevation_deg=[0.0, 20.0][seed // 3], pixels_per_metre=64.0)
    expected = render.rasterize(V, F, camera, 90, 80, (-0.7, 0.6), colors=colors)
    np.testing.assert_array_equal(raster.rasterize(V, F, camera, 90, 80, (-0.7, 0.6), colors=colors), expected)
    part = raster.rasterize(V, F, camera, 90, 80, (-0.7, 0.6), colors=colors, window=(30, 10, 60, 79))
    np.testing.assert_array_equal(part, expected[10:79, 30:60])


def test_coplanar_tie_keeps_earlier_triangle_in_f():
    # Two exactly coplanar triangles sharing the diagonal edge from (-1,-1)
    # to (1,1): triangle 0 = (0,1,2) is the lower-right half (x >= y),
    # triangle 1 = (0,2,3) the upper-left half (x <= y). At yaw=elevation=0,
    # screen (x, y) == world (x, y) (camera_axes gives right=+X, up=+Y), and
    # origin=(-1,1)/ppm=10 (canvas_and_origin, margin=0) means pixel (row,
    # col)'s centre is at world (x, y) = (-1+(col+0.5)/10, 1-(row+0.5)/10).
    # Every pixel with col+row == 19 therefore has its centre exactly on the
    # shared edge x == y: both triangles' barycentric test passes there
    # (inclusive >= 0), so it is a genuine depth tie (both triangles lie
    # flat at z=0). The z-buffer's "<" test means the earlier triangle in F
    # keeps a tie, no matter which one has "more" coverage.
    V = np.array(
        [
            [-1.0, -1.0, 0.0], [1.0, -1.0, 0.0], [1.0, 1.0, 0.0], [-1.0, 1.0, 0.0],
        ],
        dtype=np.float64,
    )
    F_first_wins = np.array([[0, 1, 2], [0, 2, 3]], dtype=np.int64)
    camera = render.Camera(yaw_deg=0.0, elevation_deg=0.0, pixels_per_metre=10.0)
    width, height, origin = render.canvas_and_origin(V, camera, margin_m=0.0)
    assert origin == (-1.0, 1.0) and (width, height) == (20, 20)
    colors = np.array([[255, 0, 0], [0, 0, 255]], dtype=np.uint8)

    canvas = raster.rasterize(V, F_first_wins, camera, width, height, origin, colors=colors)
    covered = canvas[..., 3] > 0
    assert covered.any()

    # The tie pixel: F[0] (red) must win.
    row, col = 9, 10
    assert row + col == 19
    assert tuple(int(c) for c in canvas[row, col, :3]) == (255, 0, 0)

    # Sanity: unambiguous interior points away from the shared edge really
    # do render their own triangle's colour, so the tie result above isn't
    # vacuous (e.g. a mutant that always paints red would pass the tie check
    # too, but not this one).
    for point, expected_rgb in (((0.5, -0.5, 0.0), (255, 0, 0)), ((-0.5, 0.5, 0.0), (0, 0, 255))):
        screen, _ = render.project(np.array([point]), camera)
        pcol = int((screen[0, 0] - origin[0]) * camera.pixels_per_metre)
        prow = int((origin[1] - screen[0, 1]) * camera.pixels_per_metre)
        assert tuple(int(c) for c in canvas[prow, pcol, :3]) == expected_rgb


def test_coplanar_tie_reversed_order_flips_the_winner():
    # Same geometry, but F[0] is now the second triangle: the tie now goes
    # the other way, proving the rule keys off F order, not triangle shape.
    V = np.array(
        [
            [-1.0, -1.0, 0.0], [1.0, -1.0, 0.0], [1.0, 1.0, 0.0], [-1.0, 1.0, 0.0],
        ],
        dtype=np.float64,
    )
    F = np.array([[0, 2, 3], [0, 1, 2]], dtype=np.int64)
    camera = render.Camera(yaw_deg=0.0, elevation_deg=0.0, pixels_per_metre=10.0)
    width, height, origin = render.canvas_and_origin(V, camera, margin_m=0.0)
    colors = np.array([[255, 0, 0], [0, 0, 255]], dtype=np.uint8)
    canvas = raster.rasterize(V, F, camera, width, height, origin, colors=colors)
    screen, _ = render.project(np.array([[0.5, -0.5, 0.0]]), camera)
    col = int((screen[0, 0] - origin[0]) * camera.pixels_per_metre)
    row = int((origin[1] - screen[0, 1]) * camera.pixels_per_metre)
    assert tuple(int(c) for c in canvas[row, col, :3]) == (0, 0, 255)


# --------------------------------------------------------------------------
# Lambert oracle (rim, spec zeroed) and rim-only oracle
# --------------------------------------------------------------------------


def test_lambert_shading_matches_the_analytic_oracle_with_rim_and_spec_zeroed():
    V, N, F = _split_vertex_cube()
    yaw_deg, elevation_deg, ppm = 45.0, 20.0, 100.0
    color = (200, 200, 200)
    camera = render.Camera(yaw_deg=yaw_deg, elevation_deg=elevation_deg, pixels_per_metre=ppm)
    width, height, origin = render.canvas_and_origin(V, camera, margin_m=0.02)
    sh = raster.Shading(rim_strength=0.0, spec_ks_base=0.0, spec_ks_metallic=0.0)

    canvas = raster.rasterize(V, F, camera, width, height, origin, colors=color, normals=N, shading=sh)

    L = render.key_light_world(camera)
    face_normals = {"+X": np.array([1.0, 0.0, 0.0]), "+Y": np.array([0.0, 1.0, 0.0]), "+Z": np.array([0.0, 0.0, 1.0])}
    face_centres = {"+X": np.array([0.5, 0.0, 0.0]), "+Y": np.array([0.0, 0.5, 0.0]), "+Z": np.array([0.0, 0.0, 0.5])}
    sampled = {}
    for face, centre in face_centres.items():
        screen, _ = render.project(centre[None, :], camera)
        col = int((screen[0, 0] - origin[0]) * ppm)
        row = int((origin[1] - screen[0, 1]) * ppm)
        pixel = canvas[row, col]
        assert pixel[3] == 255, face
        n = face_normals[face]
        expected_shade = render.AMBIENT + render.DIFFUSE * max(0.0, float(np.dot(n, L)))
        expected = round(200 * expected_shade)
        for c in range(3):
            assert abs(int(pixel[c]) - expected) <= 1, (face, pixel, expected)
        sampled[face] = int(pixel[0])
    assert len(set(sampled.values())) == 3


def test_rim_term_brightens_the_silhouette_relative_to_the_centre():
    # An icosphere-ish stand-in: a subdivided-enough polyhedron would be
    # ideal, but a simple UV sphere approximation from latitude/longitude
    # rings is enough to have a genuine silhouette (normal near-perpendicular
    # to view) and a genuine centre (normal near-parallel to view).
    lat_n, lon_n = 12, 16
    verts = []
    norms = []
    for i in range(lat_n + 1):
        theta = np.pi * i / lat_n
        for j in range(lon_n):
            phi = 2 * np.pi * j / lon_n
            x = np.sin(theta) * np.cos(phi)
            y = np.cos(theta)
            z = np.sin(theta) * np.sin(phi)
            verts.append((x, y, z))
            norms.append((x, y, z))
    V = np.array(verts, dtype=np.float64)
    N = np.array(norms, dtype=np.float64)
    F = []
    for i in range(lat_n):
        for j in range(lon_n):
            j2 = (j + 1) % lon_n
            a = i * lon_n + j
            b = i * lon_n + j2
            c = (i + 1) * lon_n + j
            d = (i + 1) * lon_n + j2
            F.append([a, b, d])
            F.append([a, d, c])
    F = np.array(F, dtype=np.int64)

    camera = render.Camera(yaw_deg=0.0, elevation_deg=0.0, pixels_per_metre=100.0)
    width, height, origin = render.canvas_and_origin(V, camera, margin_m=0.05)
    # Rim only: no ambient/diffuse, no specular.
    sh = raster.Shading(ambient=0.0, diffuse=0.0, spec_ks_base=0.0, spec_ks_metallic=0.0)
    canvas = raster.rasterize(V, F, camera, width, height, origin, colors=(200, 200, 200), normals=N, shading=sh)

    # Centre of the sphere as seen face-on (near +Z, facing the camera at
    # yaw=elevation=0 which looks along -Z): normal ~ parallel to view.
    screen, _ = render.project(np.array([[0.0, 0.0, 1.0]]), camera)
    ccol = int((screen[0, 0] - origin[0]) * 100.0)
    crow = int((origin[1] - screen[0, 1]) * 100.0)
    centre_px = canvas[crow, ccol]
    assert centre_px[3] == 255

    # Silhouette: a point near the sphere's edge along +X, where the normal
    # is nearly perpendicular to the view direction.
    screen, _ = render.project(np.array([[0.98, 0.0, 0.2]]), camera)
    scol = int((screen[0, 0] - origin[0]) * 100.0)
    srow = int((origin[1] - screen[0, 1]) * 100.0)
    silhouette_px = canvas[srow, scol]
    assert silhouette_px[3] == 255

    assert int(silhouette_px[0]) > int(centre_px[0])


# --------------------------------------------------------------------------
# Nearest-texel texturing
# --------------------------------------------------------------------------


def test_checker_texture_renders_four_distinct_blocks():
    # A single quad (two triangles) spanning UV [0,1]x[0,1], textured with a
    # 2x2 checker: red/green top row, blue/yellow bottom row (glTF v=0 at the
    # image's top).
    texture = np.zeros((2, 2, 4), dtype=np.uint8)
    texture[0, 0] = (255, 0, 0, 255)  # (u<0.5, v<0.5): top-left
    texture[0, 1] = (0, 255, 0, 255)  # (u>=0.5, v<0.5): top-right
    texture[1, 0] = (0, 0, 255, 255)  # (u<0.5, v>=0.5): bottom-left
    texture[1, 1] = (255, 255, 0, 255)  # (u>=0.5, v>=0.5): bottom-right

    # Quad in the camera's screen plane (yaw=elevation=0: right=+X, up=+Y):
    # world (x, y) maps directly to screen (x, y). u = x in [0,1], v = 1 - y
    # (top of the image at y=1, i.e. v=0 at the top), matching _planar_uv's
    # convention and glTF's top-left origin.
    V = np.array([[0.0, 0.0, 0.0], [1.0, 0.0, 0.0], [1.0, 1.0, 0.0], [0.0, 1.0, 0.0]], dtype=np.float64)
    uvs = np.array([[0.0, 1.0], [1.0, 1.0], [1.0, 0.0], [0.0, 0.0]], dtype=np.float64)
    F = np.array([[0, 1, 2], [0, 2, 3]], dtype=np.int64)
    materials_per_tri = np.array([0, 0], dtype=np.int64)
    materials = [raster.Material(base_color=(1.0, 1.0, 1.0, 1.0), texture_index=0)]

    camera = render.Camera(yaw_deg=0.0, elevation_deg=0.0, pixels_per_metre=40.0)
    width, height, origin = render.canvas_and_origin(V, camera, margin_m=0.0)
    canvas = raster.rasterize(
        V, F, camera, width, height, origin,
        uvs=uvs, textures=[texture], materials_per_tri=materials_per_tri, materials=materials,
    )

    def px_at(x, y):
        screen, _ = render.project(np.array([[x, y, 0.0]]), camera)
        col = int((screen[0, 0] - origin[0]) * 40.0)
        row = int((origin[1] - screen[0, 1]) * 40.0)
        return canvas[row, col, :3]

    np.testing.assert_array_equal(px_at(0.25, 0.75), (255, 0, 0))  # top-left: u<0.5, y>0.5 (near top)
    np.testing.assert_array_equal(px_at(0.75, 0.75), (0, 255, 0))  # top-right
    np.testing.assert_array_equal(px_at(0.25, 0.25), (0, 0, 255))  # bottom-left
    np.testing.assert_array_equal(px_at(0.75, 0.25), (255, 255, 0))  # bottom-right


def test_material_definition_scales_the_specular_term():
    # A single triangle facing the camera at yaw=elevation=0 (normal (0,0,1)
    # parallel to view (0,0,1)): the same geometry test_zero_length_normals...
    # uses, chosen because the half-vector h = normalize(L + view) lands
    # close enough to n here that n.h is well above zero, so the spec term
    # (ks * (n.h)^p * definition) is actually non-trivial, not a vacuous 0^p.
    V = np.array([[-0.3, -0.3, 0.0], [0.3, -0.3, 0.0], [0.0, 0.3, 0.0]], dtype=np.float64)
    F = np.array([[0, 1, 2]], dtype=np.int64)
    N = np.tile(np.array([0.0, 0.0, 1.0]), (3, 1))
    camera = render.Camera(yaw_deg=0.0, elevation_deg=0.0, pixels_per_metre=100.0)
    width, height, origin = render.canvas_and_origin(V, camera, margin_m=0.05)
    materials_per_tri = np.array([0], dtype=np.int64)

    def render_with_definition(definition):
        materials = [raster.Material(base_color=(0.5, 0.5, 0.5, 1.0), metallic=1.0, roughness=0.3, definition=definition)]
        return raster.rasterize(V, F, camera, width, height, origin, normals=N, materials_per_tri=materials_per_tri, materials=materials)

    img0 = render_with_definition(0.0)
    img1 = render_with_definition(1.0)
    covered = img0[..., 3] > 0
    assert covered.any()
    # definition only ever adds specular brightness on top of the same base
    # shading, so definition=1 must be at least as bright everywhere covered
    # and strictly brighter somewhere -- not just "different".
    channel0 = img0[..., 0][covered].astype(int)
    channel1 = img1[..., 0][covered].astype(int)
    assert (channel1 >= channel0).all()
    assert (channel1 > channel0).any()


# --------------------------------------------------------------------------
# Speed
# --------------------------------------------------------------------------


def test_unlit_material_shows_flat_colour_but_still_z_tests_against_lit_geometry():
    # Two triangles at the same screen footprint but different depths, one
    # marked unlit (a stand-in for the halo disc), one lit (a stand-in for
    # the head): whichever is nearer the camera wins the z-test regardless
    # of which is unlit, and the unlit one's own colour is never dimmed by
    # the shading formula it would otherwise receive.
    # At yaw=0, elevation=0, forward=(0,0,-1) (camera_axes), so depth = V.z *
    # (-1): a LARGER world z is NEARER the camera. Triangle 0 (unlit) starts
    # at the far position (z=-1), triangle 1 (lit) at the near one (z=+1).
    camera = render.Camera(yaw_deg=0.0, elevation_deg=0.0, pixels_per_metre=20.0)
    _, _, forward = render.camera_axes(camera.yaw_deg, camera.elevation_deg)
    assert tuple(forward) == (0.0, 0.0, -1.0)
    V = np.array(
        [
            [-1.0, -1.0, -1.0], [1.0, -1.0, -1.0], [0.0, 1.0, -1.0],  # far triangle, z=-1 (unlit)
            [-1.0, -1.0, 1.0], [1.0, -1.0, 1.0], [0.0, 1.0, 1.0],  # near triangle, z=+1 (lit)
        ],
        dtype=np.float64,
    )
    F = np.array([[0, 1, 2], [3, 4, 5]], dtype=np.int64)
    width, height, origin = render.canvas_and_origin(V, camera, margin_m=0.05)
    N = np.tile(np.array([0.0, 0.0, 1.0]), (6, 1))
    materials = [
        raster.Material(base_color=(1.0, 1.0, 1.0, 1.0), unlit=True),
        raster.Material(base_color=(1.0, 1.0, 1.0, 1.0), unlit=False),
    ]
    materials_per_tri = np.array([0, 1], dtype=np.int64)
    canvas = raster.rasterize(
        V, F, camera, width, height, origin, normals=N, materials_per_tri=materials_per_tri, materials=materials
    )
    covered = canvas[..., 3] > 0
    assert covered.any()
    # The near (lit) triangle wins everywhere both cover: its shaded colour
    # (ambient+diffuse, not pure white 255) must be what's on screen.
    reds = canvas[..., 0][covered]
    assert (reds < 255).all()

    # Now flip which one is nearer: the unlit far triangle becomes the near
    # one, and its pure white base colour (no shading applied) must win.
    V2 = V.copy()
    V2[:3, 2] = 1.0  # triangle 0 (unlit) now nearer
    V2[3:, 2] = -1.0  # triangle 1 (lit) now farther
    canvas2 = raster.rasterize(
        V2, F, camera, width, height, origin, normals=N, materials_per_tri=materials_per_tri, materials=materials
    )
    covered2 = canvas2[..., 3] > 0
    assert covered2.any()
    assert (canvas2[..., 0][covered2] == 255).all()
    assert (canvas2[..., 1][covered2] == 255).all()
    assert (canvas2[..., 2][covered2] == 255).all()


@pytest.mark.skipif(not BODY_PATH.exists(), reason="committed base_body.glb not present")
def test_body_rasterises_under_600ms_at_192ppm():
    body_doc = gltf.read_glb(BODY_PATH)
    prim = body_doc.primitives[0]
    V = np.asarray(prim.positions, dtype=np.float64)
    F = np.asarray(prim.indices, dtype=np.int64)
    camera = render.Camera(yaw_deg=200.0, elevation_deg=20.0, pixels_per_metre=192.0)
    width, height, origin = render.canvas_and_origin(V, camera, margin_m=0.05)

    start = time.perf_counter()
    canvas = raster.rasterize(V, F, camera, width, height, origin, colors=(150, 120, 100))
    elapsed = time.perf_counter() - start
    print(f"\nraster.rasterize: body ({F.shape[0]} tris) at 192 px/m in {elapsed:.3f}s -> {canvas.shape}")
    assert (canvas[..., 3] > 0).any()
    assert elapsed < 0.6, f"rasterisation took {elapsed:.3f}s, over the 0.6s budget"
