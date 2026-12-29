"""Draws the player's own body for the training screens: run, ride, row, stand and sit.

Each of the eleven lifting skills sizes its own muscle, in 20 stages, so a big chest on thin legs looks
like one. Gear is drawn over the muscles and grows with them. Every length is in the art's own pixels.
This is the pattern for the app's drawing code (docs/superpowers/specs/2026-12-29-own-body-design.md).

    python3 tools/art/train_body.py <folder>    # the comparison sheets; needs Pillow and NumPy
"""
from pathlib import Path
import sys
from math import cos, sin, radians, hypot
import numpy as np
from PIL import Image,ImageDraw
R=str(Path(__file__).resolve().parents[2]/'app/sources')+'/'
SKILLS='chest back shoulders biceps triceps forearms quads hamstrings glutes calves core'.split()
LINE=(52,24,10)
SKIN=[(150,84,40),(196,122,60),(229,154,78),(245,178,98),(255,204,134)]
LINEN=[(110,92,66),(150,128,94),(186,164,126),(212,192,154),(228,212,178)]
def lerp(a,b,t): return a+(b-a)*t
class Body:
    def __init__(s,**lv):
        base=lv.pop('all',1)
        for k in SKILLS:
            l=lv.get(k,base); st=min(19,int((l-1)/98*20)); setattr(s,k,st/19)
def grow(lo,hi,t): return lo+(hi-lo)*t**1.15
def pol(p,ang,l):  # ang from straight down, forward (right) positive
    return (p[0]+l*sin(radians(ang)),p[1]+l*cos(radians(ang)))
def along(a,b,t,off=0):
    dx,dy=b[0]-a[0],b[1]-a[1]; n=hypot(dx,dy) or 1
    # off>0 = to the front of a limb hanging down (its right)
    return (a[0]+dx*t+dy/n*off, a[1]+dy*t-dx/n*off)
class Canvas:
    F=6
    def __init__(s,w,h,k=1.0):
        s.w,s.h,s.k=w,h,k; F=s.F
        s.yy,s.xx=np.mgrid[0:h*F,0:w*F]; s.xx=(s.xx+.5)/F/k; s.yy=(s.yy+.5)/F/k
        s.rgb=np.zeros((h,w,3)); s.a=np.zeros((h,w),bool)
    def part(s,masses,ramp,line=True,edge=None,clip=None,dark=0.0):
        """masses: (a,b,ra,rb[,z]) tapered capsules joined into one lit surface."""
        H=np.full(s.xx.shape,-1.0)
        for m in masses:
            a,b,ra,rb=m[:4]; z=m[4] if len(m)>4 else 0
            dx,dy=b[0]-a[0],b[1]-a[1]; L=dx*dx+dy*dy
            t=np.clip(((s.xx-a[0])*dx+(s.yy-a[1])*dy)/L,0,1) if L>1e-9 else 0*s.xx
            r=ra+(rb-ra)*t; d2=(s.xx-a[0]-dx*t)**2+(s.yy-a[1]-dy*t)**2
            h=np.where(d2<r*r,np.sqrt(np.maximum(r*r-d2,0))+z,-1.0); H=np.maximum(H,h)
        if clip:
            (px,py),(qx,qy)=clip; H=np.where((s.xx-px)*(qx-px)+(s.yy-py)*(qy-py)>=0,H,-1.0)
        m=H>-1
        gy,gx=np.gradient(np.where(m,H,0),1/s.F/s.k); n=np.sqrt(gx*gx+gy*gy+1)
        lit=((-gx)*.42+(-gy)*(-.62)+.66)/n   # light from the front and above
        F=s.F; mm=m.reshape(s.h,F,s.w,F).mean((1,3)); l=np.where(m,lit,0).reshape(s.h,F,s.w,F).sum((1,3))/np.maximum(m.reshape(s.h,F,s.w,F).sum((1,3)),1)
        keep=mm>=.5; tone=np.digitize(l-dark,[-.02,.33,.62,.9]); col=np.array(ramp,float)[tone]
        if line:
            ring=np.zeros_like(keep)
            ring[1:]|=keep[:-1]; ring[:-1]|=keep[1:]; ring[:,1:]|=keep[:,:-1]; ring[:,:-1]|=keep[:,1:]
            ring&=~keep; on=ring&s.a
            c=np.array(edge or ramp[0],float)*.82; s.rgb[on]=c
        s.rgb[keep]=col[keep]; s.a|=keep; return keep
    def image(s):
        ring=np.zeros_like(s.a); a=s.a
        ring[1:]|=a[:-1]; ring[:-1]|=a[1:]; ring[:,1:]|=a[:,:-1]; ring[:,:-1]|=a[:,1:]; ring&=~a
        out=np.zeros((s.h,s.w,4),'uint8'); out[a,:3]=s.rgb[a]; out[a,3]=255; out[ring]=(*LINE,255); return Image.fromarray(out)

