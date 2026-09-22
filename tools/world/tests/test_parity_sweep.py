"""The committed generator parity sweep is what the reference produces today.

The Swift port (`Sources/IronroadCore/World/`) is tested against
`assets/world/parity/1.0.0/generator-sweep.json`; if the reference changed
without the sweep being regenerated, the Swift test would be checking the
port against a reference that no longer exists. This fails first.
"""

from __future__ import annotations

import parity_sweep


def test_W_DET_02_parity_sweep_is_current():
    assert parity_sweep.main(["--check"]) == 0


def test_parity_sweep_includes_refusals_the_port_must_copy():
    sweep = parity_sweep.build()
    refused = [case for case in sweep["cases"] if "refused" in case]
    # The deliberately out-of-range profile is refused on every seed ...
    assert {case["profile"] for case in refused} >= {"refused"}
    # ... and every refusal names only §12 rows.
    assert all(code.startswith("W-") for case in refused for code in case["refused"])
