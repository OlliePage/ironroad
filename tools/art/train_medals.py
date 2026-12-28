"""Draws the gold, silver and bronze medals: a numbered coin, alone and on the rosette's blue ribbon.

    python3 tools/art/train_medals.py design/concepts/train/art

Needs Pillow. It is not part of the test gate.
"""
from PIL import Image
import math, sys
H=sys.argv[1]
PAL={1:dict(o='#3a2208',d='#9a6212',m='#d99a1e',l='#f7c93c',h='#fff0a0',n='#5a3408'),
     2:dict(o='#20262e',d='#68747f',m='#9fabb6',l='#d2dbe2',h='#ffffff',n='#2f3943'),
     3:dict(o='#30140a',d='#7a3c1c',m='#b0632f',l='#d98a4c',h='#ffc792',n='#4a1f0c')}
NUM={1:["..#..",".##..","..#..","..#..","..#..","..#..",".###."],
     2:[".###.","#...#","....#","..##.",".#...","#....","#####"],
     3:[".###.","#...#","....#","..##.","....#","#...#",".###."]}
def rgb(h): return tuple(int(h[i:i+2],16) for i in (1,3,5))+(255,)
def coin(k):
    p={a:rgb(b) for a,b in PAL[k].items()}
    N=17; c=(N-1)/2; im=Image.new('RGBA',(N,N))
    for y in range(N):
        for x in range(N):
            dx,dy=x-c,y-c; r=math.hypot(dx,dy); t=(-dx-dy)/(r+1e-6)/math.sqrt(2)
            if r>8.6: continue
            if r>7.5: q='o'
            elif r>6.2: q='h' if t>.75 else 'l' if t>.1 else 'm' if t>-.6 else 'd'
            elif r>5.5: q='d' if t>-.2 else 'l'
            else: q='l' if dx+dy<-3 else 'm'
            im.putpixel((x,y),p[q])
    for j,row in enumerate(NUM[k]):
        for i,ch in enumerate(row):
            if ch=='#': im.putpixel((6+i,5+j),p['n'])
    return im
def medal(k):
    im=Image.new('RGBA',(23,29)); O=rgb('#0d1530'); B=rgb('#2a56a8'); L=rgb('#4d7fd6'); D=rgb('#1b3a78'); Y=rgb('#f2c23c')
    # two straps falling in to the coin
    for y in range(0,14):
        s=y*0.42
        for side in (0,1):
            x0=2+s if side==0 else 20-s
            x0=round(x0)
            seq=[O,Y,L,B,D,O] if side==0 else [O,Y,B,B,D,O]
            for i,q in enumerate(seq):
                x=x0+i-1 if side==0 else x0-i+1
                if 0<=x<23: im.putpixel((x,y),q)
    for x in range(1,22):
        px=im.getpixel((x,0))
        if px[3]: im.putpixel((x,0),O)
    # ring
    p={a:rgb(b) for a,b in PAL[k].items()}
    for x in range(8,15): im.putpixel((x,11),p['o'])
    for x in range(9,14): im.putpixel((x,12),p['l'])
    c=coin(k); im.alpha_composite(c,(3,12)); return im
for k,n in ((1,'gold'),(2,'silver'),(3,'bronze')):
    coin(k).save(f'{H}/coin-{n}.png'); medal(k).save(f'{H}/medal-{n}.png')