THIGH,SHIN,UPPER,FORE=12.4,11.6,8.6,7.8
SHIRT=[(40,24,14),(88,52,28),(122,74,42),(150,96,58),(180,122,78)]
IRONB=[(34,22,16),(78,46,30),(108,66,42),(134,86,56),(168,116,80)]
CANVAS=[(84,74,58),(122,110,88),(156,143,118),(184,171,144),(206,194,168)]
STEEL=[(36,40,48),(74,80,90),(112,118,128),(154,160,168),(212,216,220)]
BLACK=[(18,22,30),(38,46,60),(60,70,88),(88,100,120),(140,152,170)]
GOLD=(196,148,70); RED=(140,44,40)
OUTFITS={'leather':dict(head=SHIRT,body=SHIRT,hands=SHIRT,legs=SHIRT,feet=IRONB),
 'ironbound':dict(head=IRONB,body='harness',hands=IRONB,legs=CANVAS,feet=IRONB),
 'plate':dict(head=STEEL,body=STEEL,hands=STEEL,legs=STEEL,feet=STEEL),
 'blackiron':dict(head=BLACK,body=BLACK,hands=BLACK,legs=BLACK,feet=BLACK)}
def trim(c,keep,masses,colour):
    """A thin band of colour, only where the part it belongs to is."""
    before=c.a.copy(); rgb=c.rgb.copy(); k=c.part(masses,[colour]*5,line=False); c.rgb=np.where((k&keep)[...,None],np.array(colour,float),rgb); c.a=before
def arm(c,b,sh,up,el,far,g):
    e=pol(sh,up,UPPER); h=pol(e,up+el,FORE); d=.10 if far else 0
    sd,bi,tr,fo=b.shoulders,b.biceps,b.triceps,b.forearms
    c.part([(e,h,grow(1.25,1.9,fo),grow(.9,1.25,fo)),(along(e,h,.16,-.1),along(e,h,.55,-.1),grow(1.2,3.2,fo),grow(1.0,2.3,fo)),(h,pol(h,up+el,1.2),1.55,1.45)],SKIN,dark=d)
    if g.get('hands'):
        heavy=g['hands'] in(STEEL,BLACK); t=.3 if heavy else .62
        w=grow(1.2,2.9,fo)*(1.08 if heavy else .8)
        k=c.part([(along(e,h,t),along(e,h,.8),w,grow(1.25,1.8,fo)),(along(e,h,.8),pol(h,up+el,1.2),grow(1.25,1.8,fo),1.75)],g['hands'],dark=d)
        if g['hands'] is BLACK: trim(c,k,[(along(e,h,t,3),along(e,h,t,-3),.45,.45)],GOLD)
    c.part([(sh,e,grow(1.2,1.8,(bi+tr)/2),grow(1.15,1.7,(bi+tr)/2)),
            (along(sh,e,.42,grow(.35,1.7,bi)),along(sh,e,.72,grow(.3,1.4,bi)),grow(1.0,2.75,bi),grow(.95,2.2,bi)),
            (along(sh,e,.32,-grow(.35,1.9,tr)),along(sh,e,.66,-grow(.3,1.3,tr)),grow(1.05,2.9,tr),grow(.9,2.0,tr))],SKIN,dark=d)
    if g.get('body') is BLACK:
        k=c.part([(along(sh,e,-.05),along(sh,e,.34),grow(2.3,4.4,sd),grow(2.0,3.6,sd))],BLACK,dark=d)
        trim(c,k,[(along(sh,e,.62,5),along(sh,e,.62,-5),.55,.55)],GOLD)
    else: c.part([(along(sh,e,-.02),along(sh,e,.2),grow(1.6,4.0,sd),grow(1.2,2.8,sd))],SKIN,line=sd>.3,dark=d,edge=SKIN[1])
