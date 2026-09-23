"""Build the static art-review gallery from collection.json using only the stdlib.

Run this file from any directory. It writes only its adjacent index.html and
does not inspect, transform, or copy image bytes. Missing generation outputs
are reported without blocking the gallery build.
"""

from collections import Counter
from html import escape
import json
from pathlib import Path, PurePosixPath
import re
from urllib.parse import quote


HERE = Path(__file__).resolve().parent
SLOTS = ("head", "body", "legs", "hands", "feet")
EXTRA_GROUPS = (
    ("weapons", "Weapons", "Five different silhouettes, from a ring-handled dirk to a broad sea-worn blade."),
    ("capes", "Capes", "Three full capes, shown from the back so the cloth and embroidered symbols can be compared."),
    ("provisions", "Provisions", "Shakes, ingredients, chalk and a separate pair of leather palm-guards."),
)


CSS = """
:root{color-scheme:dark;--ink:#e5dbc3;--muted:#bdb8a8;--bronze:#c1b084;--line:#57503e;--page:#181711;--card:#211f19;font-family:Georgia,serif;color:var(--ink);background:var(--page)}
*{box-sizing:border-box}html{scroll-padding-top:24px}body{max-width:1400px;margin:0 auto;padding:38px 30px 28px}a{color:var(--bronze);text-underline-offset:3px}a:hover{color:#f0dfb9}a:focus-visible,input:focus-visible{outline:3px solid #dcca82;outline-offset:4px}.skip{position:absolute;left:20px;top:-100px;background:var(--page);padding:12px;z-index:10}.skip:focus{top:12px}
header{max-width:930px}header .back{font:14px system-ui}h1{font-size:clamp(32px,4vw,48px);line-height:1.12;font-weight:400;margin:22px 0 14px}header p{max-width:74ch;line-height:1.65;color:var(--muted);margin:12px 0}.counts{font:14px/1.7 system-ui;color:var(--ink);margin:18px 0 0}.status{font:13px/1.7 system-ui}
nav{margin:26px 0 20px;padding:16px 0;border-top:1px solid var(--line);border-bottom:1px solid var(--line)}nav ul{display:flex;flex-wrap:wrap;gap:10px 22px;list-style:none;margin:0;padding:0}nav a{display:inline-block;padding:4px 0;font:14px system-ui}
fieldset{border:1px solid var(--line);padding:10px 16px 12px;margin:0 0 38px;max-width:690px}legend{padding:0 7px;font-size:17px}label{display:inline-flex;align-items:center;gap:7px;margin:5px 22px 5px 0;font:14px system-ui;cursor:pointer}input{accent-color:#c1b084;width:16px;height:16px;margin:0}.hint{font:12px/1.6 system-ui;color:var(--muted);margin:6px 0 0}
.collection-section{margin:0 0 44px;scroll-margin-top:24px}.section-heading{display:flex;align-items:baseline;justify-content:space-between;gap:16px;flex-wrap:wrap;margin-bottom:10px}h2{font-size:28px;font-weight:400;margin:0}.theme{font:13px system-ui;color:var(--bronze)}.section-note{font:13px/1.65 system-ui;max-width:95ch;color:var(--muted);margin:0 0 18px}.gallery{display:grid;grid-template-columns:repeat(5,minmax(0,1fr));gap:14px}.gallery-capes{grid-template-columns:repeat(3,minmax(0,1fr));max-width:800px}.gallery-provisions{grid-template-columns:repeat(3,minmax(0,1fr));max-width:1040px}
article{min-width:0;background:var(--card);padding:13px;border:1px solid #4c4537;display:flex;flex-direction:column}.slot{font:12px system-ui;color:var(--bronze);margin:0 0 7px}h3{font-size:17px;line-height:1.3;font-weight:400;min-height:2.6em;margin:0 0 12px;overflow-wrap:anywhere}.stage{height:168px;display:grid;place-items:center;border:1px solid #595243;text-decoration:none}.art{background:radial-gradient(circle at 35% 30%,#5b574d,#3a372f 60%,#2a2721)}.stage img{width:144px;height:144px;max-width:100%;object-fit:contain;image-rendering:pixelated}.samples{display:flex;align-items:flex-end;gap:16px;margin:14px 0 12px}figure{margin:0}.sample{display:grid;place-items:center;padding:5px;border:1px solid #5c5547}.sample img{display:block;object-fit:contain;image-rendering:pixelated}figcaption{font:11px system-ui;color:var(--muted);margin-top:5px}.origin{font:11px/1.5 system-ui;color:var(--muted);margin:0 0 12px}.links{display:flex;flex-wrap:wrap;gap:12px;margin-top:auto;font:12px/1.6 system-ui}.links a{padding:3px 0}
body:has(#parchment:checked) .art{background:#d6ccb6}body:has(#checker:checked) .art{background-color:#45443e;background-image:linear-gradient(45deg,#656359 25%,transparent 25%),linear-gradient(-45deg,#656359 25%,transparent 25%),linear-gradient(45deg,transparent 75%,#656359 75%),linear-gradient(-45deg,transparent 75%,#656359 75%);background-size:24px 24px;background-position:0 0,0 12px,12px -12px,-12px 0}
footer{border-top:1px solid var(--line);padding-top:18px;font:12px/1.8 system-ui;color:var(--muted);max-width:95ch}footer p{margin:8px 0}
@media(max-width:1120px){.gallery{grid-template-columns:repeat(3,minmax(0,1fr))}.gallery-capes,.gallery-provisions{max-width:none}}
@media(max-width:760px){body{padding:28px 20px}.gallery{grid-template-columns:repeat(2,minmax(0,1fr))}.section-heading{gap:8px}.section-note{max-width:70ch}}
@media(max-width:430px){body{padding:24px 16px}.gallery{grid-template-columns:minmax(0,1fr)}article{padding:16px}h3{min-height:0}.stage{height:178px}.section-heading{display:block}.theme{display:block;margin-top:8px}label{margin-right:16px}.collection-section{margin-bottom:36px}}
@media print{ :root{color-scheme:light}body{max-width:none;padding:0;color:#222;background:white;font-size:10pt}header p,.counts,.section-note,.theme,.slot,.origin,figcaption{color:#444}h1{font-size:28pt}h2{font-size:20pt}h3{font-size:11pt}nav,fieldset,.skip,.back,.links,footer{display:none}.collection-section{break-inside:avoid;margin:20px 0;page-break-inside:avoid}.gallery{grid-template-columns:repeat(5,minmax(0,1fr));gap:6px}.gallery-capes{grid-template-columns:repeat(3,minmax(0,1fr))}.gallery-provisions{grid-template-columns:repeat(3,minmax(0,1fr))}article{background:white;padding:7px;border-color:#bbb;break-inside:avoid}.stage{height:120px}.stage img{width:112px;height:112px}.art{print-color-adjust:exact;-webkit-print-color-adjust:exact}.samples{gap:8px}.sample{padding:2px}.origin{font-size:8pt}.section-note{font-size:9pt}}
"""


