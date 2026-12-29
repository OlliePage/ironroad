#!/usr/bin/env python3
"""Draw the front page's pictures of the character's growth and of the lifting outfits.

The bodies come from the approved ladder of 4 October 2026. Ollie approved its body and growth and
turned down its face (AD-046), so every head is a plain shadow. The two mixed bodies join the upper
half of one approved body to the legs of another, at the loincloth. The outfits are the app's own art.

    python3 tools/design/draw_front_page_pictures.py

Writes growth.jpg, mixed.jpg and gear.jpg to docs/images/brochure. Needs numpy and Pillow.
"""
from collections import deque
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFont
R=Path(__file__).resolve().parents[2]; OUT=R/'docs/images/brochure'
SRC=R/'design/concepts/character/2026-10-04-pixel-traveller/51-ladder-v3.png'
FONT=R/'app/sources/Shared/Fonts/runescape_uf.ttf'
CX=[159,428,687,949,1226,1509]; LEVEL=[1,20,40,60,80,99]
TOP,FOOT,WAIST=88,668,338
SHADOW=(66,50,37); GOLD=(255,233,60); PALE=(214,196,160)
a=np.array(Image.open(SRC).convert('RGB'))

def figures():
    dark=a.max(2)<34; H,W=dark.shape; bg=np.zeros((H,W),bool)
    q=deque((y,x) for y in range(H) for x in range(W) if (y in(0,H-1) or x in(0,W-1)) and dark[y,x])
    for p in q: bg[p]=True
    while q:
        y,x=q.popleft()
        for v,u in((y+1,x),(y-1,x),(y,x+1),(y,x-1)):
            if 0<=v<H and 0<=u<W and dark[v,u] and not bg[v,u]: bg[v,u]=True; q.append((v,u))
    return ~bg
fg=figures()
# The weediest body has nothing behind its head, so its outline serves for all six.
head=fg[TOP:TOP+100,CX[0]-45:CX[0]+45].copy()
yy,xx=np.mgrid[0:100,0:90]; head&=((xx-44)/39)**2+((yy-46)/49)**2<=1
for step in(1,1): head[:62,step:]|=head[:62,:-step]; head[:62,:-step]|=head[:62,step:]

def body(i):
    """Only what is joined to this figure's own chest, so nothing of its neighbours comes along."""
    mine=np.zeros_like(fg); q=deque([(250,CX[i]-12)]); mine[q[0]]=True
    while q:
        y,x=q.popleft()
        for v in(y-1,y,y+1):
            for u in(x-1,x,x+1):
                if 0<=v<fg.shape[0] and 0<=u<fg.shape[1] and fg[v,u] and not mine[v,u]: mine[v,u]=True; q.append((v,u))
    return mine
bodies=[body(i) for i in range(6)]

def plates(i):
    """The weights on the barbell, which dark bands part from the hand that holds it."""
    x=CX[i]-[115,124,121,128,134,144][i]; box=np.zeros_like(fg); box[440:596,max(0,x-38):x+42]=True
    part=box&fg
    for j,b in enumerate(bodies):
        if j!=i: part&=~b
    wide=part.copy()
    for _ in range(4): wide|=np.roll(wide,1,0)|np.roll(wide,-1,0)|np.roll(wide,1,1)|np.roll(wide,-1,1)
    for _ in range(4): wide&=np.roll(wide,1,0)&np.roll(wide,-1,0)&np.roll(wide,1,1)&np.roll(wide,-1,1)
    others=np.any([b for j,b in enumerate(bodies) if j!=i],axis=0)
    return (part|wide)&~others

def cut(i,part='all',cloth='lower'):
    """One figure, 380 wide, its middle at 190, with the head in shadow."""
    x0=CX[i]-190; rgba=np.zeros((FOOT-TOP,380,4),'uint8'); mine=bodies[i]|plates(i)
    for y in range(TOP,FOOT):
        for x in range(max(x0,0),min(x0+380,fg.shape[1])):
            if mine[y,x]: rgba[y-TOP,x-x0]=(*a[y,x],255)
    h=np.zeros((FOOT-TOP,380),bool); h[:100,145:235]=head
    skin=rgba[...,3]>0
    rgba[h]=(*SHADOW,255); skin=rgba[...,3]>0
    if part!='all':
        l,r={1:(-56,64),4:(-72,77),5:(-84,86),0:(-54,56)}[i]
        legs=np.zeros(skin.shape,bool)
        legs[WAIST-TOP:,190+l:190+r]=True; legs[460-TOP:,190-86:190+130]=True; legs[600-TOP:,:]=True
        red,green=rgba[...,0].astype(int),rgba[...,1].astype(int)
        linen=skin&(green>red*.72); linen[:WAIST-TOP-8]=False; linen[450-TOP:]=False; linen[:,:190+l]=False; linen[:,190+r:]=False
        for row in linen:
            xs=np.where(row)[0]
            for p,n in zip(xs,xs[1:]):
                if n-p<=16: row[p:n]=True
        legs=legs|linen if cloth=="lower" or part=='lower' else legs&~linen
        rgba[...,3]=np.where(legs==(part=='lower'),rgba[...,3],0)
    return Image.fromarray(rgba)

def mixed(up,low):
    cloth='upper' if up>low else 'lower'
    im=cut(low,'lower',cloth); im.alpha_composite(cut(up,'upper',cloth)); return im

def ground(w,h):
    y,x=np.mgrid[0:h,0:w]; d=np.sqrt(((x-w/2)/(w*.62))**2+((y-h*.55)/(h*.75))**2).clip(0,1)[...,None]
    return Image.fromarray((np.array([46,32,18])*(1-d)+np.array([17,13,10])*d).astype('uint8')).convert('RGBA')

def words(d,x,y,t,size,colour):
    f=ImageFont.truetype(str(FONT),size); d.text((x+3,y+3),t,font=f,fill=(0,0,0),anchor='mm'); d.text((x,y),t,font=f,fill=colour,anchor='mm')

def grow(im,k): return im.resize((im.width*3,im.height*3),0).resize((round(im.width*k),round(im.height*k)),Image.LANCZOS)

k=1.18; w,h=2000,860; page=ground(w,h); d=ImageDraw.Draw(page)
xs=[185,492,802,1118,1446,1780]
for i,x in enumerate(xs):
    f=grow(cut(i),k); page.alpha_composite(f,(max(0,round(x-190*k)),50),(max(0,-round(x-190*k)),0))
    words(d,x,792,f'Level {LEVEL[i]}',56,GOLD)
page.convert('RGB').save(OUT/'growth.jpg',quality=90)

k=1.18; w,h=1400,900; page=ground(w,h); d=ImageDraw.Draw(page)
for x,(up,low),(t1,t2) in ((400,(4,1),('Upper body 80','Legs 20')),(1000,(1,4),('Upper body 20','Legs 80'))):
    page.alpha_composite(grow(mixed(up,low),k),(round(x-190*k),40))
    words(d,x,775,t1,52,GOLD if up==4 else PALE); words(d,x,832,t2,52,GOLD if low==4 else PALE)
page.convert('RGB').save(OUT/'mixed.jpg',quality=90)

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