def leg(c,b,hip,th,kn,tilt,far,g):
    k=pol(hip,th,THIGH); an=pol(k,th-kn,SHIN); d=.10 if far else 0
    q,ha,ca=b.quads,b.hamstrings,b.calves; L=g.get('legs'); plate=L in(STEEL,BLACK); low=L if L and not L is SHIRT else SKIN
    c.part([(k,an,grow(1.5,1.9,ca),grow(1.05,1.3,ca)),(along(k,an,.27,-grow(.3,1.7,ca)),along(k,an,.55,-grow(.2,.8,ca)),grow(1.2,3.7,ca),grow(1.0,2.2,ca)),(along(k,an,.28,grow(0,.9,ca)),along(k,an,.5,grow(0,.5,ca)),grow(1.1,2.6,ca),grow(1.0,1.8,ca))],low,dark=d)
    def T(x,y): r=radians(-tilt); return (an[0]+x*cos(r)-y*sin(r),an[1]+x*sin(r)+y*cos(r))
    F=g.get('feet')
    c.part([(T(-1.2,1.2),T(1.2,1.0),1.35,1.35),(T(1.0,1.4),T(4.6,2.0),1.3,.85)],F or SKIN,line=False,dark=d)
    if F:
        kk=c.part([(along(k,an,.66),T(0,.8),grow(1.55,2.4,ca),1.7),(T(-1.1,1.3),T(4.4,1.9),1.5,1.05)],F,line=False,dark=d)
        trim(c,kk,[(along(k,an,.66,4),along(k,an,.66,-4),.5,.5)],GOLD if F is BLACK else (F[4]))
    hi=[(hip,k,grow(2.2,2.8,(q+ha)/2),grow(1.6,2.0,q)),
        (along(hip,k,.25,grow(.3,1.9,q)),along(hip,k,.72,grow(.3,1.7,q)),grow(1.8,4.9,q),grow(1.5,3.5,q)),
        (along(hip,k,.25,-grow(.3,1.8,ha)),along(hip,k,.68,-grow(.3,1.5,ha)),grow(1.7,4.2,ha),grow(1.25,3.0,ha))]
    c.part(hi,L or SKIN,dark=d-.06)
    if L is SHIRT: c.part([(k,along(k,an,.30,-grow(.2,1.2,ca)),grow(2.0,3.4,q),grow(1.9,4.0,ca))],L,dark=d,line=False)
    if plate:
        kk=c.part([(along(hip,k,.93),along(k,an,.06),grow(1.9,2.8,q),grow(1.8,2.6,q),1)],L,dark=d-.1,edge=L[0])
        if L is BLACK: trim(c,kk,[(along(hip,k,.9,5),along(hip,k,.9,-5),.45,.45)],GOLD)
    if L is CANVAS: 
        kk=c.part([(along(hip,k,.95),along(k,an,.07),grow(1.7,2.5,q),grow(1.6,2.4,q),1)],CANVAS,dark=d+.12); trim(c,kk,[(along(hip,k,.93,3),along(k,an,.08,-3),.5,.5)],RED)
    return k,an
