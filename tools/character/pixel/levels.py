"""Skill level to muscle growth weight for the pixel traveller (AD-040).

Each lifting muscle follows only its own skill. Levels 1-99 fall on 20 stages
so neighbouring stages stay far enough apart to read at widget size.
"""
from __future__ import annotations

STAGES = 20
MAX_LEVEL = 99


def stage(level: int) -> int:
    return min(STAGES, max(1, 1 + ((level - 1) * STAGES) // MAX_LEVEL))


def weight(level: int) -> float:
    return (stage(level) - 1) / (STAGES - 1)
