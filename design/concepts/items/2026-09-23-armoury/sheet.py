"""Render icons as a contact sheet on stone bag tiles, then screenshot it with headless Chrome.

    python3 sheet.py <out.png> [id id ...]      (no ids: every icon in icons/)

Tiles are 128 px (the bag's slot at roughly 2x) with a small 48 px copy beside each, which is
about the size a phone shows in the 28-slot bag, so both readings can be judged at once.
"""

import json
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).parent
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
PROFILE = (
    "/Volumes/2TB SSD_Storage/MacOffload/Development/Scratch/ironroad/armoury-chrome"
)
RARITY = {
    "junk": "#8b857a",
    "common": "#d9cfb6",
    "uncommon": "#7fb069",
    "rare": "#5b9bd5",
    "epic": "#a978d0",
    "legendary": "#e8913a",
}

out = Path(sys.argv[1])
ids = sys.argv[2:] or sorted(p.stem for p in (HERE / "icons").glob("*.svg"))
items = {i["id"]: i for i in json.loads((HERE / "items.json").read_text())}
kit = (HERE / "kit.svg").read_text()

tiles = []
for iid in ids:
    svg = (HERE / "icons" / f"{iid}.svg").read_text()
    it = items.get(iid, {"name": iid, "rarity": "common"})
    tiles.append(f"""<figure><div class="tile" style="--r:{RARITY[it["rarity"]]}">{svg}</div>
<div class="small tile" style="--r:{RARITY[it["rarity"]]}">{svg}</div>
<figcaption>{it["name"]}</figcaption></figure>""")

cols = 6
rows = (len(tiles) + cols - 1) // cols
html = f"""<!doctype html><meta charset="utf-8"><style>
body{{margin:0;padding:16px;background:#16140f;font:13px Georgia,serif;color:#e9dcb8}}
.grid{{display:grid;grid-template-columns:repeat({cols},200px);gap:14px}}
figure{{margin:0;display:grid;grid-template-columns:128px 56px;gap:8px;align-items:end}}
.tile{{width:128px;height:128px;border-radius:10px;border:2px solid var(--r);
background:radial-gradient(circle at 35% 30%,#5b574d,#3a372f 60%,#2a2721);box-shadow:inset 0 0 0 3px #1f1c17}}
.tile svg{{width:100%;height:100%;display:block}}
.small{{width:48px;height:48px;border-radius:6px}}
figcaption{{grid-column:1/-1;font-size:12px}}
</style>{kit}<div class="grid">{"".join(tiles)}</div>"""
sheet = out.with_suffix(".html")
sheet.write_text(html)
height = 32 + rows * 172
before = out.stat().st_mtime if out.exists() else 0
# Headless Chrome on macOS writes the screenshot and then often fails to exit, so a timeout
# after the file has been rewritten counts as success.
try:
    subprocess.run(
        [
            CHROME,
            "--headless=new",
            "--disable-gpu",
            "--hide-scrollbars",
            "--no-first-run",
            f"--user-data-dir={PROFILE}/{out.stem}",  # one profile per sheet, so parallel renders never share a lock
            f"--screenshot={out}",
            f"--window-size={cols * 214 + 32},{height}",
            sheet.as_uri(),
        ],
        capture_output=True,
        timeout=25,
    )
except subprocess.TimeoutExpired:
    pass
if not out.exists() or out.stat().st_mtime <= before:
    sys.exit(f"Chrome did not write {out}")
print(f"{len(ids)} icons -> {out}")