HEADS={}
def head(name='run'):
    if name not in HEADS:
        if name=='run':
            im=Image.open(R+'Shared/TrainRunAssets.xcassets/TrainRunStride.imageset/TrainRunStride.png').convert('RGBA').crop((30,0,46,13)); px=im.load()
            for y in range(13):
                for x in range(16):
                    r,g_,b_,a_=px[x,y]
                    if (y>=8 and x<4+(y>=10)) or (y>=10 and x>8) or (y>=9 and r<90): px[x,y]=(0,0,0,0)
            at=(6.0,11.4)
        else:
            im=Image.open(R+'Shared/TrainRoad.xcassets/RestRoadTallSitting.imageset/RestRoadTallSitting.png').convert('RGBA').crop((23,65*8,36,65*8+14)).transpose(0); px=im.load()
            for y in range(14):
                for x in range(13):
                    r,g_,b_,a_=px[x,y]; X=35-x
                    if (X>=33 and y>=4 and max(r,g_,b_)<60) or (y>=12 and X<27) or (y>=5 and r<30 and X>=32): px[x,y]=(0,0,0,0)
            at=(5.6,13.0)
        HEADS[name]=(im,at)
    return HEADS[name]
def helm(c,neck,g,k):
    M=g['head']; z=1/k; nx,ny=neck; w=1.0 if k==1 else 1.12*z*1.12
    top=(nx+1.3*w,ny-7.4*w); 
    if M is SHIRT:   # a hood
        kk=c.part([((nx+.6*w,ny-7.6*w),(nx+.2*w,ny-4.2*w),4.0*w,3.4*w),((nx-1.6*w,ny-2.0*w),(nx-.6*w,ny+1.2*w),3.0*w,3.3*w)],M)
    else:
        kk=c.part([((nx+1.0*w,ny-7.4*w),(nx+1.0*w,ny-5.2*w),4.5*w,4.3*w)]+([((nx+1.2*w,ny-4.8*w),(nx+1.6*w,ny-2.6*w),4.0*w,3.0*w)] if M in(STEEL,BLACK) else [((nx-1.4*w,ny-5*w),(nx-1.0*w,ny-2.4*w),2.2*w,1.6*w)]),M)
        trim(c,kk,[((nx-4*w,ny-6.6*w),(nx+6.5*w,ny-6.6*w),.5,.5)],GOLD if M is BLACK else (STEEL[3] if M is IRONB else STEEL[4]))
        if M in(STEEL,BLACK): trim(c,kk,[((nx+2.0*w,ny-5.2*w),(nx+6.5*w,ny-5.2*w),.5,.5)],(14,12,12))
    return kk
