#!/usr/bin/env python3
"""publish.py: finished pages -> picture artboards with real links, in out/project/. Order and rows come from layout.json."""
import json,os,subprocess,sys,re,html,datetime
S=os.path.dirname(os.path.abspath(__file__)); O=S+'/out/project'; os.makedirs(O+'/screens',exist_ok=True); os.makedirs(S+'/hi',exist_ok=True)
L=json.load(open(S+'/layout.json')); names=[n for p in L['pages'] for r in p[2] for n in r[1]]
assert len(names)==len(set(names))
fr={os.path.basename(f)[:-5] for f in __import__('glob').glob(S+'/frag/*.html')}; print('not on the canvas:',sorted(fr-set(names)),'missing:',sorted(set(names)-fr))
names=[n for n in names if n in fr]
only=sys.argv[1:] or names
subprocess.run(['python3','build.py',*only],cwd=S,check=True)
ps=[subprocess.Popen(['./snap2','canvas/project','hi','2',*only[i::4]],cwd=S,stdout=subprocess.PIPE,text=True) for i in range(4) if only[i::4]]
print('\n'.join(l for p in ps for l in p.communicate()[0].splitlines() if 'no faults found' not in l))
meta={n:json.loads(re.match(r'<!--(\{.*?\})-->',open(f'{S}/frag/{n}.html').read(),re.S).group(1)) for n in names}
for n in only:
    m=meta[n]; w,h=m.get('w',1376),m.get('h',1032)
    subprocess.run(['sips','-s','format','jpeg','-s','formatOptions','80',f'{S}/hi/{n}.png','--out',f'{O}/screens/{n}.jpg'],check=True,capture_output=True)
    seen=[]; 
    for a in json.load(open(f'{S}/hi/{n}.json')):
        t=a[0][:-8]
        if t in names and t!=n: seen.append(a)
    label=html.escape(m.get('label') or m.get('title') or n)
    links=''.join(f'<a href="{a[0]}" aria-label="{html.escape(a[5],quote=True) or a[0][:-8]}" style="position: absolute; left: {a[1]}px; top: {a[2]}px; width: {a[3]}px; height: {a[4]}px"></a>\n' for a in seen)
    open(f'{O}/{n}.dc.html','w').write(f'''<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>{label}</title>
<script src="./support.js"></script>
</head>
<body>
<x-dc>
<helmet>
<style>
body {{ margin: 0; background: #141109; }}
</style>
</helmet>
<div style="position: relative; width: {w}px; height: {h}px; overflow: hidden; background: #141109">
<img src="screens/{n}.jpg" alt="{label}" style="display: block; width: {w}px; height: {h}px">
{links}</div>
</x-dc>
<script type="text/x-dc" data-dc-script data-props=\'{{"$preview":{{"width":{w},"height":{h}}}}}\'>
class Component extends DCLogic {{
renderVals() {{ return {{}}; }}
}}
</script>
</body>
</html>
''')
boards={}; notes={}; order=[]
for pid,pname,rows in L['pages']:
    y=0
    for i,(title,pages) in enumerate(rows):
        pages=[n for n in pages if n in names]
        if not pages: continue
        W=sum(meta[n].get('w',1376)+80 for n in pages)-80
        if title: notes[f'{pid}-{i}']={'x':0,'y':y,'text':title,'kind':'title1','maxW':max(W,1376),'page':pid}; y+=230
        x=0; mh=0
        for n in pages:
            m=meta[n]; w,h=m.get('w',1376),m.get('h',1032)
            boards[n+'.dc.html']={'x':x,'y':y,'w':w,'h':h,'title':m.get('label') or m.get('title'),'page':pid,'is_interactive':True}; order.append(n+'.dc.html'); x+=w+80; mh=max(mh,h)
        y+=mh+150
c={'v':3,'createdOnFiles':{'v':1,'at':L['at']},'title':'Ironroad on iPad','launch':{'view':'canvas','page':'start'},'pages':[{'id':p[0],'name':p[1]} for p in L['pages']],'boards':boards,'order':order,'notes':notes,'designSystems':[]}
json.dump(c,open(O+'/canvas.json','w'),indent=1,ensure_ascii=False)
print(len(order),'boards',sum(os.path.getsize(O+'/screens/'+f) for f in os.listdir(O+'/screens'))//1024,'KB')
