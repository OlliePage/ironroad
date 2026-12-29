"""Puts `tools/character` on `sys.path` so `import ironroad_bake` and
`import ironroad_character` work with no installed package, exactly as
`tests/conftest.py` does for the conformance suite. This file has exactly
that one responsibility; each test module reads the committed assets under
`design/assets/character` itself (`REPO_ROOT = Path(__file__).resolve().parents[3]`)
and skips when they are absent.
"""

from __future__ import annotations

import sys
from pathlib import Path

_TOOLS_CHARACTER = Path(__file__).resolve().parent.parent
if str(_TOOLS_CHARACTER) not in sys.path:
    sys.path.insert(0, str(_TOOLS_CHARACTER))
