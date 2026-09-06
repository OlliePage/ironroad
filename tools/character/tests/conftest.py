"""Puts `tools/character` on `sys.path` so `import ironroad_character` works
with no installed package and no pyproject.toml.

This file has exactly that one responsibility; fixtures (built body, clips,
garments) are added by Task 10.
"""

from __future__ import annotations

import sys
from pathlib import Path

_TOOLS_CHARACTER = Path(__file__).resolve().parent.parent
if str(_TOOLS_CHARACTER) not in sys.path:
    sys.path.insert(0, str(_TOOLS_CHARACTER))
