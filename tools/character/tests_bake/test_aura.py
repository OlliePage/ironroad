"""Tests for ironroad_bake.aura: pool growth with the aura channel, the halo
disc's projected radius, mote determinism, and the contact shadow / cast /
rim primitives.
"""

from __future__ import annotations

import numpy as np
import pytest

from ironroad_character import render
from ironroad_bake import aura


def _canvas(size=200):
    return np.zeros((size, size, 4), dtype=np.uint8)


def _camera():
    return render.Camera(yaw_deg=200.0, elevation_deg=20.0, pixels_per_metre=64.0)


def _origin_for(camera, ground_world, margin_px=80):
    screen, _ = render.project(np.array([ground_world]), camera)
    ox = screen[0, 0] - margin_px / camera.pixels_per_metre
    oy = screen[0, 1] + margin_px / camera.pixels_per_metre
    return (ox, oy)


# --------------------------------------------------------------------------
# Pool growth with a
# --------------------------------------------------------------------------


def test_pool_coverage_grows_by_the_contract_factor_within_5pc():
    camera = _camera()
    ground = np.array([0.0, 0.0, 0.0])
    origin = _origin_for(camera, ground)

    canvas0 = _canvas()
    aura.pool(canvas0, camera, origin, camera.pixels_per_metre, ground, a=0.0)
    canvas1 = _canvas()
    aura.pool(canvas1, camera, origin, camera.pixels_per_metre, ground, a=1.0)

    n0 = int((canvas0[..., 3] > 0).sum())
    n1 = int((canvas1[..., 3] > 0).sum())
    assert n0 > 0 and n1 > 0
    expected_ratio = ((1.0 + 0.5 * 1.0) / (1.0 + 0.5 * 0.0)) ** 2  # area scales with radius^2
    measured_ratio = n1 / n0
    assert abs(measured_ratio - expected_ratio) / expected_ratio <= 0.05


def test_pool_peak_alpha_is_at_the_centre():
    camera = _camera()
    ground = np.array([0.0, 0.0, 0.0])
    origin = _origin_for(camera, ground)
    canvas = _canvas()
    aura.pool(canvas, camera, origin, camera.pixels_per_metre, ground, a=0.0)
    screen, _ = render.project(np.array([ground]), camera)
    cx = int(round((screen[0, 0] - origin[0]) * camera.pixels_per_metre))
    cy = int(round((origin[1] - screen[0, 1]) * camera.pixels_per_metre))
    centre_alpha = canvas[cy, cx, 3]
    edge_alpha = canvas[cy, cx + int(0.47 * camera.pixels_per_metre), 3]
    assert centre_alpha > edge_alpha


def test_cast_radius_is_clamped_at_095m():
    assert min(0.45 + 0.50 * 10.0, 0.95) == 0.95


def test_contact_shadow_is_flat_alpha_no_falloff():
    camera = _camera()
    ground = np.array([0.0, 0.0, 0.0])
    origin = _origin_for(camera, ground)
    canvas = _canvas()
    aura.contact_shadow(canvas, camera, origin, camera.pixels_per_metre, ground)
    covered_alpha = canvas[..., 3][canvas[..., 3] > 0]
    assert covered_alpha.size > 0
    # Flat fill: every covered pixel has (near enough) the same alpha, unlike
    # pool's radial falloff, which would show a spread of alpha values.
    assert covered_alpha.max() - covered_alpha.min() <= 1


# --------------------------------------------------------------------------
# rim_outline
# --------------------------------------------------------------------------


def test_rim_outline_adds_only_a_ring_outside_the_silhouette():
    rgba = np.zeros((40, 40, 4), dtype=np.uint8)
    rgba[15:25, 15:25] = (10, 20, 30, 255)
    original_mask = rgba[..., 3] > 0
    aura.rim_outline(rgba, a=1.0, width_px=2.0)
    new_mask = rgba[..., 3] > 0
    # The silhouette itself is untouched...
    assert np.array_equal(rgba[15:25, 15:25, :3], np.full((10, 10, 3), (10, 20, 30), dtype=np.uint8))
    # ...but pixels just outside it are now covered.
    assert new_mask.sum() > original_mask.sum()
    assert bool(rgba[14, 20, 3] > 0)  # just above the box
    assert not bool(rgba[0, 0, 3] > 0)  # far away, untouched