def asset_paths(item):
    path = PurePosixPath(item.get("reuse") or f"{item['id']}.png")
    if path.is_absolute() or ":" in str(path):
        raise ValueError(f"Expected a relative image path for {item['id']}")
    return str(path), str(path.with_suffix(".prompt.txt"))


def link_path(path):
    return escape(quote(path, safe="/._-"), quote=True)


def render_card(item):
    image_path, prompt_path = asset_paths(item)
    image_url, prompt_url = link_path(image_path), link_path(prompt_path)
    name = escape(item["name"])
    slot = item["slot"].capitalize()
    if item.get("reuse"):
        status = "Approved image from the first review"
    elif item.get("sourceStatus") == "new-proposed-art":
        status = "New item proposal"
    else:
        status = "From the Armoury item concepts"
    samples = "".join(
        f'<figure><div class="sample art"><img src="{image_url}" alt="" '
        f'width="{size}" height="{size}" loading="lazy" decoding="async"></div>'
        f'<figcaption>{size} px</figcaption></figure>'
        for size in (48, 56)
    )
    return f'''<article id="item-{item['id']}" aria-labelledby="name-{item['id']}">
<p class="slot">{escape(slot)}</p><h3 id="name-{item['id']}">{name}</h3>
<a class="stage art" href="{image_url}" aria-label="Open the original image of {name}"><img src="{image_url}" alt="{name} inventory artwork" width="144" height="144" loading="lazy" decoding="async"></a>
<div class="samples">{samples}</div><p class="origin">{status}</p>
<div class="links"><a href="{image_url}">Original PNG</a><a href="{prompt_url}">Exact prompt</a></div>
</article>'''


def render_section(section_id, name, note, items, theme=None):
    detail = f'<span class="theme">{escape(theme)} · Head / Body / Legs / Hands / Feet</span>' if theme else ""
    cards = "\n".join(render_card(item) for item in items)
    return f'''<section class="collection-section" id="{section_id}" aria-labelledby="heading-{section_id}">
<div class="section-heading"><h2 id="heading-{section_id}">{escape(name)}</h2>{detail}</div>
<p class="section-note">{escape(note)}</p><div class="gallery gallery-{section_id}">
{cards}
</div></section>'''


