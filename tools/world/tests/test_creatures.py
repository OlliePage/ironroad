"""The creatures of the fights: a drawing for each thing the fight has them do,
and each of them standing where it says it stands."""
from __future__ import annotations

import json
import struct
from pathlib import Path

import numpy as np
import pytest

from ironroad_creatures import __main__ as cli
from ironroad_creatures.stand import Stood

PAGES = list(cli.CREATURES.values())
STANDING = [(page, posture, page.POSES[pose]) for page in PAGES for posture, pose in page.DRAWINGS.items() if posture not in ("struck", "down")]


@pytest.mark.parametrize("page", PAGES, ids=lambda page: page.NAME)
def test_there_is_a_pose_and_a_picture_for_each_thing_it_does(page):
    assert set(page.DRAWINGS) == {"", "readied", "drawn", "struck", "jolted", "down", "raised"}
    assert set(page.DRAWINGS.values()) == set(page.POSES)
    size = (round(page.WINDOW[2] * cli.SCALE), round(page.WINDOW[3] * cli.SCALE))
    for posture in page.DRAWINGS:
        name = cli.named(page, posture)
        folder = cli.APP / f"{name}.imageset"
        assert json.loads((folder / "Contents.json").read_text())["images"] == [{"filename": f"{name}.png", "idiom": "universal"}]
        # They lie on one another, so they are all one size.
        assert struct.unpack(">II", (folder / f"{name}.png").read_bytes()[16:24]) == size, name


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
    data = cli.png(cut)
    assert data[:8] == b"\x89PNG\r\n\x1a\n" and struct.unpack(">II", data[16:24]) == (3, 2) and data[25] == 6
    assert Path(cli.APP).name == "CreatureAssets.xcassets"
