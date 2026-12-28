"""Shared final-art contour vocabulary. No renderer, process or file mutation."""
import math
import controlled_lift_art as core

PALETTE = core.PALETTE
Drawing = core.Drawing

def transform(origin, angle=90, scale=1):
    """Map the accepted lever shoulder(41,66) to an author-selected pose."""
    r=math.radians(angle);c,s=math.cos(r),math.sin(r)
    return lambda points:[(origin[0]+scale*((x-41)*c-(y-66)*s),
                           origin[1]+scale*((x-41)*s+(y-66)*c)) for x,y in points]

def body(d, origin, *, angle=90, scale=1):
    """Use accepted head/neck/torso planes, without its legs, shorts or mask.

    The exercise author supplies posed legs, shorts and exact working muscles.
    The return transform can place new muscle overlays on this same body.
    """
    t=transform(origin,angle,scale)
    class BodyLayers:
        def polygon(self,name,points,colour,*,group='body',clip=None):
            if group in ('body','head','neck'):
                d.polygon(name,points,colour,group=group,clip=clip)
        def clip(self,name,points): d.clip(name,points)
    core.anatomy(BodyLayers(),t)
    return t

def poly(d,name,points,colour,group='anatomy',clip=None):
    d.polygon(name,points,colour,group=group,clip=clip)

def limb(d,name,a,b,*,width=4.5,far=False,red=False):
    """Final stepped anatomical segment, with a tapered joint and long planes.

    Authors join two segments at their actual elbow/knee, then draw a shallow
    joint. This is final shaded contour art, never a stick-rig overlay.
    """
    dx,dy=b[0]-a[0],b[1]-a[1];length=math.hypot(dx,dy)
    if length<3:raise ValueError('Anatomical segment too short')
    vx,vy=-dy/length,dx/length
    def p(suffix,values,colour):
        pts=[(a[0]+q*dx+w*vx,a[1]+q*dy+w*vy) for q,w in values]
        poly(d,name+'-'+suffix,pts,colour,group=name)
    w=width
    p('outline',[(-.03,-.6*w),(.08,-.95*w),(.24,-w),(.46,-.9*w),
      (.68,-.68*w),(.88,-.48*w),(1.02,-.4*w),(1.02,.4*w),(.88,.48*w),
      (.65,.68*w),(.42,.94*w),(.22,w),(.06,.85*w),(-.03,.5*w)],'outline')
    p('base',[(0,-.4*w),(.12,-.74*w),(.28,-.77*w),(.51,-.65*w),
      (.73,-.43*w),(1,-.22*w),(1,.22*w),(.73,.43*w),(.48,.7*w),
      (.24,.78*w),(.08,.62*w),(0,.3*w)],'red' if red else ('far_skin' if far else 'skin'))
    p('light',[(.1,-.38*w),(.24,-.57*w),(.42,-.52*w),(.63,-.3*w),
      (.88,-.12*w),(.76,.06*w),(.55,.15*w),(.31,.36*w),(.15,.3*w)],
      'red_light' if red else ('far_light' if far else 'skin_light'))
    p('shadow',[(.15,.6*w),(.33,.63*w),(.51,.44*w),(.72,.2*w),
      (.91,.11*w),(.81,.33*w),(.58,.55*w),(.36,.77*w),(.2,.75*w)],
      'red_shadow' if red else ('far_shadow' if far else 'skin_shadow'))

def joint(d,name,at,*,far=False,red=False):
    x,y=at
    poly(d,name,[(x-2,y-1),(x,y-2),(x+2,y),(x+1,y+2),(x-1,y+2)],
         'red' if red else ('far_skin' if far else 'skin'),group=name)

def grip(d,name,wrist,*,angle=0):
    """Pose the accepted closed hand without changing its final contours."""
    x,y=wrist;r=math.radians(angle);c,s=math.cos(r),math.sin(r)
    class HandLayers:
        def polygon(self,n,points,colour,*,group='body',clip=None):
            moved=[(x+(px-x)*c-(py-22)*s,y+(px-x)*s+(py-22)*c) for px,py in points]
            d.polygon(n,moved,colour,group=group,clip=clip)
    core.hand(HandLayers(),name,(x,22))

def shoe(d,name,heel,toe,*,far=False):
    dx,dy=toe[0]-heel[0],toe[1]-heel[1];length=math.hypot(dx,dy)
    if length<4:raise ValueError('Shoe too short')
    vx,vy=-dy/length,dx/length
    def p(suffix,pts,colour):
        poly(d,name+'-'+suffix,[(heel[0]+q*dx+w*vx,heel[1]+q*dy+w*vy) for q,w in pts],colour,name)
    p('outline',[(-.1,-3),(.24,-3),(.43,-1.5),(.83,-1.5),(1,0),(1,3),(-.1,3)],'cloth_dark')
    p('upper',[(.02,-2),(.23,-2),(.42,-.5),(.8,-.5),(.91,.4),(.91,1.7),(.02,1.7)],'cloth')
    p('panel',[(.08,-1.5),(.22,-1.5),(.44,.3),(.69,.3),(.53,1.2),(.15,.8)],'cloth_light')
    p('sole',[(-.05,2),(.92,2),(1,1.8),(1,3),(-.05,3)],'sole_shadow' if far else 'sole')

def shaft(d,name,a,b,*,thickness=2):
    dx,dy=b[0]-a[0],b[1]-a[1];length=math.hypot(dx,dy);vx,vy=-dy/length,dx/length
    for suffix,w,col in [('outline',thickness,'metal_dark'),('body',max(.5,thickness-1),'metal_light')]:
        poly(d,name+'-'+suffix,[(a[0]+vx*w,a[1]+vy*w),(b[0]+vx*w,b[1]+vy*w),
          (b[0]-vx*w,b[1]-vy*w),(a[0]-vx*w,a[1]-vy*w)],col,'equipment')

def plate(d,name,center,*,radius=9):
    x,y=center;r=radius
    outline=[(x-r,y-r+2),(x-r+2,y-r),(x+2,y-r),(x+r,y-r+3),
      (x+r,y+r-2),(x+r-2,y+r),(x-2,y+r),(x-r,y+r-3)]
    poly(d,name+'-outline',outline,'metal_dark','equipment')
    poly(d,name+'-face',[(x-r+2,y-r+3),(x-r+4,y-r+1),(x+1,y-r+2),
      (x+r-2,y-r+4),(x+r-2,y+r-3),(x+r-4,y+r-1),(x-1,y+r-2),
      (x-r+2,y+r-4)],'metal','equipment')
    poly(d,name+'-rim',[(x-r+2,y-r+3),(x-r+4,y-r+1),(x-r+4,y+r-3),
      (x-r+2,y+r-4)],'metal_light','equipment')
