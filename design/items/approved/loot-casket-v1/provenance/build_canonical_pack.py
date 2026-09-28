from pathlib import Path
from PIL import Image, ImageDraw, ImageFont, ImageChops, ImageFilter
import json, hashlib, shutil, datetime, zipfile

root = Path(__file__).resolve().parent
pack = root / 'canonical-loot-casket-v1'
for directory in ['masters', 'exports', 'provenance']:
    (pack / directory).mkdir(parents=True, exist_ok=True)
names = ['RoadwardenCasketOpenLit.png', 'RoadwardenCasketBaseLit.png']
sizes = [64,96,128,192,256,384,512,768,1024]
masters = [Image.open(root / name).convert('RGBA') for name in names]
assert all(im.size == (1254,1254) for im in masters)
for name in names:
    shutil.copy2(root/name, pack/'masters'/name)
for size in sizes:
    folder = pack/'exports'/str(size)
    folder.mkdir(exist_ok=True)
    for name, im in zip(names, masters):
        # Filter premultiplied colour to prevent transparent-edge dark fringes.
        im.convert('RGBa').resize((size,size),Image.Resampling.LANCZOS).convert('RGBA').save(folder/name)
for name in ['prompts.txt','RoadwardenCasketBaseLit-matched-v3.prompt.txt',
             'compose_exact_pair.py','shared-body-mask.png','exact-pair-verification.json',
             'art-validation.txt']:
    shutil.copy2(root/name,pack/'provenance'/name)
shutil.copy2(root/'prompt-back.md',pack/'prompt-back.md')
shutil.copy2(root/'matched-caskets-comparison.png',pack/'comparison.png')
approval = '''# Owner approval

Ollie approved this pair in Codex chat 01a0e8da-9cb3-7d90-99a2-2d0bd561d069 on 28 September 2026:

> That looks great.

He requested reusable sizes and stated:

> as it will be the canonical way we get loot to the players

Approved scope: the matching open and lidless lit casket, its wood grain, brass hanging buckle, ironwork, registration and gold-light treatment. Both states use the same body pixels. Future loot-casket states should derive from this master.

This records visual approval and canonical art direction. App integration, a matching closed state, separate-lid animation and device acceptance are not completed by this package. Repository decision-log registration is part of the implementation handoff.
'''
(pack/'APPROVAL.md').write_text(approval)
readme = '''# Canonical loot casket v1

Owner-approved art for Ironroad's loot presentation. Open README and prompt-back.md when handing this package to an implementation agent.

- `masters/`: the two 1254 x 1254 RGBA originals, copied without alteration.
- `exports/<pixels>/`: 64, 96, 128, 192, 256, 384, 512, 768 and 1024 px square PNG pairs.
- `comparison.png`: the approved pair on a dark background.
- `size-review.png`: native-pixel review of the 64, 96, 128, 192, 256 and 384 px pairs.
- `manifest.json`: approval status, checksums, dimensions, alpha checks and shared-body verification.
- `provenance/`: generation prompts, exact-body mask, compositing recipe and verification evidence.
- `prompt-back.md`: implementation handoff.

Keep the entire square canvas, including transparent margins. Both states use the same canvas registration. The hanging brass buckle, grain and ironwork are canonical. The earlier base with a central round rivet is superseded.

The 1254 px masters are the source of truth. Exports use Lanczos resampling of premultiplied RGBA directly from the masters, which preserves soft transparency without dark edge fringes. Never upscale a smaller export or generate a fresh body for another size. At reduced sizes, filtering blends pixels near the lid/glow boundary; the safely interior shared body is verified identical in every pair.

Possible uses: 64-128 px for compact thumbnails; 192-384 px for reward cards; 512-768 px for larger panels; 1024-1254 px for full-screen art and future derivatives. These are options, not device-qualified prescriptions. Choose the raster size from actual displayed points times display scale. No iOS @2x/@3x assignment is implied.

Only open and lidless lit states are included. A matching closed state and separate animated lid remain future work. Runtime names are retained for the brief's resolver compatibility, even though this is now the general loot-casket art authority.

Read APPROVAL.md for owner provenance. No app assets were changed in the art chat. The repository art validator passed against the existing checkout; that check does not establish runtime acceptance of this external package. Preserve this canonical package and the parent archive's generation history.
'''
(pack/'README.md').write_text(readme)
mask = Image.open(root/'shared-body-mask.png').convert('L')
checks=[]
for size in sizes+[1254]:
    paths=[pack/('masters' if size==1254 else f'exports/{size}')/name for name in names]
    ims=[Image.open(path).convert('RGBA') for path in paths]
    safe = mask if size==1254 else mask.resize((size,size),Image.Resampling.NEAREST).filter(ImageFilter.MinFilter(11))
    diff=ImageChops.difference(*ims)
    assert all(ImageChops.multiply(channel,safe).getbbox() is None for channel in diff.split()),size
    checks.append({'size':size,'identical_shared_interior_pixels':safe.histogram()[255],'differing_pixels':0,'boundary_exclusion':'none' if size==1254 else '5 px erosion to exclude resampling across the lid/glow boundary'})