def torso(c,b,hip,neck,g):
    ch,bk,co=b.chest,b.back,b.core; B=g.get('body'); vest=B if isinstance(B,list) else None
    waist=along(hip,neck,.18); mid=along(hip,neck,.55); top=along(hip,neck,.86)
    m=[(waist,mid,grow(2.9,4.0,co),grow(3.0,4.2,(ch+bk)/2)),(mid,top,grow(3.1,4.4,(ch+bk)/2),grow(2.5,3.8,(ch+bk)/2)),
       (along(hip,neck,.12,-grow(.5,1.3,co)),along(hip,neck,.45,-grow(.6,1.5,co)),grow(2.2,3.2,co),grow(2.1,3.1,co)),
       (along(hip,neck,.84,grow(1.2,3.6,bk)),along(hip,neck,.36,grow(.7,1.9,bk)),grow(1.9,5.4,bk),grow(1.6,3.0,bk)),
       (along(hip,neck,.90,grow(0,1.2,bk)),along(hip,neck,1.14,-.2),grow(1.8,3.8,bk),grow(1.45,2.4,bk)),
       (along(hip,neck,.90,-grow(1.0,1.5,ch)),along(hip,neck,.66,-grow(1.3,2.3,ch)),grow(1.9,3.3,ch),grow(1.7,3.7,ch),grow(.2,.9,ch))]
    kk=c.part(m,vest or SKIN)
    if not vest and ch>.25: trim(c,kk,[(along(hip,neck,.50-.03*ch,-grow(.6,.4,ch)),along(hip,neck,.52,-8),.36,.36)],SKIN[1] if ch>.5 else SKIN[2])
    if not vest and co>.3:   # the belly's own lines
        for t in(.22,.32,.42): trim(c,kk,[(along(hip,neck,t,-grow(1.0,1.6,co)),along(hip,neck,t,-6),.34,.34)],SKIN[1] if co>.6 else SKIN[2])
        if co>.5: trim(c,kk,[(along(hip,neck,.2,-grow(.8,1.4,co)),along(hip,neck,.44,-grow(.8,1.4,co)),.34,.34)],SKIN[1])
    if vest is SHIRT: trim(c,kk,[(along(hip,neck,.2,-2.4),along(hip,neck,.86,-2.4),.34,.34)],SHIRT[0])
    if vest in(STEEL,BLACK):
        trim(c,kk,[(along(hip,neck,.50,8),along(hip,neck,.50,-8),.4,.4)],GOLD if vest is BLACK else STEEL[1]); trim(c,kk,[(along(hip,neck,.32,8),along(hip,neck,.32,-8),.4,.4)],vest[1])
    if B=='harness':
        trim(c,kk,[(along(hip,neck,.95,1.2),along(hip,neck,.3,1.2),.9,.9)],IRONB[2]); trim(c,kk,[(along(hip,neck,.98,-1.8),along(hip,neck,.3,-3.0),.8,.8)],IRONB[2])
        trim(c,kk,[(along(hip,neck,.2,9),along(hip,neck,.2,-9),1.5,1.5)],IRONB[1]); trim(c,kk,[(along(hip,neck,.6,-2.6),along(hip,neck,.56,-2.6),.6,.6)],STEEL[4])
def figure(b,pose,w=72,h=62,k=1.0,ground=60.6,x=34.5,hy=None,outfit=None,sprite='run'):
    g=OUTFITS.get(outfit,{}) if isinstance(outfit,str) else (outfit or {})
    c=Canvas(w,h,k)
    def low(l):
        t,kn,ti=l; y=THIGH*cos(radians(t))+SHIN*cos(radians(t-kn)); r=radians(-ti)
        return y+max(4.6*sin(r)+2.0*cos(r)+.85,-1.2*sin(r)+1.2*cos(r)+1.35)
    if hy is None: hy=ground-max(low(pose['near']),low(pose['far']))-pose.get('lift',0)
    hip=(x,hy); lean=pose['lean']; tl=pose.get('torso',17.2); neck=pol(hip,180-lean,tl)
    sp=.5*grow(0,2.6,(b.shoulders+b.back+b.chest)/3); hs=pose.get('hips',.9)
    fs=along(hip,neck,.90,-(3.0+sp)); ns=along(hip,neck,.90,pose.get('ns',3.4)+sp)
    if 'reach' in pose: pose=dict(pose,fa=bend(fs,(pose['reach'][0]+.8,pose['reach'][1]),UPPER,FORE,1))
    if 'fa' in pose: arm(c,b,fs,*pose['fa'],True,g)
    leg(c,b,(x+hs,hy),*pose['far'],True,g); leg(c,b,(x-hs,hy),*pose['near'],False,g)
    torso(c,b,hip,neck,g)
    gl,q,co=b.glutes,b.quads,b.core; th=max(q,b.hamstrings); C=LINEN if not g.get('legs') else g['legs']
    cloth=[(along(hip,neck,.13),pol(hip,0,.4),grow(3.4,4.4,co),grow(3.3,4.6,(q+gl)/2)),
           (pol((x-grow(.5,2.6,gl),hy),0,-.8),pol((x-grow(.5,2.2,gl),hy),0,1.2),grow(3.0,5.0,gl),grow(2.8,4.6,gl))]
    for l,o in((pose['far'],hs),(pose['near'],-hs)):
        h0=(x+o,hy); kk=pol(h0,l[0],THIGH); cloth.append((h0,along(h0,kk,pose.get('cloth',.2),grow(0,.5,q)),grow(2.9,5.0,th),grow(2.8,5.3,th)))
    kc=c.part(cloth,C,clip=(along(hip,neck,.12),hip))
    if C is LINEN:
        trim(c,kc,[(along(hip,neck,.09,8),along(hip,neck,.09,-8),.5,.5)],LINEN[0])
        a=pol(hip,0,.8); f=pose['near'][0]; c.part([((a[0]+.6,a[1]-1),pol((a[0]+.6,a[1]),f*.45,5.4),1.5,1.0)],LINEN,edge=LINEN[1])
    img=c.image()
    hd,(ox,oy)=head(sprite); nx,ny=neck[0]*k,neck[1]*k; img.alpha_composite(hd,(int(round(nx-ox)),max(0,int(round(ny-oy)))))
    if g.get('head'):
        cc=Canvas(w,h,k); helm(cc,neck,g,k); hi=np.array(cc.image())
        if g['head'] not in(STEEL,BLACK):
            f=1.0 if k==1 else 1.25; yy,xx=np.mgrid[0:h,0:w]
            cx,cy=nx+2.9*f,ny-(4.3 if g['head'] is SHIRT else 3.7)*f
            hi[(((xx+.5-cx)/(2.7*f))**2+((yy+.5-cy)/(3.0*f))**2<1)|((xx+.5>cx+1.2)&(abs(yy+.5-cy)<2.6*f))]=0
        img.alpha_composite(Image.fromarray(hi))
    if 'reach' in pose: pose=dict(pose,na=bend(ns,pose['reach'],UPPER,FORE,1))
    c2=Canvas(w,h,k); arm(c2,b,ns,*pose['na'],False,g); img.alpha_composite(c2.image()); return img
