"""Assemble labelled review sheets; pixel images derive from the same Blender renders."""
import argparse
from pathlib import Path
import sys
import json
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter

HERE=Path(__file__).resolve().parent
ROOT=HERE.parents[2]
sys.path.insert(0,str(HERE.parent/'pixel'))
from quantise import palette

BG=(24,23,21); PANEL=(33,32,29); TEXT=(231,219,197); MUTED=(163,157,145); GOLD=(181,149,99)
FONT='/System/Library/Fonts/Supplemental/Arial.ttf'
BOLD='/System/Library/Fonts/Supplemental/Arial Bold.ttf'


def font(size,bold=False): return ImageFont.truetype(BOLD if bold else FONT,size)


def sprite(im,height,material_ids):
    box=im.getchannel('A').getbbox()
    im=im.crop(box)
    im=im.resize((round(im.width*height/im.height),height),Image.Resampling.LANCZOS)
    ids=np.array(material_ids.crop(box).resize(im.size,Image.Resampling.NEAREST))[:,:,:3]
    a=np.array(im)
    mask=a[:,:,3]>=150
    pal=palette().astype(np.float32)
    # No dithering: colours form contiguous clusters at native widget size.
    colour=a[:,:,:3].astype(np.float32)
    ix=((colour[:,:,None,:]-pal)**2).sum(-1).argmin(-1)
    rgb=pal[ix].astype(np.uint8)
    # Preserve the approved sixteen colours, but choose the ramp belonging
    # to the surface. This keeps warm skin highlights out of the linen ramp.
    ramps=[((255,0,0),[0,2,5,6,8,10,12,14]),
           ((255,0,255),[0,2,3]),
           ((0,255,0),[2,7,11,12,14]),
           ((0,0,255),[0,1,3,4,9,13,15]),
           ((255,255,0),[0,2,5,6,8])]
    for code,indices in ramps:
        selected=np.linalg.norm(ids.astype(float)-code,axis=2)<100
        ramp=pal[indices]
        nearest=((colour[selected,None,:]-ramp)**2).sum(-1).argmin(-1)
        rgb[selected]=ramp[nearest].astype(np.uint8)
    a[:,:,:3]=rgb; a[:,:,3]=np.where(mask,255,0)
    out=Image.fromarray(a,'RGBA')
    expanded=np.array(Image.fromarray((mask*255).astype(np.uint8)).filter(ImageFilter.MaxFilter(3)))>0
    ring=expanded&~mask
    a[ring,:3]=palette()[0]; a[ring,3]=255
    return Image.fromarray(a,'RGBA')


def put(canvas,im,box,nearest=False):
    x,y,w,h=box
    im=im.crop(im.getchannel('A').getbbox())
    factor=min(w/im.width,h/im.height)
    im=im.resize((round(im.width*factor),round(im.height*factor)),Image.Resampling.NEAREST if nearest else Image.Resampling.LANCZOS)
    canvas.alpha_composite(im,(round(x+(w-im.width)/2),round(y+h-im.height)))


def put_group(canvas,images,boxes,nearest=False):
    """Keep comparison figures at one scale; bulk must not shorten a person."""
    cropped=[im.crop(im.getchannel('A').getbbox()) for im in images]
    factor=min(min(w/im.width,h/im.height) for im,(_,_,w,h) in zip(cropped,boxes))
    for im,(x,y,w,h) in zip(cropped,boxes):
        im=im.resize((round(im.width*factor),round(im.height*factor)),Image.Resampling.NEAREST if nearest else Image.Resampling.LANCZOS)
        canvas.alpha_composite(im,(round(x+(w-im.width)/2),round(y+h-im.height)))


def sheet(w,h,kicker,title,subtitle):
    im=Image.new('RGBA',(w,h),BG+(255,)); d=ImageDraw.Draw(im)
    d.text((48,32),kicker,font=font(16,True),fill=GOLD)
    d.text((48,61),title,font=font(35,True),fill=TEXT)
    d.text((48,110),subtitle,font=font(17),fill=MUTED)
    d.line((48,147,w-48,147),fill=(65,60,53),width=1)
    return im,d


