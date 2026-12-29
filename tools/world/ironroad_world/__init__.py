"""Ironroad world pipeline: the reference generator, composer, chart layout
and conformance suite for `docs/world/world-contract.md`.
"""

from __future__ import annotations

CONTRACT_VERSION = "1.1.0"
# The version a new region is made with. `generate` still runs every version in
# `contract.GENERATOR_PREFIXES`, because a region keeps the one it started with
# (§8.3, §10).
GENERATOR_VERSION = "1.1.0"
