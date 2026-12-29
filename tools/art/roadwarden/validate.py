#!/usr/bin/env python3
"""Validate actual delivered pixel/color/alpha/size contracts, not design approval."""
import hashlib,json
from pathlib import Path
from PIL import Image,ImageCms
import io
ROOT=Path(__file__).resolve().parents[3]
CATALOG=ROOT/'app/sources/iOS/RoadwardenAssets.xcassets'
manifest=json.loads((ROOT/'design/concepts/random-events/roadwarden-2026-09-24/exports.json').read_text())
count=0
for entry in manifest['entries']:
    name=entry['asset']; p=CATALOG/f'{name}.imageset'/f'{name}.png'
    assert hashlib.sha256(p.read_bytes()).hexdigest()==entry['export_sha256'],p
    im=Image.open(p)
    assert list(im.size)==entry['pixels'] and im.mode=='RGBA',p
    assert 'srgb' in ImageCms.getProfileDescription(ImageCms.ImageCmsProfile(io.BytesIO(im.info['icc_profile']))).lower(),p
    if name in ('RoadwardenCharacter','RoadwardenFarewellCharacter','RoadwardenCasketClosed','RoadwardenCasketOpen') or name.startswith('RoadwardenLamp') or name=='RoadwardenBoots':
        lo,hi=im.getchannel('A').getextrema(); assert lo==0 and hi>240,p
    if 'icon' in entry:
        icon=entry['icon']['asset']
        for scale in [1,2,3]:
            p=CATALOG/f'{icon}.imageset'/f'{icon}@{scale}x.png'; im=Image.open(p)
            assert im.size==(48*scale,48*scale),p
            a=im.getchannel('A'); bounds=a.getbbox()
            assert bounds and min(bounds[0],bounds[1],im.width-bounds[2],im.height-bounds[3])>=3*scale,p
            assert im.info.get('icc_profile'),p
            count+=1
    count+=1
assert len({e['export_sha256'] for e in manifest['entries'] if e['asset'].startswith('RoadwardenLamp')})==4
print(f'PASS: {count} sRGB exports; four distinct lamp sources; real alpha; 48/96/144 icon padding')
