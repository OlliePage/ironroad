"""Puts `tools/world` on `sys.path` so `import ironroad_world` works with no
installed package and no pyproject.toml. Nothing else lives here.
"""

from __future__ import annotations

import sys
from pathlib import Path

_TOOLS_WORLD = Path(__file__).resolve().parent.parent
if str(_TOOLS_WORLD) not in sys.path:
    sys.path.insert(0, str(_TOOLS_WORLD))
