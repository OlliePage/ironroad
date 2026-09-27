"""Publishable comparison page for the thirty existing outfit pieces.

Copies original image bytes; all resizing is browser presentation. This does
not approve art or install runtime assets. Pass the existing Site dist path.
"""
from __future__ import annotations

import argparse
import hashlib
import html
import json
from pathlib import Path
import shutil

ROOT = Path(__file__).resolve().parents[2]
PACK = ROOT / "design/items/candidates/armoury-pilot-style-v1"
SLOTS = ("head", "body", "legs", "hands", "feet")
SLOT_NAMES = {"head": "Head", "body": "Torso", "legs": "Legs", "hands": "Hands", "feet": "Feet"}


def copy_verified(source: Path, target: Path, expected: str | None = None) -> str:
    digest = hashlib.sha256(source.read_bytes()).hexdigest()
    if expected and digest != expected:
        raise ValueError(f"Source hash changed: {source}")
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source, target)
    if hashlib.sha256(target.read_bytes()).hexdigest() != digest:
        raise ValueError(f"Copy mismatch: {target}")
    return digest


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("site_dist", type=Path)
    args = parser.parse_args()
    dist = args.site_dist.resolve(strict=True)
    out = dist / "armoury"
    out.mkdir(exist_ok=True)
    manifest = json.loads((PACK / "manifest.json").read_text())
    entries = manifest["assets"]
    assert len(entries) == 30 and len({a["asset_id"] for a in entries}) == 30
    parts: list[str] = []
    receipts: list[dict] = []
    revised_count = 0
    for family in manifest["art_sets"]:
        fid = family["set_id"]
        members = [a for a in entries if a["set_id"] == fid]
        assert {a["slot"] for a in members} == set(SLOTS) and len(members) == 5
        cards = []
        for item in sorted(members, key=lambda a: SLOTS.index(a["slot"])):
            aid = item["asset_id"]
            name = html.escape(item["name"])
            old = f"originals/{aid}.png"
            copy_verified(ROOT / item["original"], out / old, item["original_sha256"])
            source = PACK / item["revised"]
            revised = source.is_file() and item["status"] == "style_review_passed"
            current = f"revised/{aid}.png" if revised else old
            if revised:
                digest = copy_verified(source, out / current, item["sha256"])
                revised_count += 1
                badge = "Pilot-style revision"
            else:
                digest = item["original_sha256"]
                badge = "Original · style revision pending"
            receipts.append({"asset_id": aid, "display_path": current, "sha256": digest,
                             "original_path": old, "revised": revised})
            mini = "".join(f'<div><img src="{current}" width="{n}" height="{n}" loading="lazy" alt=""><span>{n} px</span></div>' for n in (32, 48, 64))
            compare = (f'<details><summary>Compare original pixel treatment</summary><a href="{old}"><img class="old-art" src="{old}" loading="lazy" alt="Original {name}, with pixelated edges"></a></details>' if revised else '<p class="pending">This earlier pixel treatment differs from the smoother pilot references above.</p>')
            cards.append(f'<article id="{aid}"><p class="slot">{SLOT_NAMES[item["slot"]]}</p><h3>{name}</h3><a class="art" href="{current}" aria-label="Open {name} at full size"><img src="{current}" loading="lazy" alt="{name}, empty equipment on a transparent background"></a><p class="badge">{badge}</p><div class="small-sizes" aria-label="{name} at small icon sizes">{mini}</div>{compare}</article>')
        parts.append(f'<section class="family" id="{fid}"><div class="family-heading"><h2>{html.escape(family["name"])}</h2><a href="#top">Back to sets</a></div><div class="cards">{"".join(cards)}</div></section>')
    pilot = json.loads((ROOT / "design/items/approved/equipment-pilot-v2/manifest.json").read_text())
    refs = []
    for item in pilot["assets"]:
        source = ROOT / "design/items/approved/equipment-pilot-v2" / item["source"]
        expected = item["source_sha256"]
        if item["asset_id"] == "road_amulet":
            compact = ROOT / "design/items/candidates/equipment-pilot-v2/road-amulet-compact"
            selected = json.loads((compact / "manifest.json").read_text())["assets"][0]
            source = compact / selected["source"]
            expected = selected["source_sha256"]
        filename = f'pilot/{item["asset_id"]}.png'
        digest = copy_verified(source, out / filename, expected)
        refs.append(f'<figure><a href="{filename}"><img src="{filename}" width="112" height="112" alt="Merged {html.escape(item["name"])} reference"></a><figcaption>{html.escape(item["name"])}</figcaption></figure>')
        receipts.append({"pilot_reference": item["asset_id"], "display_path": filename, "sha256": digest})
    nav = "".join(f'<a href="#{f["set_id"]}">{html.escape(f["name"])}</a>' for f in manifest["art_sets"])
    status = ("All 30 pieces have been revised against the merged pilot. The originals remain below each piece for comparison."
              if revised_count == 30 else f"{revised_count} of 30 style revisions ready. Remaining cards show their original artwork and are marked clearly.")
    css = """
    :root{color-scheme:dark;font-family:system-ui,-apple-system,sans-serif;color:#eee4cc;background:#15130f;line-height:1.55}
    *{box-sizing:border-box}html{scroll-behavior:smooth}body{margin:0}main{max-width:1180px;margin:auto;padding:24px}
    a{color:#e4c88b;text-underline-offset:4px}a:focus-visible,summary:focus-visible{outline:3px solid #e4c88b;outline-offset:5px}
    h1,h2,h3{font-family:Georgia,serif;font-weight:400;line-height:1.18}h1{font-size:clamp(2rem,5vw,3.2rem);margin:18px 0 12px}
    h2{font-size:2rem;margin:0}h3{font-size:1.5rem;margin:2px 0 12px}p{max-width:76ch}header>p{color:#c6bca7}
    .back{display:inline-flex;align-items:center;min-height:44px;font-size:1rem}.notice{border-left:3px solid #ac925b;padding:12px 16px;background:#242018;margin:22px 0}
    nav{display:flex;flex-wrap:wrap;gap:8px;margin:22px 0 30px}nav a{border:1px solid #675435;border-radius:6px;padding:10px 14px;text-decoration:none;min-height:44px}
    .pilot{padding:20px;background:#211d16;border:1px solid #594c35;border-radius:10px}.pilot h2{font-size:1.55rem}.pilot p{color:#c6bca7}
    .references{display:grid;grid-template-columns:repeat(6,minmax(0,1fr));gap:12px}.references figure{margin:0;text-align:center;min-width:0}
    .references img{max-width:100%;height:auto;object-fit:contain}.references figcaption{font-size:.875rem;line-height:1.4}
    .family{margin-top:42px;scroll-margin-top:18px}.family-heading{display:flex;align-items:baseline;justify-content:space-between;gap:18px;margin-bottom:18px}
    .family-heading a{min-height:44px;display:inline-flex;align-items:center;font-size:.875rem}.cards{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:18px}
    article{padding:18px;background:#221e17;border:1px solid #57482f;border-radius:10px;min-width:0;scroll-margin-top:18px}.slot{font-size:.875rem;color:#bfb49a;margin:0}
    .art{display:flex;align-items:center;justify-content:center;aspect-ratio:1;margin:8px 0;background:radial-gradient(ellipse,#332b1e 0,#19160f 72%);border-radius:6px}
    .art img{display:block;width:100%;height:100%;object-fit:contain}.badge{font-size:.875rem;color:#dfc188;margin:12px 0}.small-sizes{display:flex;justify-content:space-around;align-items:flex-end;gap:8px;padding:14px 4px;background:#19160f;border-radius:6px}
    .small-sizes>div{display:flex;flex-direction:column;align-items:center;gap:8px}.small-sizes img{object-fit:contain;flex:none}.small-sizes span{font-size:.875rem;color:#c6bca7}
    details{margin-top:14px;border-top:1px solid #57482f;padding-top:8px}summary{cursor:pointer;min-height:44px;padding:10px 0;font-size:.875rem}.old-art{width:100%;height:auto;display:block}
    .pending{font-size:.875rem;color:#d0b880}footer{border-top:1px solid #57482f;margin-top:42px;padding-top:20px;color:#c6bca7;font-size:.875rem}
    @media(max-width:900px){.cards{grid-template-columns:repeat(2,minmax(0,1fr))}.references{grid-template-columns:repeat(3,minmax(0,1fr))}}
    @media(max-width:600px){main{padding:16px}.cards{grid-template-columns:1fr}.art{max-height:310px;aspect-ratio:auto;height:290px}.family-heading{align-items:flex-start}.family-heading h2{font-size:1.8rem}.pilot{padding:14px}.references{gap:14px 6px}article{padding:16px}}
    @media(prefers-reduced-motion:reduce){html{scroll-behavior:auto}}
    """
    page = f'''<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Ironroad · Six armour outfits</title><meta name="description" content="Thirty Ironroad armour pieces compared with the current six pilot equipment designs."><style>{css}</style></head><body><main id="top"><header><a class="back" href="../">← Equipment gallery</a><h1>Six armour outfits</h1><p>30 pieces · head, torso, legs, hands and feet in every set</p><div class="notice"><p>{status}</p></div></header><nav aria-label="Choose an outfit">{nav}</nav><section class="pilot" id="pilot"><h2>The current pilot style</h2><p>These are the six merged designs, including the enlarged amulet: clear shapes, calmer surfaces and broad painted shading.</p><div class="references">{"".join(refs)}</div></section>{"".join(parts)}<footer><p>Artwork review only. These outfit revisions are not installed game items, assigned stats or wearable character models. Small previews show icon readability in this gallery; they are not native device captures.</p><p><a href="../#discovery-flow">View the six pilot items in the app</a></p></footer></main></body></html>'''
    (out / "index.html").write_text(page)
    (out / "asset-receipt.json").write_text(json.dumps({"revised_count": revised_count, "assets": receipts}, indent=2) + "\n")
    home = dist / "index.html"
    original = home.read_text()
    marker = '<a class="armoury-link" href="armoury/">Explore 30 armour pieces · six full outfits</a>'
    if marker not in original:
        link = '<div style="margin:18px 0;padding:16px 18px;background:#29251c;border-left:3px solid #c7a96b;font-size:1.125rem">' + marker + '</div>'
        index = original.index('<section')
        original = original[:index] + link + original[index:]
        home.write_text(original)
    print(f"Gallery ready: 30 pieces, {revised_count} revised, six merged pilot references; original image bytes preserved.")


if __name__ == "__main__":
    main()