def build(collection):
    items = collection["items"]
    by_id = {item["id"]: item for item in items}
    if len(by_id) != len(items):
        raise ValueError("Duplicate item IDs")
    all_ids = [item["id"] for item in items] + [group["id"] for group in collection["sets"]]
    if any(not re.fullmatch(r"[a-z][a-z0-9_]*", item_id) for item_id in all_ids):
        raise ValueError("IDs must contain only lowercase letters, digits and underscores")
    reused = sum(bool(item.get("reuse")) for item in items)
    actual = (len(items), len(items) - reused, reused)
    declared = tuple(collection[key] for key in ("requestedSlots", "newImages", "reusedImages"))
    if actual != declared:
        raise ValueError(f"Collection counts disagree: actual {actual}, declared {declared}")
    sections, navigation, used = [], [], []
    for group in collection["sets"]:
        members = [by_id[item_id] for item_id in group["items"]]
        if Counter(item["slot"] for item in members) != Counter(SLOTS):
            raise ValueError(f"{group['id']} must have one image for each of {SLOTS}")
        if any(item["group"] != group["id"] for item in members):
            raise ValueError(f"{group['id']} has a member assigned to another group")
        members.sort(key=lambda item: SLOTS.index(item["slot"]))
        used.extend(item["id"] for item in members)
        sections.append(render_section(group["id"], group["name"], group["palette"].capitalize() + ".", members, group["theme"]))
        navigation.append((group["id"], group["name"]))
    for group_id, name, note in EXTRA_GROUPS:
        members = [item for item in items if item["group"] == group_id]
        used.extend(item["id"] for item in members)
        sections.append(render_section(group_id, name, note, members))
        navigation.append((group_id, name))
    if Counter(used) != Counter(by_id.keys()):
        raise ValueError("Every collection item must appear exactly once in the gallery")
    nav = "".join(f'<li><a href="#{group_id}">{escape(name)}</a></li>' for group_id, name in navigation)
    counts = Counter(item["group"] for item in items)
    armour_count = sum(counts[group["id"]] for group in collection["sets"])
    section_html = "\n".join(sections)
    return f'''<!doctype html>
<!-- Generated by build_gallery.py from collection.json. -->
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Ironroad Armoury · Six complete sets</title><style>{CSS}</style></head><body>
<a class="skip" href="#collection">Skip to the item collection</a>
<header id="top"><a class="back" href="../2026-09-23-armoury-imagegen/index.html">First Armoury image review</a>
<h1>The traveller’s wardrobe</h1>
<p>Six complete armour sets for Strength, Prayer and Endurance, with weapons, capes and provisions for the road. Compare each family from head to feet, then inspect every object at bag size.</p>
<p class="counts">{len(items)} individual items: {armour_count} armour pieces, {counts['weapons']} weapons, {counts['capes']} capes and {counts['provisions']} provisions.</p>
<p class="status">Art review · {collection['newImages']} new images and {reused} approved images retained from the first review. These are visual proposals; game items, effects and drop rates are unchanged.</p></header>
<nav aria-label="Jump to a collection"><ul>{nav}</ul></nav>
<fieldset><legend>Inspect the artwork against</legend><label><input type="radio" id="stone" name="surface" checked>Stone</label><label><input type="radio" id="parchment" name="surface">Parchment</label><label><input type="radio" id="checker" name="surface">Transparency grid</label><p class="hint">The same background applies to the large previews and the 48 / 56 px samples. Open an original PNG to inspect it at full size.</p></fieldset>
<main id="collection">{section_html}</main>
<footer><a href="#top">Back to top</a> · <a href="collection.json">Collection and art briefs</a> · <a href="../2026-09-23-armoury/armoury.html">Original Armoury catalogue</a>
<p>Original image files are shown at different display sizes. No backgrounds, borders or labels are baked into the artwork by this gallery. Strength, Prayer and Endurance are review groupings; this page defines no new skill, item statistic or set bonus.</p></footer>
</body></html>
'''


def main():
    collection = json.loads((HERE / "collection.json").read_text(encoding="utf-8"))
    output = build(collection)
    (HERE / "index.html").write_text(output, encoding="utf-8")
    missing = [path for item in collection["items"] for path in asset_paths(item) if not (HERE / path).is_file()]
    print(f"Built {HERE / 'index.html'}: {len(collection['items'])} items; {len(missing)} image/prompt files pending.")


if __name__ == "__main__":
    main()
