"""Puts the visitors' first pictures and their name ideas on one sheet.

    uv run --no-project --with pillow python design/concepts/random-events/2026-12-28-visitor-choices/sheet.py

Run from the repository's root. Needs Pillow. It is not part of the test gate.
"""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).parent
ROOT = HERE.parents[3]
FONT = str(ROOT / "Apps/Shared/Fonts/runescape_uf.ttf")
PAPER, INK, BRONZE, DARK, YELLOW = "#eadcb6", "#2a2118", "#8f6a35", "#171410", "#ffe53b"
# picture, today's name, what it asks, first idea with its reason, other ideas, reward picture, reward names
VISITORS = [
    ("drystone-waller", "Today: The Quarryman", "Strength. One heavy set, or a number of sets.",
     "The Drystone Waller", ["The Hewer", "Old Copestone"], "reward-ring", "Waller's Ring"),
    ("gatepost", "Today: The Ironbelly", "Core. A number of sets, or a long hold.",
     "The Gatepost", ["The Millstone", "The Stout Oak"], "reward-sash", "Gatepost Sash"),
    ("withy", "Today: The Willow", "Flexibility. Minutes in one outing. Comes later.",
     "The Withy", ["The Osier", "The Riverbend"], None, "Withy Wreath"),
    ("bellowsman", "Today: The Stoker", "Conditioning. Minutes in one outing. Comes later.",
     "The Bellowsman", ["The Kilnkeeper", "Old Clinker"], None, "Bellowsman's Gauntlets"),
    ("floating-llama", "The Floating Llama: the name stays", "Prayer. Minutes in one sitting. Comes later.",
     "The Floating Llama", [], None, "Llama Wool Scarf"),
]
WIDE, GAP, PIC, NOTE = 760, 36, 760, 560


def font(size):
    return ImageFont.truetype(FONT, size)


def card(row):
    name, today, asks, first, others, reward, reward_name = row
    out = Image.new("RGB", (WIDE, PIC + NOTE), PAPER)
    out.paste(Image.open(HERE / f"{name}.png").convert("RGB").resize((WIDE, PIC), Image.LANCZOS), (0, 0))
    d = ImageDraw.Draw(out)
    d.rectangle((0, PIC, WIDE, PIC + 5), fill=BRONZE)
    x, y = 32, PIC + 28
    d.text((x, y), today, font=font(32), fill="#6d5228")
    d.text((x, y + 40), asks, font=font(32), fill=INK)
    d.text((x, y + 92), first, font=font(64), fill=INK)
    for i, other in enumerate(others):
        d.text((x, y + 172 + i * 50), "or  " + other, font=font(48), fill=INK)
    top = PIC + NOTE - 216
    d.line((x, top, WIDE - x, top), fill=BRONZE, width=2)
    text_x = x
    if reward and (HERE / f"{reward}.png").exists():
        out.paste(Image.open(HERE / f"{reward}.png").convert("RGB").resize((176, 176), Image.LANCZOS), (x, top + 20))
        d.rectangle((x, top + 20, x + 176, top + 196), outline=BRONZE, width=3)
        text_x = x + 204
    d.text((text_x, top + 52), reward_name, font=font(48), fill=INK)
    d.text((text_x, top + 108), "A rare keepsake" if reward else "A rare keepsake, not drawn yet", font=font(32), fill="#6d5228")
    d.rectangle((0, 0, WIDE - 1, PIC + NOTE - 1), outline=BRONZE, width=5)
    return out


def sheet(name, visitors):
    """One card for each visitor whose picture exists: one that failed its checks is not kept here."""
    rows = [v for v in visitors if (HERE / f"{v[0]}.png").exists()]
    across = 2 if len(rows) in (2, 4) else min(len(rows), 3)
    down = -(-len(rows) // across)
    out = Image.new("RGB", (across * WIDE + (across + 1) * GAP, 150 + down * (PIC + NOTE + GAP)), DARK)
    ImageDraw.Draw(out).text((GAP, 40), "VISITORS: FIRST PICTURES AND NAME IDEAS", font=font(64), fill=YELLOW)
    for i, row in enumerate(rows):
        out.paste(card(row), (GAP + (i % across) * (WIDE + GAP), 150 + (i // across) * (PIC + NOTE + GAP)))
    out.save(HERE / name, optimize=True)
    print(name, out.size, [r[0] for r in rows])


sheet("sheet-tonight.png", VISITORS[:2])
sheet("sheet-all.png", VISITORS)
