"""Redraws the registration overlays from the repository root: python3 design/reviews/2026-09-28-loot-casket/registration_overlay.py"""
from PIL import Image, ImageDraw, ImageFont, ImageFilter
import numpy as np
A='Apps/iOS/RoadwardenAssets.xcassets/'
P='design/items/approved/loot-casket-v1/masters/'
OUT='design/reviews/2026-09-28-loot-casket/'
def I(p): return Image.open(p).convert('RGBA')
C=I(A+'RoadwardenCasketClosed.imageset/RoadwardenCasketClosed.png')
O=I(A+'RoadwardenCasketOpen.imageset/RoadwardenCasketOpen.png')
B=I(A+'RoadwardenCasketBase.imageset/RoadwardenCasketBase.png')
Ld=I(A+'RoadwardenCasketLid.imageset/RoadwardenCasketLid.png')
OL=I(P+'RoadwardenCasketOpenLit.png'); BL=I(P+'RoadwardenCasketBaseLit.png')
N=1254
lid_shift=Image.new('RGBA',(N,N)); lid_shift.alpha_composite(Ld,(0,-163))
icon=Image.new('RGBA',(N,N)); icon.alpha_composite(B); icon.alpha_composite(lid_shift)
def outline(im,colour,t=128,w=5):
    a=np.array(im)[:,:,3]>=t
    m=Image.fromarray((a*255).astype('uint8'))
    edge=np.array(m.filter(ImageFilter.MaxFilter(w)))>0
    inner=np.array(m.filter(ImageFilter.MinFilter(w)))>0
    e=edge&~inner
    o=np.zeros((N,N,4),'uint8'); o[e]=colour
    return Image.fromarray(o)
def panel(base,overs,title,extra=None,dim=0.55):
    bg=Image.new('RGBA',(N,N),(22,20,18,255))
    b=base.copy(); arr=np.array(b).astype(float); arr[:,:,3]*=dim; b=Image.fromarray(arr.astype('uint8'))
    bg.alpha_composite(b)
    for im,col in overs: bg.alpha_composite(outline(im,col))
    d=ImageDraw.Draw(bg)
    if extra: extra(d)
    return bg,title
def seam(d):
    d.line([(0,0.335*N),(N,0.535*N)],fill=(255,80,200,255),width=4)
    x,y=0.58*N,0.45*N; d.ellipse([x-14,y-14,x+14,y+14],outline=(255,80,200,255),width=5)
panels=[
 panel(OL,[(O,(0,230,255,255))],'1 Old Open outline (cyan) on OpenLit; hinge seam + lid pivot (pink)',seam),
 panel(OL,[(C,(255,210,0,255))],'2 Old Closed outline (yellow) on OpenLit'),
 panel(BL,[(icon,(255,90,60,255)),(B,(120,255,120,255))],'3 Old icon Base+Lid@-163px (red), old Base (green) on BaseLit'),
 panel(BL,[(C,(255,210,0,255))],'4 Old Closed outline (yellow) on BaseLit'),
]
S=760; board=Image.new('RGBA',(2*S,2*(S+40)),(12,11,10,255)); d=ImageDraw.Draw(board)
try: font=ImageFont.truetype('/System/Library/Fonts/Supplemental/Arial.ttf',19)
except Exception: font=ImageFont.load_default()
for i,(im,t) in enumerate(panels):
    x=(i%2)*S; y=(i//2)*(S+40)
    d.text((x+10,y+10),t,fill=(240,235,220,255),font=font)
    board.alpha_composite(im.resize((S,S),Image.LANCZOS),(x,y+40))
board.convert('RGB').save(OUT+'registration-overlay.png',optimize=True)
# hardware zoom: hasp + front-left corner, old Closed vs OpenLit at 50/50
crop=(300,560,960,1220)
z=Image.blend(C.crop(crop).convert('RGB'),OL.crop(crop).convert('RGB'),0.5)
z2=Image.blend(icon.crop(crop).convert('RGB'),BL.crop(crop).convert('RGB'),0.5)
zb=Image.new('RGB',(1320+10,700),(12,11,10)); dz=ImageDraw.Draw(zb)
zb.paste(z,(0,40)); zb.paste(z2,(670,40))
dz.text((10,10),'50/50 blend: old Closed + OpenLit (front hardware)',fill=(240,235,220),font=font)
dz.text((680,10),'50/50 blend: old icon Base+Lid + BaseLit',fill=(240,235,220),font=font)
zb.save(OUT+'registration-hardware-blend.png',optimize=True)
print('ok')
