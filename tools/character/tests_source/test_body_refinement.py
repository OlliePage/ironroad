"""Regression checks for the shoulder bridge and provisional surface paint.

These diagnose the stage-two source. They do not replace the existing body
contract, posed-body matrix, or an independent review from the game camera.
"""
from __future__ import annotations

import io
import os
from pathlib import Path
import sys

import numpy as np
from PIL import Image
import pytest

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tools/character"))

from ironroad_character import geometry, gltf


@pytest.fixture(scope="module")
def study():
    source = Path(os.environ.get(
        "IRONROAD_BODY_SOURCE",
        str(REPO / "assets/character/sources/base_body.source.glb"),
    ))
    return gltf.read_glb(source)


@pytest.mark.parametrize("side", [-1, 1])
def test_clavicle_deltoid_bridge_has_no_pinched_notch(study, side):
    p = study.primitives[0]
    x = np.linspace(.10, .26, 65)
    origins = np.column_stack((side*x, np.full_like(x, 1.7), np.zeros_like(x)))
    direction = np.tile([0, -1, 0], (len(x), 1))
    hit, distance, _, _ = geometry.ray_hits(
        origins, direction, p.positions, p.indices, .4,
    )
    assert np.all(hit), "The clavicle/deltoid bridge must be continuous skin"
    height = 1.7-distance
    left_peak = np.maximum.accumulate(height)
    right_peak = np.maximum.accumulate(height[::-1])[::-1]
    notch = np.minimum(left_peak, right_peak)-height
    # The original loft junction had a 23 mm trough at the medial deltoid.
    # Keep a shallow anatomical depression possible while catching that join.
    assert notch.max() < .008, f"Shoulder bridge notch is {notch.max()*1000:.1f} mm"


def _sample(image, uv):
    """glTF linear image sampling in its top-left UV convention."""
    shape = uv.shape[:-1]
    points = np.reshape(uv, (-1, 2))*[image.shape[1], image.shape[0]]-.5
    points = np.clip(points, 0, [image.shape[1]-1, image.shape[0]-1])
    low = np.floor(points).astype(int)
    high = np.minimum(low+1, [image.shape[1]-1, image.shape[0]-1])
    weight = points-low
    a = image[low[:, 1], low[:, 0]]
    b = image[low[:, 1], high[:, 0]]
    c = image[high[:, 1], low[:, 0]]
    d = image[high[:, 1], high[:, 0]]
    horizontal = weight[:, :1]
    result = (a*(1-horizontal)+b*horizontal)*(1-weight[:, 1:])
    result += (c*(1-horizontal)+d*horizontal)*weight[:, 1:]
    return result.reshape((*shape, 3))


def test_provisional_palette_cannot_smear_unrelated_features_across_a_triangle(study):
    p = study.primitives[0]
    png = study.materials[p.material]["baseColorTexture"]
    image = np.asarray(Image.open(io.BytesIO(png)).convert("RGB"), dtype=float)/255
    corner_uv = np.asarray(p.texcoords)[p.indices]
    corners = _sample(image, corner_uv)
    low, high = corners.min(axis=1), corners.max(axis=1)
    for weights in ((1/3, 1/3, 1/3), (.6, .2, .2), (.2, .6, .2), (.2, .2, .6)):
        interior_uv = np.einsum("tvc,v->tc", corner_uv, weights)
        interior = _sample(image, interior_uv)
        # The former face/body islands swept across unrelated eye, mouth and
        # scalp pixels between skin-coloured triangle corners. A continuous
        # study palette must interpolate within its actual corner colours.
        assert np.all(interior >= low-.015)
        assert np.all(interior <= high+.015)