RUN=[(28,15),(22,30),(10,35),(-5,28),(-18,18),(-24,38),(-16,72),(4,100),(24,105),(38,85),(43,55),(37,25)]
TILT=[12,0,0,0,-25,-55,-60,-50,-35,-20,0,14]
def run(i):
    n=RUN[i%12]; f=RUN[(i+6)%12]; s=cos(radians(30*i))
    return dict(lean=9,near=(*n,TILT[i%12]),far=(*f,TILT[(i+6)%12]),na=(-12-36*s,86),fa=(-12+36*s,86),lift=[0,0,0,0,.6,1.8,0,0,0,0,.6,1.8][i%12])
def bend(a,to,l1,l2,way):
    """The two angles that bring a limb of two bones from `a` to `to`: (upper, elbow)."""
    from math import atan2,acos,degrees
    dx,dy=to[0]-a[0],to[1]-a[1]; d=min(max(hypot(dx,dy),abs(l1-l2)+.05),l1+l2-.05); base=degrees(atan2(dx,dy))
    A=degrees(acos((l1*l1+d*d-l2*l2)/(2*l1*d))); B=degrees(acos((l2*l2+d*d-l1*l1)/(2*l2*d)))
    return (base-way*A, way*(A+B))
STAND=dict(lean=1,near=(-3,2,0),far=(7,6,0),na=(-9,22),fa=(4,18))
def stand(b,o=None): return figure(b,STAND,outfit=o,x=35)
def runner(b,i,o=None): return figure(b,run(i),outfit=o)
# --- the bicycle, drawn alone so that anybody can sit on it
def bicycle(i,back=True):
    im=Image.new('RGBA',(76,60)); F=4; big=Image.new('RGBA',(76*F,60*F)); d=ImageDraw.Draw(big)
    def L(p,q,c,w): d.line([(p[0]*F,p[1]*F),(q[0]*F,q[1]*F)],fill=c,width=int(w*F)); [d.ellipse([(x-w/2)*F,(y-w/2)*F,(x+w/2)*F,(y+w/2)*F],fill=c) for x,y in(p,q)]
    R_,D_=(172,52,34),(84,22,16); rear,front,bb,seat,hd,fk=(17.5,47.5),(53.5,47.5),(31.5,47.5),(27.6,33.5),(47,32.5),(48,36.5)
    def crank(j): t=radians(45*j+20); return (bb[0]+4.6*cos(t),bb[1]+4.6*sin(t))
    if back:
        for c in(rear,front):
            d.ellipse([(c[0]-9.6)*F,(c[1]-9.6)*F,(c[0]+9.6)*F,(c[1]+9.6)*F],outline=(24,22,24),width=int(1.7*F)); d.ellipse([(c[0]-8)*F,(c[1]-8)*F,(c[0]+8)*F,(c[1]+8)*F],outline=(122,124,132),width=int(.9*F))
            for n in range(6): t=radians(i*13+30*n); L((c[0]-7.4*cos(t),c[1]-7.4*sin(t)),(c[0]+7.4*cos(t),c[1]+7.4*sin(t)),(206,212,222) if n%2 else (150,156,170),.55)
        for col,w in((D_,2.8),(R_,1.5)):
            for p,q in((rear,bb),(rear,seat),(bb,seat),((28.4,35.4),hd),(bb,fk),(hd,fk)): L(p,q,col,w)
        L(fk,front,(92,94,104),2.4); L(fk,front,(196,202,212),1.2)
        L((24.6,31.8),(30.6,31.8),(34,24,24),2.0); L(hd,(47.6,30.2),(60,60,68),1.6); L((47.6,30.2),(51.4,30.8),(40,38,42),1.8)
        d.ellipse([(bb[0]-2.6)*F,(bb[1]-2.6)*F,(bb[0]+2.6)*F,(bb[1]+2.6)*F],outline=(206,160,72),width=int(1*F))
        p=crank(i+4); L(bb,p,(120,120,128),1.0)
    else:
        p=crank(i); L(bb,p,(200,204,212),1.2); L((p[0]-1.8,p[1]),(p[0]+1.8,p[1]),(60,60,66),1.2)
    a=np.array(big.convert('RGBA')).reshape(60,F,76,F,4).astype(float); al=a[...,3].mean((1,3))/255
    rgb=(a[...,:3]*a[...,3:]).sum((1,3))/np.maximum(a[...,3].sum((1,3)),1)[...,None]
    out=np.zeros((60,76,4),'uint8'); k=al>=.42; out[k,:3]=rgb[k]; out[k,3]=255
    return Image.fromarray(out),crank
