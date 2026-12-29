"""Draws the bestiary's and the dropped pile's boards from the app's own font, colours, sizes and pictures.

  python3 design/concepts/bestiary/build.py <an empty folder to work in>

Each board is written here as a .dc.html, with its picture beside it. Quick Look draws them: it is WebKit, the only one
that reads the game's font as it is, and the font may not be edited. It draws 1024 points square, so no board is taller."""
import base64, re, subprocess, sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
WORK = Path(sys.argv[1]).resolve()

swift = (ROOT / 'Apps/iOS/Fight/FightPixelArt.swift').read_text()
ROWS = re.findall(r'"([.s]{16})"', swift[swift.index('static let enemySilhouette'):])[:24]
species = (ROOT / 'Sources/IronroadCore/SpeciesRegistry.swift').read_text()
NAMES = dict(re.findall(r'id: "([a-z_]+)", name: "([^"]+)"', species))

def place(word):  # FNV1a64, the book's own order
    h = 0xcbf29ce484222325
    for b in word.encode(): h = ((h ^ b) * 0x100000001b3) & (2**64 - 1)
    return h
BOOK = sorted(NAMES, key=place)

# PixelIcon's skin without its colour, multiplied by IronroadStyle.muted (met) or by black.
def creature(height, met=True):
    fill, dim = ('#8a8268', 1) if met else ('#000', .55)
    cells = ''.join(f'<rect x="{x}" y="{y}" width="1" height="1"/>' for y, r in enumerate(ROWS) for x, c in enumerate(r) if c == 's')
    return f'<svg height="{height}" viewBox="0 0 16 24" shape-rendering="crispEdges" fill="{fill}" opacity="{dim}">{cells}</svg>'

def inside(path, kind): return f'data:{kind};base64,' + base64.b64encode(path.read_bytes()).decode()

BOX = ('<svg width="{0}" height="{0}" viewBox="0 0 20 20" fill="#8B6A35"><path d="M3 5l6-3h2l6 3-7 3.4z"/>'
       '<path d="M2.400 6.400l7 3.400v8.200l-7-3.200z"/><path d="M17.600 6.400l-7 3.400v8.200l7-3.200z"/></svg>')
def item(name, size, seen=True):
    folder = ROOT / f'Apps/Shared/SkillAssets.xcassets/Items/Item_{name}.imageset'
    dim = '' if seen else 'filter:brightness(0);opacity:.55;'
    if not folder.exists(): return f'<span style="display:grid;place-items:center;width:{size}px;height:{size}px;{dim}">{BOX.format(size - 8)}</span>'
    picture = next(p for p in folder.iterdir() if p.suffix == '.png')
    small = WORK / f'{name}.png'
    if not small.exists(): subprocess.run(['sips', '-Z', '136', picture, '--out', small], stdout=subprocess.DEVNULL)
    return f'<img src="{inside(small, "image/png")}" style="width:{size}px;height:{size}px;object-fit:contain;{dim}">'

CSS = '''@font-face{font-family:RS;src:url(FONT)}
*{box-sizing:border-box;margin:0;padding:0}
.r{font:15px/1.15 RS;color:#F2E6C9;-webkit-font-smoothing:none;background:#141109 linear-gradient(#182019cc,#182019cc);position:relative;overflow:hidden}
.y{color:#FFE93F}.m{color:#A89E7E}.g{color:#F2C94C}.c{text-align:center}
.f{display:flex;align-items:center}.col{display:flex;flex-direction:column}
.cell{background:#292e254d;border:1px solid #A89E7E80;border-radius:6px;padding:12px}
.bar{height:4px;border-radius:2px;background:#ffffff22;overflow:hidden}.bar i{display:block;height:4px;background:#F2C94C}
.grid{display:grid;gap:8px}
.slot{border:1px solid #6D654E;border-radius:6px;background:#33291c99;padding:6px;text-align:center}
.slot.met{border:1.5px solid #F2C94C;background:#33291cf2}
.art{height:72px;border-radius:4px;background:#0a0906b3;display:grid;place-items:center}
.name{height:32px;font-size:14px;display:grid;place-items:center;margin-top:3px}
.facts{display:flex;gap:8px;background:#0a090680;border-radius:6px;padding:8px 0;text-align:center}.facts>div{flex:1}
.facts b{font-weight:400;font-size:20px;color:#FFE93F;display:block}.facts span{font-size:13px;color:#A89E7E}
.stone{background:#33291C;border:1px solid #171109;border-radius:6px;box-shadow:inset 0 1px 0 #ffffff1a}
.btn{flex:1;height:44px;display:grid;place-items:center;background:#3B3A31;border:1px solid #6D654E;clip-path:polygon(7px 0,calc(100% - 7px) 0,100% 7px,100% calc(100% - 7px),calc(100% - 7px) 100%,7px 100%,0 calc(100% - 7px),0 7px)}'''

