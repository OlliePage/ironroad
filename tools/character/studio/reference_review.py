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
    draw.text((30, 1084), 'Actual Blender renders. Independent growth is retained; production skin, pose rig and animation remain.',
              fill=MUTED, font=font(17))
    canvas.convert('RGB').save(filename)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--renders', type=Path, required=True)
    parser.add_argument('--references', type=Path, required=True)
    parser.add_argument('--out', type=Path, required=True)
    parser.add_argument('--previous-renders', type=Path)
    parser.add_argument('--previous-growth-clay', type=Path)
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
    if args.previous_renders:
        sheet('Starting body: previous checkpoint and current model',
              ['PREVIOUS CHECKPOINT / V4', 'R01 / STARTING BODY', 'CURRENT BLENDER MODEL / V5'],
              [Image.open(args.previous_renders/'level01-front-cutout.png').convert('RGBA'),reference,current],
              args.out/'body-progress.png',subtitle='Revised neutral proportions and native-UV body skin. Face identity and growth controls retained.')
        files.insert(1,('body-progress.png','This body refinement'))
        sheet('Facial identity retained through the body refinement',
              ['PREVIOUS CHECKPOINT', 'CURRENT BLENDER MODEL', 'CURRENT SCULPT / CLAY'],
              [Image.open(args.previous_renders/'level01-face-front.png').convert('RGBA'),load('level01-face-front.png'),load('clay-face-front.png')],
              args.out/'face-progress.png',subtitle='No donor face transfer was adopted in v5. The existing face remains a separate sculpting and texture target.')
        files.insert(1,('face-progress.png','This refinement'))
    sheet('The face must also work in profile', ['R04 / PROFILE REFERENCE','BLENDER / PROFILE','CLAY / PROFILE'],
          [Image.open(args.references/'R04.png').convert('RGBA').crop((590,0,1180,887)),load('level01-face-side.png'),load('clay-face-side.png')],
          args.out/'face-profile.png',subtitle='Actual side camera. Reference colour remains a temporary look-development projection.')
    files.insert(3,('face-profile.png','Face profile'))
    if (args.renders/'level99-front.png').exists():
        sheet('The improved body retains its muscle growth',
              ['ALL SKILLS  /  LEVEL 1', 'ALL SKILLS  /  LEVEL 50', 'ALL SKILLS  /  LEVEL 99'],
              [load(n+'-front-cutout.png') for n in ('level01','level50','level99')], args.out/'growth.png',
              subtitle='Ten skills with twenty stages each. Fixed face, hand size and height; late-stage anatomy remains in refinement.')
        sheet('Separate training produces separate builds',
              ['UPPER BODY 70  /  LEGS 1', 'LEGS 70  /  UPPER BODY 1', 'MIXED SKILL LEVELS'],
              [load(n+'-front-cutout.png') for n in ('upper','legs','mixed')], args.out/'mixed-growth.png',
              subtitle='Mixed example: chest 50, shoulders 35, biceps 65, quads 25, calves 50; other skills remain at 1.')
        for name in ('level50','level99','upper','legs','mixed'):
            for height in (190,150,64):
                sprite(load(name+'-front-cutout.png'),height,load(name+'-front-material.png')).save(pixel_dir/f'{name}-{height}px.png')
        sheet('The same growth also reaches the pixel finish', ['LEVEL 1', 'LEVEL 50', 'LEVEL 99'],
              [Image.open(pixel_dir/f'{n}-190px.png').convert('RGBA') for n in ('level01','level50','level99')],
              args.out/'pixel-growth.png', subtitle='All three are derived from the same editable Blender model at 190 pixels.', nearest=[True]*3)
        files += [('growth.png','Muscle progression'),('mixed-growth.png','Independent skills'),('pixel-growth.png','Pixel progression')]
    growth_clay=args.renders/'growth-clay'
    if growth_clay.exists():
        sheet('Developed anatomy without the skin projection',
              ['LEVEL 50 / CLAY', 'LEVEL 99 / CLAY', 'LEVEL 99 / THREE QUARTER'],
              [Image.open(growth_clay/name).convert('RGBA') for name in
               ('level50-front.png','level99-front.png','level99-three-quarter.png')],
              args.out/'growth-clay.png',subtitle='Muscle shape must hold up in the actual geometry. These are candidate progression endpoints.')
        files.append(('growth-clay.png','Growth geometry'))
        if args.previous_growth_clay:
            sheet('Refining the grown body itself',
                  ['PREVIOUS / LEVEL 99 CLAY', 'R09 / ANATOMY REFERENCE', 'CURRENT / LEVEL 99 CLAY'],
                  [Image.open(args.previous_growth_clay/'level99-front.png').convert('RGBA'),
                   Image.open(args.references/'R09.png').convert('RGBA'),
                   Image.open(growth_clay/'level99-front.png').convert('RGBA')],
                  args.out/'growth-form-progress.png',subtitle='R09 guides muscle form; it does not define an approved numerical level99 endpoint.')
            files.insert(1,('growth-form-progress.png','Body refinement'))
    html='<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>Traveller reference study</title><style>body{background:#202122;color:#ebe2d1;font:18px system-ui;margin:32px}main{max-width:1700px;margin:auto}p{line-height:1.5;color:#bdc0be}img{width:100%;height:auto}a{color:#d3b980}nav{display:flex;gap:20px;flex-wrap:wrap}section{margin-top:48px}</style><main><h1>Traveller: reference-led Blender checkpoint v5</h1><p>A real 1.8 m body with ten independent muscle controls, twenty stages each, native-UV body skin, fine body hair attached to the growing surface, retained facial identity and fitted linen. The face and hand size stay fixed. Visual proximity remains incomplete. Production texture bakes, detailed sculpting, animation rig and runtime checks remain. Earlier sources are preserved separately.</p><nav>'
    html+=''.join(f'<a href="#{file}">{title}</a>' for file,title in files)+'</nav>'
    html+=''.join(f'<section id="{file}"><h2>{title}</h2><img src="{file}" alt="{title}"></section>' for file,title in files)
    html+='</main>'
    (args.out/'index.html').write_text(html)
    render_files=list(args.renders.glob('*.png'))+list(growth_clay.glob('*.png'))
    (args.out/'render-hashes.json').write_text(json.dumps({str(p.relative_to(args.renders)):hashlib.sha256(p.read_bytes()).hexdigest() for p in render_files},indent=2)+'\n')


if __name__ == '__main__':
    main()
