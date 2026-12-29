"""Draws the rusted stone a fading skill stands on: three tiles each of plain
rust, one crack and heavy cracks. The page Ollie approved on 27 December 2026
is `docs/superpowers/specs/2026-12-27-fading-redesign-design.md`.

    python3 tools/art/fading_stone.py    # rewrites the nine tiles in the app
"""
import json
import random
from pathlib import Path

from PIL import Image

CATALOGUE = Path(__file__).resolve().parents[2] / 'app/sources/Shared/SkillIcons.xcassets'


def save(image, name):
    folder = CATALOGUE / f'{name}.imageset'
    folder.mkdir(exist_ok=True)
    image.save(folder / f'{name}.png')
    contents = {'images': [{'filename': f'{name}.png', 'idiom': 'universal', 'scale': '1x'}],
                'info': {'author': 'xcode', 'version': 1}}
    (folder / 'Contents.json').write_text(json.dumps(contents, indent=2) + '\n')


def noise(R,w,h,step):
    g=Image.new('L',(w//step+3,h//step+3)); g.putdata([R.randrange(256) for _ in range(g.width*g.height)])
    return g.resize((g.width*step,g.height*step),Image.BICUBIC).crop((0,0,w,h)).load()
def tile(name,w,h,seed,cracks,base=(94,50,40)):
    R=random.Random(seed); im=Image.new('RGB',(w,h)); p=im.load(); a=noise(R,w,h,11); b=noise(R,w,h,4)
    for y in range(h):
        for x in range(w):
            d=round(((a[x,y]-128)*.16+(b[x,y]-128)*.09)/5)*5+R.choice([-3,0,0,0,3])
            p[x,y]=tuple(max(0,min(255,int(c+d*k))) for c,k in zip(base,(1.15,.8,.65)))
    for x in range(w): p[x,0]=(142,82,62);p[x,h-1]=(44,22,18)
    for y in range(h): p[0,y]=(128,72,55);p[w-1,y]=(50,26,21)
    D=(26,11,9); dark=set()
    def line(pts,thick):
        for (x0,y0),(x1,y1) in zip(pts,pts[1:]):
            n=max(abs(x1-x0),abs(y1-y0),1)
            for i in range(n+1):
                x=round(x0+(x1-x0)*i/n);y=round(y0+(y1-y0)*i/n); dark.add((x,y))
                if thick: dark.add((x+1,y) if abs(y1-y0)>abs(x1-x0) else (x,y+1))
    for t,pts in cracks: line(pts,t)
    for x,y in dark:
        if (x+1,y+1) not in dark and 0<=x+1<w and 0<=y+1<h: p[x+1,y+1]=(156,92,69)
    for x,y in dark:
        if 0<=x<w and 0<=y<h: p[x,y]=D
    save(im, name)

# Each crack: whether it is thick, then its corners.
ONE=[[(1,[(0,33),(5,31),(8,33),(12,29)]),(0,[(12,29),(16,30),(19,27)]),(0,[(8,33),(10,37)])],
     [(1,[(22,0),(20,4),(23,8),(20,12)]),(0,[(20,12),(21,16),(18,19)]),(0,[(23,8),(27,10)])],
     [(1,[(57,10),(52,12),(50,10),(46,14)]),(0,[(46,14),(41,13),(39,16)]),(0,[(50,10),(49,6)])]]
BIG=[[(1,[(0,34),(6,31),(9,34),(15,29),(19,31),(25,26)]),(0,[(25,26),(29,27),(33,23)]),(0,[(9,34),(12,40),(11,44)]),(1,[(34,0),(32,5),(35,9),(31,15)]),(0,[(31,15),(32,20),(29,23)]),(0,[(35,9),(40,11),(42,9)]),(0,[(57,35),(52,34),(48,37),(44,36)])],
     [(1,[(18,0),(20,6),(17,10),(21,17),(18,23)]),(0,[(18,23),(20,30),(17,36),(19,44)]),(0,[(21,17),(27,19),(30,17)]),(1,[(57,24),(51,26),(48,23),(43,27)]),(0,[(43,27),(38,26),(35,29)]),(0,[(48,23),(47,18)]),(0,[(0,16),(5,18),(9,16)])],
     [(1,[(24,44),(26,38),(23,33),(27,27)]),(0,[(27,27),(25,21),(28,15)]),(0,[(23,33),(17,31),(13,33)]),(1,[(0,12),(6,10),(10,13),(16,11)]),(0,[(16,11),(20,13)]),(1,[(57,7),(51,9),(47,6)]),(0,[(51,9),(50,14),(46,17)])]]

for i in range(3):
    tile(f'FadingStone0{i}', 57, 44, 10 + i, [])
    tile(f'FadingStone1{i}', 57, 44, 20 + i, ONE[i])
    tile(f'FadingStone2{i}', 57, 44, 30 + i, BIG[i])
