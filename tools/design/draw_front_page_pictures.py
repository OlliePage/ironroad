#!/usr/bin/env python3
"""Build the app's front portraits and the growth, mixed and gear plates.

Install the locked Node dependencies in tools/art/wardrobe first.
The separate outfit plate still needs numpy and Pillow.
"""
from pathlib import Path
import subprocess

import numpy as np
from PIL import Image, ImageDraw, ImageFont

R = Path(__file__).resolve().parents[2]
OUT = R / "docs/images/brochure"
FONT = R / "app/sources/Shared/Fonts/runescape_uf.ttf"
GOLD = (255, 233, 60)

subprocess.run(["node", "tools/art/wardrobe/front.cjs"], cwd=R, check=True)

def ground(w,h):
    y,x=np.mgrid[0:h,0:w]; d=np.sqrt(((x-w/2)/(w*.62))**2+((y-h*.55)/(h*.75))**2).clip(0,1)[...,None]
    return Image.fromarray((np.array([46,32,18])*(1-d)+np.array([17,13,10])*d).astype('uint8')).convert('RGBA')

def words(d,x,y,t,size,colour):
    f=ImageFont.truetype(str(FONT),size); d.text((x+3,y+3),t,font=f,fill=(0,0,0),anchor='mm'); d.text((x,y),t,font=f,fill=colour,anchor='mm')

# Four outfits for lifters, lightest to heaviest, as the app draws them.
ART=R/'app/sources/Shared/SkillAssets.xcassets/Items'
def art(n,s): return Image.open(ART/f'Item_{n}.imageset/Item_{n}@3x.png').convert('RGBA').resize((s,s),Image.LANCZOS)
SETS=[('Leather','leather_hood','leather_jerkin','leather_palm_guards','leather_leggings','wayfarer_boots'),
('Ironbound','ironbound_headguard','strongmans_harness','knurled_gauntlets','quilted_knee_wraps','wooden_heeled_boots'),
('Plate','plate_helm','plate_cuirass','plate_gauntlets','plate_greaves','plate_sabatons'),
('Blackiron','blackiron_helm','blackiron_cuirass','blackiron_gauntlets','blackiron_greaves','blackiron_sabatons')]
w,h=2000,900; page=ground(w,h); d=ImageDraw.Draw(page)
for x,(name,head_,chest,hands,legs_,feet) in zip((300,787,1273,1760),SETS):
    for n,s,dx,y in((head_,190,0,130),(chest,270,0,335),(hands,150,-160,470),(legs_,230,0,560),(feet,170,0,735)):
        page.alpha_composite(art(n,s),(x+dx-s//2,y-s//2))
    words(d,x,850,name,56,GOLD)
page.convert('RGB').save(OUT/'gear.jpg',quality=90)
