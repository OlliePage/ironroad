from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from levels import stage, weight  # noqa: E402


def test_bounds():
    assert stage(1) == 1 and weight(1) == 0.0
    assert stage(99) == 20 and weight(99) == 1.0


def test_level_40_is_stage_8():
    assert stage(40) == 8


def test_monotonic_and_twenty_stages():
    stages = [stage(level) for level in range(1, 100)]
    assert stages == sorted(stages) and set(stages) == set(range(1, 21))


def test_out_of_range_clamps():
    assert stage(0) == 1 and stage(120) == 20
