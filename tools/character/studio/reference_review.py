"""Label actual Blender outputs beside the earlier model and supplied reference."""
import argparse
import hashlib
import json
from pathlib import Path
from PIL import Image, ImageDraw
from review import font, put, sprite

ROOT = Path(__file__).resolve().parents[3]
BG = (32, 33, 34, 255)
TEXT = (235, 226, 209)
MUTED = (173, 174, 173)


def sheet(title, labels, images, filename, *, subtitle, nearest=None):
    width = 520 * len(images) + 40
    canvas = Image.new('RGBA', (width, 1150), BG)
    draw = ImageDraw.Draw(canvas)
    draw.text((30, 25), title, fill=TEXT, font=font(31, True))
    draw.text((30, 77), subtitle, fill=MUTED, font=font(17))
    for i, (label, im) in enumerate(zip(labels, images)):
        draw.text((35 + i*520, 127), label, fill=TEXT, font=font(19, True))
        put(canvas, im, (30+i*520, 170, 500, 875), bool(nearest and nearest[i]))
    draw.text((30, 1084), 'Actual Blender renders. Static authoring checkpoint; production skin, rig and animation remain.',
              fill=MUTED, font=font(17))
    canvas.convert('RGB').save(filename)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--renders', type=Path, required=True)
    parser.add_argument('--references', type=Path, required=True)
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args(); args.out.mkdir(parents=True, exist_ok=True)
    load = lambda name: Image.open(args.renders/name).convert('RGBA')
    before = Image.open(ROOT/'design/reviews/2026-10-04-traveller-studio/renders/level-01-standing-front.png').convert('RGBA')
    reference = Image.open(args.references/'R01.png').convert('RGBA').crop((245, 20, 768, 1450))
    current = load('level01-front-cutout.png')
    sheet('Level 1: visible progress, same reference target',
          ['PREVIOUS BLENDER MODEL', 'SUPPLIED REFERENCE  /  R01', 'CURRENT BLENDER MODEL'],
          [before, reference, current], args.out/'comparison.png',
          subtitle='The reference is a generated design image. Both model panels are actual 3D renders.')
    sheet('One model viewed from every side', ['FRONT', 'PROFILE', 'REAR', 'THREE QUARTER'],
          [load('level01-'+view+'.png') for view in ('front','side','rear','three-quarter')],
          args.out/'turnaround.png', subtitle='A fixed 1.8 m body; reference colour is attached to the mesh, independent of the camera.')
    sheet('Geometry remains visible without the skin colour', ['CLAY  /  FRONT', 'CLAY  /  PROFILE', 'CLAY  /  FACE'],
          [load('clay-'+view+'.png') for view in ('front','side','portrait')], args.out/'clay.png',
          subtitle='Neutral material override. This view exposes the remaining anatomical and facial sculpt work.')
    face_reference = Image.open(args.references/'R04.png').convert('RGBA').crop((0,0,574,887))
    sheet('The face: reference, Blender colour and underlying shape', ['R04  /  REFERENCE', 'BLENDER  /  FRONT', 'BLENDER  /  CLAY'],
          [face_reference,load('level01-face-front.png'),load('clay-face-front.png')], args.out/'face.png',
          subtitle='The colour projection contains reference lighting. It is a look-development aid, not finished game skin.')
    pixel_dir=args.out/'pixels';pixel_dir.mkdir(exist_ok=True)
    ids=load('level01-front-material.png')
    for height in (190,150,64):
        sprite(current,height,ids).save(pixel_dir/f'level01-{height}px.png')
    sheet('Two finishes from the same improved model', ['BLENDER  /  LEVEL 1', 'PIXEL  /  SAME MODEL AT 190 PX'],
          [current,Image.open(pixel_dir/'level01-190px.png').convert('RGBA')], args.out/'paired-study.png',
          subtitle='The pixel view is reduced from the Blender render into the existing sixteen-colour palette.', nearest=[False,True])
    files=[('comparison.png','Before, target and current'),('face.png','Face and clay'),('turnaround.png','Turnaround'),('clay.png','Geometry'),('paired-study.png','Both finishes')]
    html='<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>Traveller reference study</title><style>body{background:#202122;color:#ebe2d1;font:18px system-ui;margin:32px}main{max-width:1700px;margin:auto}p{line-height:1.5;color:#bdc0be}img{width:100%;height:auto}a{color:#d3b980}nav{display:flex;gap:20px;flex-wrap:wrap}section{margin-top:48px}</style><main><h1>Traveller: reference-led Blender checkpoint</h1><p>Level 1, all skills at 1. A real 1.8 m mesh, eyes, beard fibres and fitted linen. This source is static; production textures, detailed sculpting, rig/growth transfer and runtime checks remain. The earlier growth proof is preserved separately.</p><nav>'
    html+=''.join(f'<a href="#{file}">{title}</a>' for file,title in files)+'</nav>'
    html+=''.join(f'<section id="{file}"><h2>{title}</h2><img src="{file}" alt="{title}"></section>' for file,title in files)
    html+='</main>'
    (args.out/'index.html').write_text(html)
    (args.out/'render-hashes.json').write_text(json.dumps({p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in args.renders.glob('*.png')},indent=2)+'\n')


if __name__ == '__main__':
    main()
