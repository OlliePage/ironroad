#!/usr/bin/env python3
"""Assembles the artboards. frag/<Name>.html = one page's own markup, first line a JSON comment:
<!--{"tab":"skills","title":"Skills","w":1376,"h":1032,"shell":"rail|none","label":"...","res":["84","49","62","2,547"],"badge":"3","backdrop":"gate|none"}-->"""
import json,re,sys,os,glob
S=os.path.dirname(os.path.abspath(__file__)); P=S+'/canvas/project'
URL=json.load(open(S+'/urls.json')) if os.path.exists(S+'/urls.json') else {}
TOP=[('skills','NavSkills','Skills'),('quests','NavQuests','Challenges'),('inventory','NavInventory','Inventory'),('equipment','NavEquipment','Equipment'),('wiki','NavWiki','Wiki')]
BOT=[('map','NavMap','Map'),('home','NavHome','Home'),('log','NavLog','Log'),('settings','NavSettings','Settings')]
LINK={'skills':'Skills','quests':'Challenges','inventory':'Inventory','equipment':'Equipment','wiki':'Wiki','home':'Main','log':'Log','settings':'Settings'}
def rail(tab,h,dot):
    th=86 if h>=1000 else 78
    def one(k,i,l):
        cls='tab'+(' on' if k==tab else '')+(' off' if k=='map' else '')
        d='<span class="dot"></span>' if k=='quests' and dot else ''
        inner=f'<img class="px" src="img/{i}.png" alt="">{d}<span>{l.upper()}</span>'
        return f'<a class="{cls}" href="{LINK[k]}.dc.html">{inner}</a>' if k in LINK else f'<div class="{cls}">{inner}</div>'
    out=''.join(one(*t) for t in TOP)+'<div class="gap"></div>'+''.join(one(*t) for t in BOT)
    keys=[t[0] for t in TOP]; bk=[t[0] for t in BOT]
    y=None
    if tab in keys: y=29+keys.index(tab)*th
    elif tab in bk: y=h-9-(len(bk)-bk.index(tab))*th
    neck='' if y is None else f'<div class="tabline" style="top:{y}px;height:{th}px"></div><div class="neck" style="top:{y+(th-38)//2}px"></div>'
    return f'<nav class="rail{" compact" if th==78 else ""}">{out}</nav>'+neck
def res(v):
    ic=['WatchHitPoints','EquipmentWeapon','RecoveryEnergyBoot','KineticCoin']
    return '<div class="res">'+''.join(f'<span><img class="px" src="img/{i}.png" alt=""{" style=mix-blend-mode:screen" if n==0 else ""}><b>{x}</b></span>' for n,(i,x) in enumerate(zip(ic,v)))+'</div>'
BELL='<svg width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linejoin="round" aria-hidden="true"><path d="M6 10a6 6 0 0 1 12 0c0 5 2 6.500 2 7.500H4C4 16.500 6 15 6 10zM10 20.500a2.200 2.200 0 0 0 4 0"/></svg>'
from html.parser import HTMLParser
class Tags(HTMLParser):
    VOID={'img','br','hr','input','meta','link','path','rect','circle','line','polyline','polygon','ellipse','stop','use'}
    def __init__(s): super().__init__(); s.o=[]; s.bad=[]
    def handle_starttag(s,t,a):
        if t not in s.VOID: s.o.append((t,s.getpos()[0]))
    def handle_startendtag(s,t,a): pass
    def handle_endtag(s,t):
        if t in s.VOID: return
        if s.o and s.o[-1][0]==t: s.o.pop()
        else: s.bad.append(f'</{t}> on line {s.getpos()[0]} closes '+(f'<{s.o[-1][0]}> from line {s.o[-1][1]}' if s.o else 'nothing')); [s.o.pop() for _ in range(1) if any(x[0]==t for x in s.o)]