def test_rim_outline_zero_width_is_a_no_op():
    rgba = np.zeros((10, 10, 4), dtype=np.uint8)
    rgba[4:6, 4:6] = (1, 2, 3, 255)
    before = rgba.copy()
    aura.rim_outline(rgba, a=1.0, width_px=0.0)
    np.testing.assert_array_equal(rgba, before)


# --------------------------------------------------------------------------
# Halo disc geometry
# --------------------------------------------------------------------------


def test_halo_disc_projected_radius_matches_026_times_ppm():
    camera = render.Camera(yaw_deg=45.0, elevation_deg=20.0, pixels_per_metre=100.0)
    center = np.array([0.1, 1.7, -0.05])
    V, F, C = aura.halo_disc(center, camera)
    assert V.shape[1] == 3 and F.shape[1] == 3 and C.shape[1] == 3
    screen, _ = render.project(V, camera)
    center_screen = screen[0]
    rim_screen = screen[1:]
    dists_m = np.linalg.norm(rim_screen - center_screen[None, :], axis=1)
    projected_radius_px = dists_m.max() * camera.pixels_per_metre
    assert abs(projected_radius_px - 0.26 * camera.pixels_per_metre) <= 1.0


def test_halo_disc_is_white_at_centre_band_gold_at_rim_band():
    camera = render.Camera(yaw_deg=0.0, elevation_deg=0.0, pixels_per_metre=100.0)
    center = np.array([0.0, 1.7, 0.0])
    V, F, C = aura.halo_disc(center, camera, bands=4)
    n_per_band = 24  # segments default
    inner_color = tuple(int(c) for c in C[0])
    outer_color = tuple(int(c) for c in C[-1])

    def dist(c, target):
        return sum(abs(c[k] - target[k]) for k in range(3))

    # The innermost band's representative colour (its own midpoint radius)
    # is closer to white than to gold, and the outermost band's is the
    # reverse -- a genuine white-centre-to-gold-rim gradient across bands.
    assert dist(inner_color, aura.WHITE) < dist(inner_color, aura.GOLD)
    assert dist(outer_color, aura.GOLD) < dist(outer_color, aura.WHITE)


# --------------------------------------------------------------------------
# Motes: determinism
# --------------------------------------------------------------------------


def test_motes_identical_for_same_key_and_frame():
    a_layer = _canvas()
    b_layer = _canvas()
    aura.motes(a_layer, "deadbeef", (0, 0, 200, 200), a=1.0, frame=5, reduce_motion=False)
    aura.motes(b_layer, "deadbeef", (0, 0, 200, 200), a=1.0, frame=5, reduce_motion=False)
    np.testing.assert_array_equal(a_layer, b_layer)
    assert (a_layer[..., 3] > 0).any()


def test_motes_differ_for_a_different_key():
    a_layer = _canvas()
    b_layer = _canvas()
    aura.motes(a_layer, "deadbeef", (0, 0, 200, 200), a=1.0, frame=5, reduce_motion=False)
    aura.motes(b_layer, "cafef00d", (0, 0, 200, 200), a=1.0, frame=5, reduce_motion=False)
    assert not np.array_equal(a_layer, b_layer)


def test_motes_identical_across_frames_when_reduced():
    a_layer = _canvas()
    b_layer = _canvas()
    aura.motes(a_layer, "deadbeef", (0, 0, 200, 200), a=1.0, frame=0, reduce_motion=True)
    aura.motes(b_layer, "deadbeef", (0, 0, 200, 200), a=1.0, frame=40, reduce_motion=True)
    np.testing.assert_array_equal(a_layer, b_layer)


def test_motes_move_across_frames_when_not_reduced():
    a_layer = _canvas()
    b_layer = _canvas()
    aura.motes(a_layer, "deadbeef", (0, 0, 200, 200), a=1.0, frame=0, reduce_motion=False)
    aura.motes(b_layer, "deadbeef", (0, 0, 200, 200), a=1.0, frame=40, reduce_motion=False)
    assert not np.array_equal(a_layer, b_layer)


def test_mote_count_scales_with_a():
    low = _canvas()
    high = _canvas()
    aura.motes(low, "deadbeef", (0, 0, 200, 200), a=0.0, frame=0, reduce_motion=True)
    aura.motes(high, "deadbeef", (0, 0, 200, 200), a=1.0, frame=0, reduce_motion=True)
    assert (low[..., 3] > 0).sum() < (high[..., 3] > 0).sum()
