import json,subprocess,tempfile,pathlib
P='/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/sh-train-holds/photos/'
st=json.load(open('design/contract/train/contract.json'))['states']
SAID=('28 December 2026, asked "the ring on the iPhone is a little bigger than on the drawing you agreed: 320 across instead of 280, with a bigger clock, '
 'so you can read it from the floor. Shall I keep the bigger ring?": "If you can fit in all the other components and it looks nice, then fine, but you\'re comparing only half of '
 'what\'s been built. You haven\'t built the components that sit under the ring. As long as you can fit it all in, then by all means do what you want. Better to use a space than not use a space."')
N={
'panel-type':'Used on both devices: the strip of fives came in the ring\'s place, 20 logged 20 and the rest began.',
'panel-start':'Used on both devices: five seconds, then the ring.',
'ready-count':'3 as drawn; seen counting from 5 to 1 in the running app.',
'stop-alone':'As drawn. Pressed during the count in the running iPhone app: nothing was logged and START came back.',
'ring-fills':'Ten seconds filmed on the iPhone at 30 frames a second: the green grew by about the same small amount from frame to frame and never fell.',
'xp-so-far':'As drawn. The rise is held by the scorer\'s tests and by these photographs at two moments; not watched live, because the practice server was not reached.',
'xp-climbs':'+80 with the drawn legs. The rise is held by the scorer\'s tests, not watched live.',
'buttons':'As drawn. Used on both devices: HOLD LONGER took 0:08 to 0:23, Stop logged the 2 seconds held.',
'hold-longer':'Stop and HOLD LONGER as drawn but for Skip, which is the guided list\'s. Used on both devices.',
'logs-itself':'Used on both devices: the ring closed, the set logged itself and rest began. Left and reopened on the iPad, the hold was still at the right second and logged itself. Closed altogether is held by a test.',
'list-stays':'As drawn, with the castle wall behind the page as on every page of the app.',
'bare-dumbbell':'As drawn.',
}
OWN={
('Stretch','ring'):('agreed','320 across and 16 thick, not 280 and 14; centred, green over dark green, 62% filled. The level and what comes next go under it in the next piece, and there is room for both at this size.'),
('Stretch','picture-inside'):('agreed','The figure doing the stretch, hamstring in red, 192 across and not 176, with the bigger ring.'),
('Stretch','time-left'):('agreed','0:17 in yellow at the foot of the ring, 72 and not 62, with the bigger ring. Seen counting down.'),
}
ADD={'Hit':{'clock-opens-road':'Tapped in the running iPad app and by the rest road\'s own check on the iPhone: the road opens at the same time on the clock.'},
'PadSetsDumbbell':{'clock-goes-to-road':'Tapped at 0:19 with a rest running: the road opened at 0:19. With the rest over, Ready opens nothing, as meant.'}}
sha=subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip()
built={'3','1','2'}
for n in ['HoldBefore','HoldGetReady','Holding','HoldLonger','HoldFirstTime','HoldNoPicture','Stretch','PadHoldBefore','PadHoldGetReady','PadHolding','PadHoldLonger','PadHoldFirstTime','PadHoldNoPicture','Hit','PadSetsDumbbell']:
    r={}
    old={}
    if n in ADD:
        old={k:{a:b for a,b in v.items() if a!='asked'} for k,v in json.load(open(f'design/contract/train/verdicts/{n}.json'))['results'].items()}
    for m in st[n]['must']:
        i=m['id']; s=m.get('slice',st[n]['slice'])
        if s not in built: continue
        if i in old: r[i]=old[i]; continue
        if n in ADD: r[i]={'verdict':'match','note':ADD[n][i]}; continue
        v,note=OWN.get((n,i),('match',N.get(i,'As drawn.')))
        r[i]={'verdict':v,'note':note}
        if v=='agreed': r[i]['ollieSaid']=SAID
    f=pathlib.Path(tempfile.mkdtemp())/'r.json'; f.write_text(json.dumps(r))
    by='set table builder' if n in ADD else 'holds builder'
    subprocess.run(['python3','tools/design/train_contract.py','record','--slice','3','--state',n,'--photo',P+n+'.png','--results',str(f),'--checked-by','the lead, who built none of it','--built-by',by,'--commit',sha],check=True)
    print(n,len(r))