# HouseComma.rows: the face's own comma reads as a full stop.
COMMA = ('<svg viewBox="0 0 3 4" fill="currentColor" shape-rendering="crispEdges" style="width:.1875em;height:.25em;vertical-align:-.125em">'
         '<path d="M0 0h2v2H0zM1 2h1v1H1zM0 3h1v1H0z"/></svg>')
def commas(page): return re.sub(r'(?<=>)[^<]+', lambda words: words[0].replace(',', COMMA), page)

MET = {'moor_bandit', 'bog_zombie', 'iron_golem', 'anvil'}
PASSED = {'quarry_ghoul': 'Walked past 2'}  # seen on the road and never fought
def slots(columns, high=60):
    return f'<div class="grid" style="grid-template-columns:repeat({columns},1fr)">' + ''.join(
        f'<div class="slot{" met" if s in MET else ""}"><div class="art">{creature(high, s in MET)}</div>'
        f'<div class="name {"y" if s in MET else "m"}">{NAMES[s] if s in MET else PASSED.get(s, "??")}</div></div>' for s in BOOK) + '</div>'
def lands():
    return ('<div class="col" style="gap:8px"><div class="y" style="font-size:17px">Lands you have walked</div>'
            '<div class="col" style="gap:2px"><div style="font-size:16px">Lowland moor</div>'
            '<div class="m">Follows no skill. It is there for everyone.</div></div></div>')
def facts(*rows): return '<div class="facts">' + ''.join(f'<div><b>{v}</b><span>{k}</span></div>' for k, v in rows) + '</div>'
def detail():
    def move(name, warning, hit):
        return (f'<div class="col" style="gap:3px"><div style="font-size:16px">{name}</div><div class="f" style="gap:6px;align-items:baseline">'
                f'<span class="m" style="font-size:14px">Warning</span><span>{warning}</span></div><div class="m" style="font-size:14px">{hit}</div></div>')
    def drop(name, title, many, rate, seen):
        return (f'<div class="f" style="gap:10px;font-size:16px">{item(name, 34, seen)}<span class="{"y" if seen else ""}">{title}</span><span style="flex:1"></span>'
                f'<span class="m" style="font-size:15px">{many}</span><span style="font-size:15px;min-width:40px;text-align:right">{rate}</span></div>')
    after = ' Before your defence and Block.'
    return ('<div class="col" style="gap:14px">' f'<div class="c">{creature(112)}</div>'
            '<div class="col c" style="gap:4px"><div style="font-size:16px">Golem • Tier 3</div>'
            '<div class="m" style="font-size:14px">HITS LAND SOFTLY • WEAK: FIRE • RESISTS: SLASH, PIERCE</div></div>'.replace('HITS LAND SOFTLY', 'HARD TO HURT')
            + facts(('Hit points', 120), ('Accuracy', 20), ('Defence', 40))
            + f'<div class="c">Max Hit 39 with a critical, 26 without.{after}</div>'
            + facts(('Won', 6), ('Lost', 2), ('Fled', 1), ('Walked past', 3))
            + '<div class="col" style="gap:10px"><div class="y" style="font-size:18px">Moves</div>'
            + move('Pound', 'None', 'Max Hit 27 with a critical, 18 without.' + after)
            + move('Quake', 'The golem winds up.', 'Max Hit 39 with a critical, 26 without.' + after) + '</div>'
            + '<div class="col" style="gap:8px"><div class="y" style="font-size:18px">Drops</div>'
            + drop('pie', 'Pie', 1, '30%', True) + drop('ash_king_brand', 'Ash King Brand', 1, '2%', False)
            + drop('plate_helm', 'Plate Helm', 1, '2.5%', True) + drop('strength_draught', 'Strength Draught', 1, '10%', False) + '</div></div>')
def head(size, text): return f'<div class="f" style="gap:10px"><span style="width:{size}px;display:grid;place-items:center">{creature(size)}</span><span class="y" style="font-size:17px">BESTIARY</span>{text}</div>'

