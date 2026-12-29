#!/usr/bin/env python3
"""Deterministic production export of approved Roadwarden sources; no repainting.

Usage: python export.py <source-pack-directory>
Source originals stay in the durable art library; hashes make export provenance explicit.
"""
import hashlib
import json
import sys
from pathlib import Path
from PIL import Image, ImageCms

ROOT = Path(__file__).resolve().parents[3]
CATALOG = ROOT / 'app/sources/iOS/RoadwardenAssets.xcassets'
OUTPUT = ROOT / 'design/concepts/random-events/roadwarden-2026-09-24'
MAPPING = {
    'road': 'RoadwardenRoad', 'road-foreground': 'RoadwardenRoadForeground', 'character': 'RoadwardenCharacter',
    'farewell': 'RoadwardenFarewell', 'farewell-character': 'RoadwardenFarewellCharacter', 'parchment': 'RoadwardenParchment',
    'boots': 'RoadwardenBoots', 'casket-closed': 'RoadwardenCasketClosed',
    'casket-open': 'RoadwardenCasketOpen',
    **{f'lamp-{g}': f'RoadwardenLamp{g.title()}' for g in ['lesser','standard','greater','radiant']},
}

def export(source_root):
    srgb = ImageCms.ImageCmsProfile(ImageCms.createProfile('sRGB')).tobytes()
    entries = []
    for slug, name in MAPPING.items():
        source = source_root / 'art' / f'{slug}.png'
        im = Image.open(source).convert('RGBA')
        profile = Image.open(source).info.get('icc_profile')
        if profile:
            import io
            im = ImageCms.profileToProfile(im, ImageCms.ImageCmsProfile(io.BytesIO(profile)),
                                          ImageCms.createProfile('sRGB'), outputMode='RGBA')
        folder = CATALOG / f'{name}.imageset'; folder.mkdir(parents=True, exist_ok=True)
        im.save(folder / f'{name}.png', icc_profile=srgb, optimize=True)
        (folder / 'Contents.json').write_text(json.dumps({'images':[{'filename':f'{name}.png','idiom':'universal'}],
            'info':{'author':'xcode','version':1}, 'properties':{'preserves-vector-representation':False}},indent=2)+'\n')
        entry={'asset':name,'source':str(source),'source_sha256':hashlib.sha256(source.read_bytes()).hexdigest(),
               'pixels':list(im.size),'color_space':'sRGB',
               'profile_rule':'Converted existing ICC; untagged generated sources interpreted as sRGB',
               'export_sha256':hashlib.sha256((folder/f'{name}.png').read_bytes()).hexdigest()}
        if slug.startswith('lamp-') or slug == 'boots':
            iconname=name+'Icon'; iconfolder=CATALOG/f'{iconname}.imageset'; iconfolder.mkdir(parents=True,exist_ok=True)
            # Tight alpha bounds with a consistent eight-percent canvas margin.
            box=im.getchannel('A').getbbox(); crop=im.crop(box)
            variants=[]
            for scale in [1,2,3]:
                px=48*scale; content=crop.copy(); content.thumbnail((round(px*.84),round(px*.84)),Image.Resampling.LANCZOS)
                canvas=Image.new('RGBA',(px,px)); canvas.alpha_composite(content,((px-content.width)//2,(px-content.height)//2))
                filename=f'{iconname}@{scale}x.png'; canvas.save(iconfolder/filename,icc_profile=srgb,optimize=True)
                variants.append({'filename':filename,'idiom':'universal','scale':f'{scale}x'})
            (iconfolder/'Contents.json').write_text(json.dumps({'images':variants,'info':{'author':'xcode','version':1}},indent=2)+'\n')
            entry['icon']={'asset':iconname,'sizes':[48,96,144],'alpha_bounds':list(box),'content_fraction':.84}
        prompt=source_root/'prompts'/f'{slug}.prompt.txt'
        if prompt.exists(): (OUTPUT/f'{slug}.prompt.txt').write_bytes(prompt.read_bytes())
        entries.append(entry)
    (OUTPUT/'exports.json').write_text(json.dumps({'version':1,'handedness':'Staff RIGHT; farewell wave LEFT, anatomical sides','entries':entries},indent=2)+'\n')
    print(f'Exported {len(entries)} sRGB hero assets plus five 48/96/144 icon families')

if __name__ == '__main__':
    OUTPUT.mkdir(parents=True,exist_ok=True)
    export(Path(sys.argv[1]).resolve())