def rider(b,i,o=None):
    im,crank=bicycle(i); hip=(27.4,30.2)
    def L(j,dx):
        p=crank(j); t,kn=bend((hip[0]+dx,hip[1]),(p[0]-1.2,p[1]-2.6),THIGH,SHIN,-1); return (t,-(kn),8)
    pose=dict(lean=46,torso=19.5,near=L(i,-.5),far=L(i+4,.5),hips=.5,reach=(50.2,29.6),cloth=.3)
    fig=figure(b,pose,w=76,h=60,x=hip[0],hy=hip[1],outfit=o); im.alpha_composite(bicycle(i,False)[0]); im.alpha_composite(fig); return im
# --- the boat, with nobody in it
BOATS=None
ROW=[dict(lean=44,hand=(48,36),rim=(50,35)),dict(lean=6,hand=(65,30),rim=(57,34.5)),dict(lean=-22,hand=(74,29.5),rim=(63,33.6)),dict(lean=-2,hand=(68,30.5),rim=(60,34))]
def boats():
    global BOATS
    if BOATS is None:
        st=np.array(Image.open(R+'Shared/TrainRunAssets.xcassets/TrainRowStroke.imageset/TrainRowStroke.png').convert('RGBA')); fr=[st[:,120*i:120*i+120].copy() for i in range(4)]
        rim=fr[0][:, 83:92].copy(); BOATS=[]
        for i,f in enumerate(fr):
            lo=36 if i==0 else 58
            for x in range(lo,95):
                y1=38; f[:y1,x]=rim[:y1,(x-83)%9]
            BOATS.append(f)
    return BOATS
