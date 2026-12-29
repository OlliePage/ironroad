"""The creatures of the fights: a drawing for each thing the fight has them do,
and each of them standing where it says it stands."""
from __future__ import annotations

import json
import struct
import zlib
from pathlib import Path

import numpy as np
import pytest

from ironroad_creatures import __main__ as cli
from ironroad_creatures.stand import Stood

PAGES = list(cli.CREATURES.values())
STANDING = [(page, posture, page.POSES[pose]) for page in PAGES for posture, pose in page.DRAWINGS.items() if posture not in ("struck", "down")]


def _read(data: bytes) -> np.ndarray:
    """The pixels of a file that `cli.png` wrote."""
    (wide, high), (long,) = struct.unpack(">II", data[16:24]), struct.unpack(">I", data[33:37])
    rows = np.frombuffer(zlib.decompress(data[41:41 + long]), np.uint8).reshape(high, 1 + wide * 4)
    assert (rows[:, 0] == 2).all()
    return np.cumsum(rows[:, 1:], axis=0, dtype=np.uint8).reshape(high, wide, 4)


@pytest.mark.parametrize("page", PAGES, ids=lambda page: page.NAME)
def test_there_is_a_pose_and_a_picture_for_each_thing_it_does(page):
    assert set(page.DRAWINGS) == {"", "readied", "drawn", "struck", "jolted", "down", "raised"}
    assert set(page.DRAWINGS.values()) == set(page.POSES)
    size = (round(page.WINDOW[2] * cli.SCALE), round(page.WINDOW[3] * cli.SCALE))
    for posture in page.DRAWINGS:
        name = cli.named(page, posture)
        folder = cli.APP / f"{name}.imageset"
        assert json.loads((folder / "Contents.json").read_text())["images"] == [{"filename": f"{name}.png", "idiom": "universal"}]
        data = (folder / f"{name}.png").read_bytes()
        # They lie on one another, so they are all one size.
        assert struct.unpack(">II", data[16:24]) == size, name
        # None of it is cut off by the edge of its picture.
        solid = _read(data)[..., 3]
        assert max(solid[0].max(), solid[-1].max(), solid[:, 0].max(), solid[:, -1].max()) == 0, name


@pytest.mark.parametrize("page, posture, pose", STANDING, ids=lambda value: value if isinstance(value, str) else "")
def test_its_paws_are_where_they_were_put(page, posture, pose):
    stood = Stood(page.JOINTS, page.SOLES, pose)
    for corner, (moved, heel, hang) in pose.paws.items():
        if hang:
            continue
        toe = f"pet_toe_{corner}"
        sole = stood.out(toe, page.SOLES[corner][None])[0]
        # A leg that cannot reach stays a little short of the ground. None goes through it.
        assert np.linalg.norm(sole - (page.SOLES[corner] + moved)) < 0.03, (posture, corner)


@pytest.mark.parametrize("page", PAGES, ids=lambda page: page.NAME)
def test_both_sides_are_alike(page):
    for flesh in page.FLESH:
        if flesh.joint.endswith("_FL") or flesh.joint.endswith("_HL"):
            other = next(f for f in page.FLESH if f.joint == flesh.joint[:-1] + "R" and np.allclose(np.multiply(f.start, (-1, 1, 1)), flesh.start)
                         and np.allclose(np.multiply(f.end, (-1, 1, 1)), flesh.end))
            assert (other.hair, other.rise, other.thick) == (flesh.hair, flesh.rise, flesh.thick)


def test_a_drawing_is_written_as_a_screen_reads_it():
    cut = np.zeros((2, 3, 4))
    cut[0, 0] = (0.5, 0.25, 0, 0.5)
    cut[1, 2] = (0.2, 0.2, 0.2, 1)
    data = cli.png(cut)
    pixels = _read(data)
    assert pixels[0, 0, 3] == 128 and pixels[1, 2, 3] == 255 and pixels[0, 2, 3] == 0 and pixels[1, 2, 0] == pixels[1, 2, 1] > 51
    assert data[:8] == b"\x89PNG\r\n\x1a\n" and struct.unpack(">II", data[16:24]) == (3, 2) and data[25] == 6
    assert Path(cli.APP).name == "CreatureAssets.xcassets"
