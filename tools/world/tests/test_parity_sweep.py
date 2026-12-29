"""The committed generator parity sweep is what the reference produces today.

The Swift port (`game/sources/IronroadCore/World/`) is tested against
`design/assets/world/parity/<version>/generator-sweep.json`; if the reference changed
without the sweep being regenerated, the Swift test would be checking the
port against a reference that no longer exists. This fails first.
"""

from __future__ import annotations

import json

import parity_sweep
import pytest


def test_W_DET_02_parity_sweep_is_current():
    assert parity_sweep.main(["--check"]) == 0


@pytest.mark.parametrize("version", parity_sweep.VERSIONS)
def test_parity_sweep_includes_refusals_the_port_must_copy(version):
    sweep = json.loads(parity_sweep.output(version).read_text())
    refused = [case for case in sweep["cases"] if "refused" in case]
    # The deliberately out-of-range profile is refused on every seed ...
    assert {case["profile"] for case in refused} >= {"refused"}
    # ... and every refusal names only §12 rows.
    assert all(code.startswith("W-") for case in refused for code in case["refused"])