assets=[]
for folder in [pack/'masters',pack/'exports']:
    for path in sorted(folder.rglob('*.png')):
        im=Image.open(path);a=im.getchannel('A');hist=a.histogram()
        assert im.mode=='RGBA' and hist[0]>0 and sum(hist[1:255])>0
        assert all(a.getpixel(point)==0 for point in [(0,0),(im.width-1,0),(0,im.height-1),(im.width-1,im.height-1)])
        assets.append({'path':str(path.relative_to(pack)),'size':im.size,'mode':im.mode,'bytes':path.stat().st_size,'sha256':hashlib.sha256(path.read_bytes()).hexdigest(),'transparent_pixels':hist[0],'partial_alpha_pixels':sum(hist[1:255])})
manifest={'name':'Ironroad canonical loot casket','version':1,'status':'owner-approved visual canonical; runtime integration pending','approval':'APPROVAL.md','created_utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),'owner_session':'01a0e8da-9cb3-7d90-99a2-2d0bd561d069','source_archive':str(root),'master_size':1254,'export_sizes':sizes,'resampling':'Pillow RGBa premultiplied alpha LANCZOS, directly from masters','assets':assets,'shared_body_verification':checks,'preservation':'Durable canonical artwork and provenance; do not expire as disposable scratch','next_action':'Implementation chat registers repository decision and integrates under normal roadmap/PR workflow'}
(pack/'manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
board=Image.new('RGB',(1440,800),'#141109');d=ImageDraw.Draw(board)
try:
    font=ImageFont.truetype('/System/Library/Fonts/Supplemental/Arial.ttf',22)
except OSError:
    font=ImageFont.load_default()
d.text((24,18),'CANONICAL LOOT CASKET / SIZE REVIEW',font=font,fill='#f2e6c9')
for size,x,y in [(64,24,80),(96,260,80),(128,540,80),(192,850,80),(256,24,340),(384,600,340)]:
    d.text((x,y),f'{size} px / native pixels',font=font,fill='#ffe93f')
    for index,name in enumerate(names):
        im=Image.open(pack/'exports'/str(size)/name)
        # For the two largest pair rows use the available board width.
        board.paste(im,(x+index*(size+8),y+35),im)
board.save(pack/'size-review.png')
shutil.copy2(Path(__file__),pack/'provenance'/'build_canonical_pack.py')
zip_path=root/'canonical-loot-casket-v1.zip'
with zipfile.ZipFile(zip_path,'w',zipfile.ZIP_DEFLATED) as archive:
    for path in sorted(pack.rglob('*')):
        if path.is_file(): archive.write(path,path.relative_to(root))
print(json.dumps({'png_assets':len(assets),'verified_pairs':len(checks),'package_bytes':sum(p.stat().st_size for p in pack.rglob('*') if p.is_file()),'zip_bytes':zip_path.stat().st_size,'path':str(pack)}))
