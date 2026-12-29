#!/usr/bin/env python3
"""Embed art, references and the already browser-validated font into the master."""
from pathlib import Path
import base64, hashlib, json, math, re, sys
ROOT=Path(__file__).resolve().parents[2]
SOURCE=ROOT/'design/concepts/watch/watch-master.source.html'
OUT=SOURCE.with_name('watch-master.html')
CAT=ROOT/'app/sources/Shared/SkillAssets.xcassets'
def uri(p):
 return 'data:image/png;base64,'+base64.b64encode(p.read_bytes()).decode()
assets,provenance={},{}
for folder in sorted(list(CAT.rglob('*.imageset')) + list((ROOT/'app/sources/Shared/SkillIcons.xcassets').rglob('*.imageset'))):
 files=sorted(folder.glob('*.png'),key=lambda p:('@3x' in p.name,'@2x' in p.name,p.name),reverse=True)
 if files:
  assets[folder.stem]=uri(files[0]);provenance[folder.stem]=str(files[0].relative_to(ROOT))
for key,path in [('brand',CAT/'WatchAppIcon.appiconset/WatchAppIcon.png'),('character',ROOT/'design/concepts/watch/art/2026-09-09-paper-doll-mace.png'),('HitPointsHeart',ROOT/'design/concepts/watch/art/2026-09-09-hit-points-heart.png')]:
 assets[key]=uri(path);provenance[key]=str(path.relative_to(ROOT))
refs_root=ROOT/'design/concepts/watch/2026-09-09-reference-contract'
for p in sorted((refs_root/'existing-native').glob('*.png')):
 assets['capture-'+p.stem]=uri(p);provenance['capture-'+p.stem]=str(p.relative_to(ROOT))+' — integration bb043bb'
refs=json.loads((refs_root/'references.json').read_text())['references']
for ref in refs:
 p=refs_root/ref['path']
 assert hashlib.sha256(p.read_bytes()).hexdigest()==ref['sha256']
 ref['data']=uri(p)
review_root=ROOT/'design/concepts/watch/2026-09-09-review-02'
review_refs=json.loads((review_root/'references.json').read_text())['references']
for ref in review_refs:
 p=review_root/ref['path'];assert hashlib.sha256(p.read_bytes()).hexdigest()==ref['sha256'];ref['data']=uri(p)
nav=(ROOT/'design/concepts/navigation/2026-09-08-tab-panels-v2.html').read_text()
# Reuse the corrected browser font; never modify the native source TTF.
font=re.search(r'data:font/ttf;base64,[A-Za-z0-9+/=]+',nav).group(0)
curve=[0,0];running=0
for level in range(2,101):
 n=level-1;running+=math.floor(n+300*2**(n/7));curve.append(math.floor(running/4))
assert (curve[30],curve[31],curve[99])==(13363,14833,13034431)
skills=['Chest','Back','Shoulders','Biceps','Triceps','Forearms','Quads','Hamstrings','Glutes','Calves','Core','Endurance','Conditioning','Flexibility','Prayer']
needed={'Skill'+s for s in skills}|{'brand','character','NavHome','NavSkills','NavInventory','NavEquipment','NavQuests','NavMap','NavLog','NavSettings','RecoveryEnergyBoot','RecoverySleepMoon','EquipmentIronboundBarbell'}
needed|={k for k in assets if k.startswith('capture-')}
needed|={'HitPointsHeart'}
needed|={'Equipment'+s for s in ['Head','Body','Legs','Feet','Hands','Cape','Weapon','Shield']}
assert needed<=assets.keys(),needed-assets.keys()
data=dict(assets={k:v for k,v in assets.items() if k in needed},references=refs,reviewReferences=review_refs,provenance={k:v for k,v in provenance.items() if k in needed},curve=curve,fixtureNotice='Illustrative visual fixture; not a live account or captured Hevy workout')
html=SOURCE.read_text().replace('__FONT__',font).replace('__DATA__',json.dumps(data,ensure_ascii=False,separators=(',',':')))
if '--check' in sys.argv:
 if not OUT.exists() or OUT.read_text()!=html: raise SystemExit('Master is stale: run python3 tools/design/build_watch_master.py')
 print('Master reproducible; 20 reference hashes, embedded asset set and curve validated.')
else:
 OUT.write_text(html);print(f'Wrote {OUT.relative_to(ROOT)} ({OUT.stat().st_size:,} bytes, {len(data["assets"])} embedded images)')