def main():
    parser=argparse.ArgumentParser(); parser.add_argument('--renders',type=Path,required=True); parser.add_argument('--out',type=Path,required=True)
    args=parser.parse_args(); args.out.mkdir(parents=True,exist_ok=True)
    pixels=args.out/'pixels'; pixels.mkdir(exist_ok=True)
    cases=['level-01','account-study','level-50','level-99','upper-body','runner','bench']
    titles={'level-01':'Level 1','account-study':'Handover build','level-50':'Balanced 50','level-99':'Level 99','upper-body':'Upper-body lifter','runner':'Runner legs','bench':'Bench focus'}
    load=lambda c,v='front':Image.open(args.renders/f'{c}-standing-{v}.png').convert('RGBA')
    for case in cases:
        if not (args.renders/f'{case}-standing-front.png').exists(): continue
        ids=Image.open(args.renders/f'{case}-standing-front-material.png').convert('RGBA')
        for h in (190,150,64): sprite(load(case),h,ids).save(pixels/f'{case}-{h}px.png')
    im,d=sheet(1440,1120,'IRONROAD  /  BLENDER STUDY  /  04 OCTOBER 2026','One traveller. Two finishes.','The same model, body levels, pose and equipped kit. Art review; not a runtime release.')
    d.rounded_rectangle((40,166,915,1060),radius=12,fill=PANEL)
    d.rounded_rectangle((935,166,1400,1060),radius=12,fill=PANEL)
    d.text((68,188),'3D  /  HANDED-OVER BUILD',font=font(18,True),fill=TEXT)
    d.text((962,188),'PIXEL  /  SAME FRONT VIEW',font=font(18,True),fill=TEXT)
    put(im,load('account-study','front'),(70,230,790,780))
    p=Image.open(pixels/'account-study-190px.png').convert('RGBA')
    put(im,p,(949,230,438,780),True)
    d.text((966,1018),'190 px source, enlarged without smoothing',font=font(15),fill=MUTED)
    d.text((48,1080),'Levels are the handover example, not a fresh account reading. No equipment added.',font=font(16),fill=MUTED)
    im.convert('RGB').save(args.out/'paired-study.png')
    # Same camera on both halves permits a direct geometry comparison.
    for group,name,title in [(['level-01','level-50','level-99'],'progression','Weedy to almost comically large'),(['account-study','upper-body','runner','bench','level-50'],'mixed-builds','Different training, different physiques')]:
        w=max(1400,len(group)*340)
        im,d=sheet(w,1190,'IRONROAD  /  ONE BODY, TEN CONTROLS',title,'Top: Blender model. Bottom: the same render reduced to the approved palette at 190 px.')
        cell=(w-80)//len(group)
        for i,c in enumerate(group):
            x=40+i*cell
            d.text((x+20,175),titles[c],font=font(22,True),fill=TEXT)
        put_group(im,[load(c) for c in group],[(55+i*cell,224,cell-30,566) for i in range(len(group))])
        put_group(im,[Image.open(pixels/f'{c}-190px.png').convert('RGBA') for c in group],[(75+i*cell,841,cell-70,285) for i in range(len(group))],True)
        im.convert('RGB').save(args.out/f'{name}.png')
    im,d=sheet(1540,1010,'IRONROAD  /  SHAPE AND MATERIAL REVIEW','Read the character from every side','Handover build. A fitted beard, real eyes, undyed linen, wrapped leather and blued iron.')
    for i,v in enumerate(['front','three-quarter','side','rear']):
        d.text((60+i*375,178),v.replace('-',' ').title(),font=font(22,True),fill=TEXT)
    put_group(im,[load('account-study',v) for v in ['front','three-quarter','side','rear']],[(45+i*375,225,350,735) for i in range(4)])
    im.convert('RGB').save(args.out/'turnaround.png')
    im,d=sheet(1400,920,'IRONROAD  /  IDENTITY REVIEW','Face and small-screen reading','The portrait is actual Blender geometry and materials; the sprites below share this identity.')
    put(im,load('account-study','portrait'),(50,195,665,675))
    for i,h in enumerate((190,150,64)):
        p=Image.open(pixels/f'account-study-{h}px.png').convert('RGBA')
        x=765+i*202
        im.alpha_composite(p,(x+(180-p.width)//2,400+(190-h)))
        d.text((x+40,618),f'{h} px',font=font(20,True),fill=TEXT)
    d.text((790,750),'Native pixels above: no browser enlargement.',font=font(17),fill=MUTED)
    im.convert('RGB').save(args.out/'identity.png')
    im,d=sheet(1400,950,'IRONROAD  /  BASELINE COMPARISON','From the proof to an editable character','Same handover levels. Original proof crop at left; new 3D and pixel outputs at right.')
    original=Image.open(ROOT/'design/reviews/2026-10-04-pixel-traveller-proof-v2/mixed-accounts.png').convert('RGBA').crop((14,86,221,474))
    alpha=np.where(np.max(np.abs(np.array(original)[:,:,:3].astype(int)-[20,15,11]),axis=2)>15,255,0).astype(np.uint8)
    original.putalpha(Image.fromarray(alpha))
    for x,label in [(70,'PREVIOUS PIXEL PROOF'),(516,'REFINED BLENDER MODEL'),(976,'REFINED PIXEL FINISH')]:
        d.text((x,180),label,font=font(19,True),fill=TEXT)
    put(im,original,(60,234,360,638),True)
    put(im,load('account-study'),(511,234,360,638))
    put(im,Image.open(pixels/'account-study-190px.png').convert('RGBA'),(972,234,360,638),True)
    d.text((48,905),'Original crop: mixed-accounts.png in the 4 October proof. New outputs share one model and material layout.',font=font(16),fill=MUTED)
    im.convert('RGB').save(args.out/'before-after.png')
    items=[('paired-study.png','Both finishes'),('before-after.png','Before and after'),('progression.png','Progression'),('mixed-builds.png','Mixed builds'),('turnaround.png','Turnaround'),('identity.png','Face and native sizes')]
    html='<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>Traveller — Blender refinement</title><style>body{margin:0;background:#181715;color:#e7dbc5;font:18px system-ui}main{max-width:1500px;margin:40px auto;padding:0 20px}h1{font-size:34px}p{color:#b4ab9c;line-height:1.5}img{display:block;width:100%;height:auto;margin:30px 0}a{color:#d0b88d}nav{display:flex;gap:20px;flex-wrap:wrap}</style><main><h1>Traveller: Blender refinement</h1><p>One editable model, shown in 3D and a pixel finish. Review study, 4 October 2026. The handover build uses the earlier example levels; it is not a live account read.</p><nav>'
    html+=''.join(f'<a href="#{name}">{title}</a>' for name,title in items)+'</nav>'
    html+=''.join(f'<section id="{name}"><img src="{name}" alt="{title}"></section>' for name,title in items)
    html+='<p>The saved Blender source has ten independent body controls and an authoring rig. Sliders change the body while the saved pose and kit stay fixed; rebuild each complete view to refresh both. Garment skinning, game-rig conversion, baked textures, motion checks and device profiling remain before production.</p></main>'
    (args.out/'index.html').write_text(html)


if __name__=='__main__': main()
