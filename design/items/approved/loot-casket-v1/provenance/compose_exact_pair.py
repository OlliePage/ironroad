from pathlib import Path
from PIL import Image, ImageDraw, ImageFont, ImageChops
import hashlib, json

root = Path(__file__).resolve().parent
master = Image.open(root / 'RoadwardenCasketOpenLit.png').convert('RGBA')
candidate = Image.open(root / 'RoadwardenCasketBaseLit-matched-v3.png').convert('RGBA')
assert master.size == candidate.size == (1254, 1254)
# The upper boundary follows the rear rim. The separate hinge polygons retain
# the master's hardware without retaining the raised lid behind it.
mask = Image.new('L', master.size)
d = ImageDraw.Draw(mask)
d.polygon([(0,632),(109,598),(429,516),(540,534),(1047,638),
           (1128,643),(1253,655),(1253,1253),(0,1253)], fill=255)
d.polygon([(431,507),(433,492),(438,482),(449,476),(460,478),
           (522,488),(534,495),(536,506),(532,522),(525,533),(435,518)], fill=255)
d.polygon([(940,608),(943,594),(950,583),(960,577),(971,579),
           (1026,591),(1038,598),(1037,610),(1038,625),(1028,634),(942,619)], fill=255)
result = candidate.copy()
result.paste(master, (0,0), mask)
result.save(root / 'RoadwardenCasketBaseLit-exact.png')
mask.save(root / 'shared-body-mask.png')
diff = ImageChops.difference(master, result)
for channel in diff.split():
    assert ImageChops.multiply(channel, mask).getbbox() is None
selected = mask.histogram()[255]
report = {'master':'RoadwardenCasketOpenLit.png',
          'lidless':'RoadwardenCasketBaseLit-exact.png',
          'method':'Binary mask copies master RGBA pixels unchanged; generated lidless upper glow retained.',
          'identical_shared_pixels':selected,'differing_shared_pixels':0,
          'mask':'shared-body-mask.png','size':[1254,1254],
          'scope':'Shared body, wood grain, front buckle, ironwork and retained hinge regions. Upper glow differs; raised lid removed.',
          'runtime_acceptance':'Not integrated; existing separate lid animation requires alignment review.',
          'sha256':hashlib.sha256((root/'RoadwardenCasketBaseLit-exact.png').read_bytes()).hexdigest()}
(root / 'exact-pair-verification.json').write_text(json.dumps(report,indent=2)+'\n')
# A faithful comparison board: no generative redraw or rescaling of either sprite.
board = Image.new('RGB',(2590,1420),'#141109')
draw = ImageDraw.Draw(board)
try:
    title = ImageFont.truetype('/System/Library/Fonts/Supplemental/Arial.ttf',36)
    small = ImageFont.truetype('/System/Library/Fonts/Supplemental/Arial.ttf',25)
except OSError:
    title=small=ImageFont.load_default()
draw.text((30,20),'IRONROAD  /  THE SAME CASKET',font=title,fill='#f2e6c9')
draw.text((30,76),'WITH LID',font=small,fill='#ffe93f')
draw.text((1320,76),'WITHOUT LID',font=small,fill='#ffe93f')
for x,im in [(25,master),(1311,result)]:
    board.paste(im,(x,112),im)
draw.text((30,1380),'Shared body copied pixel for pixel: same grain, buckle and ironwork.',font=small,fill='#c7b897')
board.save(root/'matched-caskets-comparison.png')
print(json.dumps(report,indent=2))