def build(f):
    s=open(f).read(); m=json.loads(re.match(r'<!--(\{.*?\})-->',s,re.S).group(1)); b=s[s.index('-->')+3:].strip()
    # [[i Name size]] picture   [[lv 55 55]] level   [[sk Chest 55 55 40 64 20]] skill tile: name now base percent picture nameSize   [[bar 40]]   [[chev]]
    b=re.sub(r'\[\[i (\S+) (\d+)(?: (\d+))?\]\]',lambda m:f'<img class="px" src="img/{m[1]}.{"jpg" if os.path.exists(P+"/img/"+m[1]+".jpg") else "png"}" alt="" style="width:{m[2]}px;height:{m[3] or m[2]}px">',b)
    b=re.sub(r'\[\[lv (\S+) (\S+)(?: (\d+))?\]\]',lambda m:f'<span class="lv"{f" style=font-size:{m[3]}px" if m[3] else ""}><b>{m[1]}</b><i></i><b>{m[2]}</b></span>',b)
    b=re.sub(r'\[\[bar (\d+)\]\]',lambda m:f'<div class="bar"><i style="width:{m[1]}%"></i></div>',b)
    b=b.replace('[[pencil]]','<svg width="22" height="22" viewBox="0 0 22 22" aria-hidden="true"><path d="M3 19l1-5L15 3l4 4L8 18z" fill="none" stroke="#F2E6C9" stroke-width="2"/><path d="M12.5 5.5l4 4" stroke="#F2E6C9" stroke-width="2"/></svg>')
    b=b.replace('[[chev]]','<span class="chev"></span>')
    b=re.sub(r'\[\[sk (\S+) (\d+) (\d+) (\d+) (\d+) (\d+)(?: (\S+))?\]\]',lambda m:f'<a class="sk {(m[7] or "").replace(","," ")}" href="Skills.dc.html"><span class="nm" style="font-size:{m[6]}px">{m[1]}</span><img class="px pic" src="img/Skill{m[1]}.png" alt="" style="width:{m[5]}px;height:{m[5]}px"><span class="lv" style="font-size:{max(20,int(m[6])+4)}px"><b>{m[2]}</b><i></i><b>{m[3]}</b></span><span class="ln"><i style="width:{m[4]}%"></i></span></a>',b)
    name=os.path.basename(f)[:-5]; w,h=m.get('w',1376),m.get('h',1032)
    css=''
    mm=re.match(r'<style>(.*?)</style>',b,re.S)
    if mm: css=mm.group(1); b=b[mm.end():].strip()
    if m.get('shell','rail')=='rail':
        badge=f'<span class="badge">{m["badge"]}</span>' if m.get('badge') else ''
        # the bell lives on Home and the Log only (Ollie, 13 Sep 2026)
        bell=f'<a class="bell" href="Notifications.dc.html" aria-label="Notifications">{BELL}{badge}</a>' if m.get('tab') in ('home','log') else ''
        body=(f'<div class="gate"></div>{rail(m.get("tab"),h,m.get("dot"))}<main class="page"><div class="head"><h1>{m["title"]}</h1>{m.get("headExtra","")}<span class="sp"></span>'
              f'{res(m.get("res",["84","49","62","2,547"]))}{bell}</div>{b}</main>')
    else: body=('<div class="gate"></div>' if m.get('backdrop')=='gate' else '')+b
    css=('body{margin:0}'+css)
    body=re.sub(r'>([^<]+)<',lambda m:'>'+re.sub(r'(?<=\d),(?=\d)|(?<=[A-Za-z]),(?= \d\d:)','<span class="cm"></span>',m.group(1))+'<',body)
    html=f'''<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>{m.get("label",m.get("title",name))}</title>
<script src="./support.js"></script>
<link rel="stylesheet" href="./kit.css">
</head>
<body>
<x-dc>
<helmet>
<style>
{css}
</style>
</helmet>
<div class="ir" style="width: {w}px; height: {h}px">
{body}
</div>
</x-dc>
<script type="text/x-dc" data-dc-script data-props='{{"$preview":{{"width":{w},"height":{h}}}}}'>
class Component extends DCLogic {{
renderVals() {{ return {{}}; }}
}}
</script>
</body>
</html>
'''
    p=Tags(); p.feed(b); w0=p.bad[:3]+[f'<{t}> from line {l} never closed' for t,l in p.o[:3]]
    if w0: print('!!',name,'broken markup:',w0)
    bad=[i for i in set(re.findall(r'img/([\w.]+)',html)) if not os.path.exists(P+'/img/'+i)]
    if bad: print('!!',name,'missing pictures:',bad)
    if '{{' in b: print('!!',name,'has a hole')
    open(f'{P}/{name}.dc.html','w').write(html); return name,m
if __name__=='__main__':
    fs=[f'{S}/frag/{a}.html' for a in sys.argv[1:]] or sorted(glob.glob(S+'/frag/*.html'))
    meta={}
    for f in fs:
        try: n,m=build(f); meta[n]=m
        except Exception as e: print('!!',f,repr(e))
    print('built',len(meta))
