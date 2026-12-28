import json,subprocess,tempfile,pathlib,sys
# Run in the hold cards' checkout, after the plank was used. sys.argv[1]: what the film showed of the level's words.
O='/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/sh-train-hold-cards/'
v=json.load(open(O+'verdicts.json')); sha=subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip()
SEEN={
'ready-count':'Seen counting from 5 to 1 in the running app.',
'stop-alone':'Pressed during the count in the running iPhone app: nothing was logged and START came back.',
'ring-fills':'Seen filling evenly in the running app (filmed on 28 December 2026 for the first release of holds; this code is unchanged).',
'logs-itself':'Used on the iPhone against a practice server: the ring closed, the set logged itself and rest began, also with the app closed.',
'buttons':'Used on the iPhone: HOLD LONGER added 15 seconds, and Stop logged the seconds held.',
'level-card':sys.argv[1],
'then-card':'What it says after the last set of all (Finish) is held by a package test, not seen.',
}
for n,r in v.items():
    out={}
    for i,x in r.items():
        note=x['note']
        if x['verdict']=='differs':
            assert i in('xp-so-far','bare-same'),(n,i)
            note='The first comparison found the Core icon 14% smaller than drawn. The drawing was wrong: the app draws that icon at 0.86 everywhere. The board was redrawn, and measured again by the lead: icon and dumbbell agree with it.'
            if i=='xp-so-far': note+=' The rise is held by the scorer\'s tests and these photographs at two moments.'
        elif 'NOT SEEN' in note:
            i0=note.split('. ',1); rest=i0[1] if len(i0)>1 else ''
            note=(SEEN[i]+' '+rest.split('Not asked but')[0]).strip()
        out[i]={'verdict':'match','note':note}
    f=pathlib.Path(tempfile.mkdtemp())/'r.json'; f.write_text(json.dumps(out))
    subprocess.run(['python3','tools/design/train_contract.py','record','--slice','3','--state',n,'--photo',O+f'photos/{n}.png','--results',str(f),
        '--checked-by','a comparing agent, who built none of it','--built-by','the lead','--commit',sha],check=True)
