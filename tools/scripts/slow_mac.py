"""One setting for a Mac that runs far below its normal speed.

The release scripts' time limits were set on healthy Macs. In December 2026 a
Mac mini ran at under a fifth of its speed for a day, and every one of them
would have stopped a release that had nothing wrong with it. On such a Mac,
IRONROAD_SLOW_MAC=6 gives each local command six times as long. It lengthens
limits only: no check is skipped, and a hang is still caught.
"""
import os

LARGEST = 20


def time_limit(seconds):
    """The limit in seconds, stretched by IRONROAD_SLOW_MAC when that is set."""
    value = os.environ.get("IRONROAD_SLOW_MAC", "1")
    try:
        factor = float(value)
    except ValueError:
        factor = 0
    # Also refuses "nan", which no comparison accepts.
    if not 1 <= factor <= LARGEST:
        raise ValueError(
            f"IRONROAD_SLOW_MAC is {value!r}; use a number from 1 to {LARGEST}, or leave it unset."
        )
    return seconds * factor