def rower(b,i,o=None):
    P=ROW[i]; hx=120-79.5; hand=(120-P['hand'][0],P['hand'][1]-1)
    pose=dict(lean=P['lean'],torso=17.6,near=(76,60,0),far=(80,66,0),hips=.5,reach=hand,cloth=.3)
    fig=figure(b,pose,w=120,h=64,x=hx,hy=35.4,outfit=o).transpose(0); fa=np.array(fig); fa[39:]=0
    out=Image.fromarray(fa); front=boats()[i].copy(); out.alpha_composite(Image.fromarray(front))
    F=4; big=Image.new('RGBA',(480,256)); d=ImageDraw.Draw(big)
    for col,w in(((82,44,20),2.8),((206,150,84),1.3)): d.line([(P['rim'][0]*F,P['rim'][1]*F),((P['hand'][0]+1)*F,P['hand'][1]*F)],fill=col,width=int(w*F))
    a=np.array(big).reshape(64,F,120,F,4).astype(float); al=a[...,3].mean((1,3))/255; q=np.zeros((64,120,4),'uint8'); m=al>.45
    q[m,:3]=((a[...,:3]*a[...,3:]).sum((1,3))/np.maximum(a[...,3].sum((1,3)),1)[...,None])[m]; q[m,3]=255; out.alpha_composite(Image.fromarray(q)); return out
SIT=dict(lean=-1,near=(74,76,0),far=(88,88,0),na=(-3,3),hips=.6,torso=15.4,ns=3.0,cloth=.34)
def sit(b,outfit=None,w=64,h=71,k=1.38):
    """Facing right; the scene has it the other way round."""
    return figure(b,SIT,w=w,h=h,k=k,x=(w-27-12)/k+3.0,hy=39.6/k,outfit=outfit,sprite='sit')
def sheet(ims,k,cols,bg=(70,78,96,255),pad=4):
    w=max(i.width for i in ims); h=max(i.height for i in ims); rows=-(-len(ims)//cols)
    o=Image.new('RGBA',(cols*(w+pad)*k,rows*(h+pad)*k),bg)
    for n,i in enumerate(ims): o.alpha_composite(i.resize((i.width*k,i.height*k),0),((n%cols)*(w+pad)*k,(n//cols)*(h+pad)*k))
    return o.convert('RGB')
BUILDS={'new':Body(all=1),'top':Body(chest=82,back=70,shoulders=78,biceps=84,triceps=76,forearms=60,core=45,quads=14,hamstrings=12,glutes=16,calves=8),
 'legs':Body(chest=16,back=22,shoulders=14,biceps=12,triceps=14,forearms=18,core=40,quads=86,hamstrings=74,glutes=80,calves=70),'even':Body(all=55),'max':Body(all=99)}
def main(folder):
    out=Path(folder); out.mkdir(parents=True,exist_ok=True); levels=[1,20,40,60,80,99]; bodies=list(BUILDS.values()); gear=[None,*OUTFITS]
    sheet([stand(Body(all=l)) for l in levels]+[runner(Body(all=l),0) for l in levels],5,6).save(out/'growth.png')
    sheet([runner(Body(all=20,**{k:99}),0) for k in SKILLS],5,6).save(out/'one-muscle-at-99.png')
    sheet([runner(b,0,o) for o in gear for b in bodies],5,5).save(out/'gear.png')
    sheet([rider(b,i,o) for i,(b,o) in enumerate(zip(bodies,gear))]+[sit(b,o) for b,o in zip(bodies,gear)],5,5).save(out/'ride-and-rest.png')
    sheet([rower(b,i,o) for b,o in((BUILDS['new'],None),(BUILDS['top'],None),(BUILDS['max'],'blackiron')) for i in range(4)],4,4).save(out/'row.png')
if __name__=='__main__': main(sys.argv[1])