def bestiary():
    return ('<div style="padding:16px"><div class="cell col" style="gap:14px">' + head(30, '')
            + f'<div class="col c" style="gap:5px"><div class="y" style="font-size:18px">{len(MET)} / {len(BOOK)} MET</div><div class="bar"><i style="width:{100 * len(MET) / len(BOOK)}%"></i></div></div>'
            + slots(3) + lands() + '</div></div>')
def opened():
    return '<div style="padding:16px"><div class="f" style="height:44px;font-size:18px;color:#F2E6C9">‹ Back</div><div class="y" style="font-size:20px;padding:0 0 14px 12px">Iron Golem</div>' + detail() + '</div>'
def pile():
    def row(name, title, many): return f'<div class="f" style="gap:10px">{item(name, 32)}<span>{title}</span><span style="flex:1"></span><span class="g">×{many}</span></div>'
    def card(line, buttons):
        return ('<div class="stone col c" style="width:320px;margin:0 auto;padding:14px;gap:10px;box-shadow:0 8px 14px #000a"><div class="g" style="font-size:22px">What you dropped</div>'
                f'<div style="font-size:14px">{line}</div><div class="col" style="gap:6px">' + row('plate_helm', 'Plate Helm', 1) + row('wooden_heeled_boots', 'Wooden-Heeled Boots', 1)
                + '</div><div class="m" style="font-size:14px">The road takes Plate Helm in 3 days.</div><div style="font-size:14px;color:#FF6B5B">Fall again before you pick it up and all of it is gone for good.</div><div class="f" style="gap:8px">' + buttons + '</div></div>')
    plate = ('<div class="f stone" style="width:max-content;margin:0 auto;padding:0 12px;height:48px;gap:10px">' + item('plate_helm', 32)
             + '<div class="col" style="gap:2px"><span class="g" style="font-size:16px">What you dropped</span><span style="font-size:14px">The Cache · 2 legs on</span></div></div>')
    label = lambda t: f'<div class="m c" style="font:13px -apple-system">{t}</div>'
    return ('<div class="col" style="gap:14px;padding:18px 16px">' + label('Over the road, while it is still ahead') + plate + label('Tapped from there')
            + card('It lies at The Cache, 2 legs on. Walk there to pick it up.', '<div class="btn">CLOSE</div>') + label('Come to on a walk')
            + card('It lies here, where you fell.', '<div class="btn">LEAVE IT</div><div class="btn g" style="background:#4A3019;border-color:#F2C94C">PICK UP</div>') + '</div>')
def pad():
    return ('<div class="f" style="align-items:flex-start;gap:18px;padding:18px"><div class="stone col" style="width:420px;padding:14px 12px 12px;gap:14px">'
            + head(28, f'<span style="flex:1"></span><span class="y" style="font-size:17px">{len(MET)} / {len(BOOK)} MET</span>')
            + f'<div class="bar"><i style="width:{100 * len(MET) / len(BOOK)}%"></i></div>' + slots(3, 62) + lands() + '</div>'
            '<div class="col" style="width:258px;background:#24291f;border:1.5px solid #C4AD69;border-radius:10px;padding:10px 16px 22px;gap:18px;box-shadow:0 8px 14px #000a">'
            '<div class="y f" style="font-size:19px;height:44px;justify-content:center">Iron Golem</div>' + detail() + '</div></div>')

BOARDS = {'Bestiary': (402, 1020, bestiary), 'Creature': (402, 900, opened), 'Pile': (402, 800, pile), 'PadBestiary': (734, 1010, pad)}
if __name__ == '__main__':
    WORK.mkdir(parents=True, exist_ok=True)
    css = CSS.replace('FONT', inside(ROOT / 'Apps/Shared/Fonts/runescape_uf.ttf', 'font/ttf'))
    for name, (width, height, draw) in BOARDS.items():
        page = f'<!DOCTYPE html>\n<html><head><meta charset="utf-8"><style>{css}</style></head><body style="margin:0">\n<div class="r" style="width:{width}px;height:{height}px">{commas(draw())}</div>\n</body></html>\n'
        (HERE / f'{name}.dc.html').write_text(page)
        subprocess.run(['qlmanage', '-t', '-s', '2048', '-o', WORK, HERE / f'{name}.dc.html'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=90)
        subprocess.run(['sips', '-c', str(2 * height), str(2 * width), '--cropOffset', '1', '0', '-s', 'format', 'jpeg', '-s', 'formatOptions', '88',
                        WORK / f'{name}.dc.html.png', '--out', HERE / f'{name}.jpg'], stdout=subprocess.DEVNULL)
        print(name, (HERE / f'{name}.jpg').stat().st_size)
