"""Assemble armoury.html: the material kit, each catalogued item's icon, the data, the page.

The page shows every icon through pixel.js, the one art treatment (small, graded towards the
game's own equipment glyphs, outlined). Glows are stripped here because that look has none.
"""

import json
import re
from pathlib import Path

HERE = Path(__file__).parent
data = json.loads((HERE / "odds.json").read_text())
items, pacing = data["items"], data["pacing"]
kit = (HERE / "kit.svg").read_text()
kit_defs = kit[kit.index("<defs>") + len("<defs>") : kit.index("</defs>")]
GLOW = re.compile(
    r'<(?:ellipse|circle|rect|path)\b[^>]*(?:url\(#ir-glow\)|filter="url\(#ir-soft\)")[^>]*/>'
)

icons = {}
for it in items:
    path = HERE / "icons" / f"{it['id']}.svg"
    # The page only needs to know whether art exists; the drawing brief stays in catalogue.py.
    it["art"] = path.exists()
    if it["art"]:
        inner = re.sub(r"^\s*<svg[^>]*>", "", path.read_text().strip())
        inner = re.sub(r"</svg>\s*$", "", inner)
        icons[it["id"]] = GLOW.sub("", inner)

page = (
    (HERE / "template.html")
    .read_text()
    .replace("/*PIXEL*/", (HERE / "pixel.js").read_text())
    .replace("/*KIT*/", json.dumps(kit_defs))
    .replace("/*ICONS*/", json.dumps(icons, ensure_ascii=False))
    .replace(
        "/*DATA*/", json.dumps({"items": items, "pacing": pacing}, ensure_ascii=False)
    )
)
(HERE / "armoury.html").write_text(page)
print(
    f"{len(items)} items, {len(icons)} icons, {len(page) // 1024} KB -> {HERE / 'armoury.html'}"
)
missing = [i["id"] for i in items if i["status"] == "new" and not i["art"]]
if missing:
    print("no art yet:", ", ".join(missing))
