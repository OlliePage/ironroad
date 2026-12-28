(function(){
'use strict';
var W=402,H=874,PS=402/1024,BG='#141109',YEL='#FFE93F',CREAM='#F2E6C9',MUTED='#A89E7E';
var FW=[0.1875,0.1875,0.375,0.8125,0.5,0.75,0.75,0.1875,0.3125,0.3125,0.5,0.5625,0.1875,0.4375,0.1875,0.375,0.4375,0.3125,0.4375,0.4375,0.5,0.4375,0.4375,0.4375,0.4375,0.4375,0.1875,0.3125,0.4375,0.5,0.4375,0.5,0.8125,0.5,0.4375,0.4375,0.4375,0.4375,0.4375,0.4375,0.4375,0.3125,0.5,0.5,0.4375,0.625,0.5,0.5,0.4375,0.5625,0.4375,0.4375,0.4375,0.4375,0.4375,0.6875,0.5,0.4375,0.4375,0.375,0.375,0.375,0.5,0.5625,0.75,0.4375,0.4375,0.375,0.4375,0.4375,0.4375,0.4375,0.4375,0.1875,0.375,0.4375,0.1875,0.5625,0.4375,0.4375,0.4375,0.5,0.375,0.4375,0.375,0.4375,0.4375,0.5,0.4375,0.4375,0.4375,0.4375,0.1875,0.4375,0.6875];
var NAMES=['font','plate','hbody','hface','metal0','metal1','metal2','coin','kglow','pouch','sChest','sBack','sShoulders','sBiceps','sTriceps','sForearms','sQuads','sHamstrings','sGlutes'];
// The review fixture the app's own forge proof uses.
var WORK={total:46208,before:2875,balance:19,skills:[['Chest',3965],['Back',22856],['Shoulders',3884],['Biceps',1214],['Triceps',1832],['Forearms',1214],['Quads',1947],['Hamstrings',2060],['Glutes',7236]]};
var PER=4000;
var clamp=function(v,a,b){return v<a?a:v>b?b:v},lerp=function(a,b,t){return a+(b-a)*t};
var ease=function(t){t=clamp(t,0,1);return t*t*(3-2*t)},outC=function(t){t=clamp(t,0,1);return 1-Math.pow(1-t,3)},outBack=function(t){t=clamp(t,0,1);var c=1.9;return 1+(c+1)*Math.pow(t-1,3)+c*Math.pow(t-1,2)};
var fmt=function(n){return Math.round(n).toString().replace(/\B(?=(\d{3})+(?!\d))/g,',')};
function cv(w,h){var c=document.createElement('canvas');c.width=w;c.height=h;return c}
function tint(img,color,mode){var c=cv(img.width,img.height),x=c.getContext('2d');x.drawImage(img,0,0);x.globalCompositeOperation=mode||'source-atop';x.fillStyle=color;x.fillRect(0,0,c.width,c.height);if(mode&&mode!=='source-atop'){x.globalCompositeOperation='destination-in';x.drawImage(img,0,0)}return c}
function glow(stops,r){var c=cv(r*2,r*2),x=c.getContext('2d'),g=x.createRadialGradient(r,r,0,r,r,r);stops.forEach(function(s){g.addColorStop(s[0],s[1])});x.fillStyle=g;x.fillRect(0,0,r*2,r*2);return c}

var cache=null;
function load(urls){
  if(cache)return cache;
  cache=Promise.all(NAMES.map(function(n){return new Promise(function(ok,no){var tries=0;(function go(){var i=new Image();i.onload=function(){ok(i)};i.onerror=function(){if(++tries>4)no(new Error('missing picture '+n));else setTimeout(go,250*tries)};i.src=urls[n]})()})})).then(function(l){
    var A={};NAMES.forEach(function(n,i){A[n]=l[i]});
    // The room twice: as painted, and as it looks lit from the anvil.
    var p=A.plate,c=cv(p.width,p.height),x=c.getContext('2d');
    x.drawImage(p,0,0);x.globalCompositeOperation='multiply';x.fillStyle='#ffb867';x.fillRect(0,0,c.width,c.height);
    x.globalCompositeOperation='lighter';x.globalAlpha=.8;x.drawImage(c,0,0);x.globalAlpha=1;
    x.globalCompositeOperation='destination-in';
    x.save();x.translate(512,965);x.scale(1,.92);var g=x.createRadialGradient(0,0,20,0,0,640);
    g.addColorStop(0,'rgba(0,0,0,1)');g.addColorStop(.35,'rgba(0,0,0,.72)');g.addColorStop(.7,'rgba(0,0,0,.25)');g.addColorStop(1,'rgba(0,0,0,0)');
    x.fillStyle=g;x.fillRect(-800,-1200,1600,2400);x.restore();A.lit=c;
    ['metal0','metal1','metal2'].forEach(function(n){A[n+'h']=tint(A[n],'rgba(255,238,170,.78)');A[n+'c']=tint(A[n],'#8a5a26','multiply')});
    A.hdark=tint(A.hbody,'rgba(8,6,4,.62)');
    var hh=tint(A.hbody,'#ff9a35','multiply'),hx=hh.getContext('2d');hx.globalCompositeOperation='destination-in';var lg=hx.createLinearGradient(0,hh.height*.38,0,hh.height*.8);lg.addColorStop(0,'rgba(0,0,0,0)');lg.addColorStop(1,'rgba(0,0,0,1)');hx.fillStyle=lg;hx.fillRect(0,0,hh.width,hh.height);A.hhot=hh;
    A.fdark=tint(A.hface,'rgba(8,6,4,.45)');A.fhot=tint(A.hface,'rgba(255,190,90,.75)');
    A.coinh=tint(A.coin,'rgba(255,240,185,.9)');A.coinr=tint(A.coin,'#ff8a24','multiply');A.coine=tint(A.coin,'#8a5312');A.coind=tint(A.coin,'#5f370b');
    A.gHot=glow([[0,'rgba(255,250,225,1)'],[.18,'rgba(255,222,130,.85)'],[.45,'rgba(255,140,40,.32)'],[1,'rgba(255,90,10,0)']],96);
    A.gOr=glow([[0,'rgba(255,170,70,.8)'],[.4,'rgba(255,110,25,.3)'],[1,'rgba(255,70,0,0)']],96);
    A.gW=glow([[0,'rgba(255,255,245,1)'],[.3,'rgba(255,244,200,.8)'],[1,'rgba(255,200,100,0)']],96);
    A.gSm=glow([[0,'rgba(150,135,115,.5)'],[1,'rgba(120,105,90,0)']],64);
    A.gSh=glow([[0,'rgba(0,0,0,.85)'],[.5,'rgba(0,0,0,.45)'],[1,'rgba(0,0,0,0)']],96);
    return A});
  return cache}

/* ------------------------------------------------ sound, all synthesised */
function Sound(){this.on=false;this.c=null}
Sound.prototype={
 enable:function(v){this.on=v;if(v&&!this.c){var C=window.AudioContext||window.webkitAudioContext;if(!C)return;this.c=new C();var c=this.c;this.m=c.createDynamicsCompressor();this.g=c.createGain();this.g.gain.value=.75;this.g.connect(this.m);this.m.connect(c.destination);
   var n=c.createBuffer(1,c.sampleRate*1.5,c.sampleRate),d=n.getChannelData(0);for(var i=0;i<d.length;i++)d[i]=Math.random()*2-1;this.n=n;
   // a short stone room
   var r=c.createBuffer(2,c.sampleRate*1.3,c.sampleRate);for(var k=0;k<2;k++){var q=r.getChannelData(k);for(i=0;i<q.length;i++)q[i]=(Math.random()*2-1)*Math.pow(1-i/q.length,3.2)}
   this.rv=c.createConvolver();this.rv.buffer=r;var rg=c.createGain();rg.gain.value=.22;this.rv.connect(rg);rg.connect(this.g)}
   if(this.c&&v)this.c.resume()},
 tone:function(f,d,v,type,to,at){if(!this.on||!this.c)return;var c=this.c,t=c.currentTime+(at||0),o=c.createOscillator(),g=c.createGain();o.type=type||'sine';o.frequency.setValueAtTime(f,t);if(to)o.frequency.exponentialRampToValueAtTime(to,t+d);g.gain.setValueAtTime(0,t);g.gain.linearRampToValueAtTime(v,t+.002);g.gain.exponentialRampToValueAtTime(.0001,t+d);o.connect(g);g.connect(this.g);g.connect(this.rv);o.start(t);o.stop(t+d+.05)},
 noise:function(f,q,d,v,type,to,atk){if(!this.on||!this.c)return;var c=this.c,t=c.currentTime,s=c.createBufferSource(),b=c.createBiquadFilter(),g=c.createGain();s.buffer=this.n;s.loop=true;b.type=type||'bandpass';b.frequency.setValueAtTime(f,t);if(to)b.frequency.exponentialRampToValueAtTime(to,t+d);b.Q.value=q;g.gain.setValueAtTime(.0001,t);g.gain.linearRampToValueAtTime(v,t+(atk||.002));g.gain.exponentialRampToValueAtTime(.0001,t+d);s.connect(b);b.connect(g);g.connect(this.g);g.connect(this.rv);s.start(t,Math.random());s.stop(t+d+.05)},
 clang:function(p,muffle){var s=this,b=(520+Math.random()*24)*(1.12-p*.16);[[1,.30,1.5],[2.32,.22,1.15],[3.86,.17,.8],[5.41,.12,.5],[7.9,.07,.28],[10.3,.04,.18]].forEach(function(m){s.tone(b*m[0],m[2]*(muffle?.45:1)*(.6+p*.5),m[1]*(.35+p*.5),'sine')});this.tone(150,.28,.9*p,'sine',42);this.noise(3800,.6,.07,.7*p);this.noise(240,.7,.16,.9*p,'lowpass');},
 whoosh:function(p){this.noise(380,.8,.2,.16*p,'bandpass',1500,.12)},
 land:function(p){this.tone(190,.12,.35*p,'sine',70);this.noise(1500,.7,.16,.22*p,'bandpass',500)},
 coin:function(k){var b=2100*Math.pow(1.045,k%14);this.tone(b,.32,.12,'sine');this.tone(b*1.51,.24,.08,'sine');this.tone(b*2.63,.12,.04,'sine')},
 sizzle:function(d,v){this.noise(5200,.5,d,v,'highpass',3200,.05)},
 shine:function(){var s=this;[523,784,1047,1568].forEach(function(f,i){s.tone(f,1.1,.10,'triangle',0,i*.07)})},
 tick:function(k){this.tone(900+k*40,.03,.04,'square')}};

/* ------------------------------------------------------------- the forge */
function Forge(canvas,A,o){this.canvas=canvas;this.x=canvas.getContext('2d');this.A=A;this.o=o||{};this.concept=o.concept||1;this.sound=new Sound();this.onphase=o.onphase||function(){};this.dpr=o.dpr||Math.min(2.5,window.devicePixelRatio||2);canvas.width=W*this.dpr;canvas.height=H*this.dpr;this.reset()}
Forge.prototype={
feel:function(n,k,i,sh,d,at,o){if(!this.o.onfeel||this.mute)return;var v={n:n,k:k,i:clamp(i,0,1),s:sh,d:d||0,t:this.rt+(at||0),e:'flat'};for(var q in o)v[q]=o[q];this.o.onfeel(v)},
rnd:function(){this.seed=(this.seed*1664525+1013904223)>>>0;return this.seed/4294967296},
reset:function(){var WK=this.WK=this.o.work||WORK;this.seed=77;this.rt=0;this.t=0;this.scale=1;this.stopT=0;this.co=[];this.parts=[];this.coins=[];this.nug=[];this.rings=[];this.puffs=[];
 this.cam={z:1,cy:590,x:0,shake:0,kick:0,ph:0};this.room=1;this.light=0;this.flash=0;this.metal={stage:0,s:0,heat:1,sq:0,sv:0,a:0,cool:0};
 this.ham={th:80,a:0,prev:80,trail:0,dx:0};this.hero=null;this.pouch={a:0,sq:0,sv:0,count:this.WK.balance,x:92,y:716,pulse:0};
 this.gauge={a:0,f:(this.WK.before%PER)/PER,full:0};this.hud={count:0,none:0,xp:this.WK.before%PER,effort:1,skills:this.WK.skills.map(function(){return{lit:0,spent:0}}),win:0,winN:0,pulse:0,bar:0,big:null,prompt:'',pa:0,pips:-1,charge:0};
 this.down=false;this.auto=true;this.hurry=false;this.phase='';this.setPhase('count')},
setPhase:function(p){if(this.phase!==p){this.phase=p;this.onphase(p)}},
// coroutines on world time, so a hit-stop freezes everything together
run:function(g){this.co.push(g);g.next()},
wait:function*(d){var e=this.t+d;while(this.t<e)yield},
tween:function*(d,f){var s=this.t;for(;;){var p=clamp((this.t-s)/d,0,1);f(p);if(p>=1)return;yield}},
begin:function(){var s=this;this.co=[];this.setPhase('forging');this.run(this.concept===2?this.perMuscle():this.concept===3?this.yours():this.heavy())},
countUp:function*(){var s=this;yield*this.wait(.25);var last=-1;yield*this.tween(1.7,function(p){s.hud.count=ease(p);var k=Math.floor(p*22);if(k!==last){last=k;s.sound.tick(k);if(k%2===0)s.feel('count','t',.18+.012*k,.75)}});s.setPhase('ready')},
start:function(){this.reset();this.run(this.countUp());},

/* parts of the performance */
cellXY:function(i){return{x:[82,201,320][i%3],y:[262,342,422][Math.floor(i/3)]}},
toWorld:function(x,y){var c=this.cam;return{x:(x-201)/c.z+c.x,y:(y-c.cy)/c.z}},
throwNugget:function(i,opt){var s=this,k=this.WK.skills[i],share=Math.sqrt(k[1]/22856),from=opt&&opt.from||this.cellXY(i),w=this.toWorld(from.x,from.y);
 var n={x:w.x,y:w.y,x0:w.x,y0:w.y,r:lerp(9,25,share),t:0,d:(opt&&opt.d)||.62,rot:this.rnd()*6,vr:(this.rnd()-.5)*9,side:opt&&opt.from?(8+this.rnd()*14):(w.x>=0?1:-1)*(30+this.rnd()*30),share:share,land:opt&&opt.land};
 this.nug.push(n);this.hud.skills[i].lit=1;return n},
grow:function(n){var m=this.metal;m.a=1;m.heat=1;m.sq=-.16-.16*n.share;m.sv=0;this.light=Math.max(this.light,.45+.5*n.share);this.cam.shake=Math.max(this.cam.shake,1.2+n.share*2.5);this.sparks(10+Math.round(n.share*26),.42+.3*n.share,-8);this.sound.land(.4+n.share*.6)},
raise:function*(to,d){var h=this.ham,f=h.th;h.a=1;yield*this.tween(d,function(p){h.th=lerp(f,to,ease(p))})},
swing:function*(d,power){var h=this.ham,f=h.th;this.sound.whoosh(power);yield*this.tween(d,function(p){h.th=f*(1-Math.pow(p,2.7))});h.th=0},
impact:function(power,o){o=o||{};var m=this.metal;this.sound.clang(power,o.muffle);this.flash=power;this.light=.9+power*.9;this.cam.shake=3+power*9;this.cam.kick=.035+.05*power;m.sq=-.34*power;m.sv=0;m.heat=1;
 this.sparks(Math.round(50+power*170),.62+power*.8,-2);this.rings.push({t:0,p:power});if(o.stage!=null)m.stage=o.stage;this.stopT=.045+.06*power;this.hitAt=this.t;
 for(var i=0;i<5+power*8;i++)this.puffs.push({x:(this.rnd()-.5)*90,y:4+this.rnd()*8,vx:(this.rnd()-.5)*150*power,vy:-8-this.rnd()*18,r:12+this.rnd()*20,t:0,d:.7+this.rnd()*.7,a:.5});if(this.o.onhit)this.o.onhit(power)},
recoil:function*(up,d){var h=this.ham;yield*this.wait(.05);yield*this.tween(d,function(p){h.th=up*outC(p)})},
sparks:function(n,v,y){for(var i=0;i<n;i++){var side=this.rnd()<.5?-1:1,a=Math.pow(this.rnd(),1.7)*1.35+.04,sp=(150+Math.pow(this.rnd(),2)*620)*v,dep=(this.rnd()-.5);this.parts.push({x:side*this.rnd()*30,y:(y||0)+dep*14,vx:side*Math.cos(a)*sp,vy:-Math.sin(a)*sp,g:dep*50+4,l:0,d:.35+this.rnd()*.95*Math.min(1.1,v),s:this.rnd()<.2?2:1.25,b:0})}},
coinTo:function(from,delay,k,spread){var s=this;this.coins.push({x:from.x,y:from.y,vx:0,vy:0,t:-delay,d:.86+(k%3)*.05,a0:this.rnd()*6,va:11+this.rnd()*8,roll:(this.rnd()-.5)*.9,side:(this.rnd()-.5)*(spread||150),up:150+this.rnd()*90,k:k,done:false,r:15})},
bank:function(c){var p=this.pouch,h=this.hud;p.count++;p.sq=-.12;p.sv=0;p.pulse=1;h.winN++;h.pulse=1;this.sound.coin(c.k);this.feel('coin','t',Math.min(.78,.42+.03*h.winN),1);var w=this.toWorld(p.x,p.y-50);for(var i=0;i<7;i++){this.parts.push({x:w.x+(this.rnd()-.5)*16,y:w.y,vx:(this.rnd()-.5)*150,vy:-60-this.rnd()*130,g:999,l:0,d:.25+this.rnd()*.3,s:1.25,b:0})}},

/* the metal opens: one coin rises out of the die, then becomes all of them */
finale:function*(N){var s=this,m=this.metal,h=this.ham;
 // hold the last blow down on the metal for a beat, light leaking round it
 this.scale=.35;yield*this.wait(.14);this.scale=1;
 yield*this.wait(.26);this.hero={x:0,y:-1,r:41,tilt:1.148,heat:.85,a:1,pop:0};m.a=0;this.sound.sizzle(1.3,.16);
 for(var i=0;i<16;i++)this.puffs.push({x:(this.rnd()-.5)*70,y:-4,vx:(this.rnd()-.5)*26,vy:-26-this.rnd()*50,r:14+this.rnd()*22,t:-this.rnd()*.5,d:1.2+this.rnd()*.9,a:.75});
 this.run(function*(){yield*s.tween(.5,function(p){h.th=64*ease(p);h.dx=130*ease(p);h.a=1-ease((p-.7)/.3)})}());
 yield*this.tween(.6,function(p){s.light=lerp(1.1,.75,p);s.hero.heat=.85-.25*p});
 var z0=this.cam.z,c0=this.cam.cy;s.hud.big=null;
 this.sound.shine();
 yield*this.tween(.75,function(p){var e=ease(p);s.hero.y=lerp(-2,-158,outC(p));s.hero.r=lerp(41,60,e);s.hero.tilt=lerp(1.148,Math.PI*2,e);s.hero.heat=lerp(.6,.12,e);s.cam.z=lerp(z0,1.16,e);s.cam.cy=lerp(c0,556,e);s.light=lerp(.75,.55,e);s.pouch.a=ease((p-.4)/.6);});
 yield*this.wait(.1);
 // burst
 this.flash=.55;this.light=1.1;this.sound.noise(2600,.7,.12,.35);var hy=this.hero.y;for(i=0;i<44;i++){var a=this.rnd()*6.283,v=60+this.rnd()*260;this.parts.push({x:Math.cos(a)*30,y:hy+Math.sin(a)*30,vx:Math.cos(a)*v,vy:Math.sin(a)*v-60,g:6,l:0,d:.4+this.rnd()*.6,s:1.5,b:0})}
 this.hero.pop=1;var n=Math.min(N,24);for(i=0;i<n;i++){var an=this.rnd()*6.283;this.coinTo({x:Math.cos(an)*26,y:hy+Math.sin(an)*20},i*Math.min(.085,1.3/n),i,300);this.coins[this.coins.length-1].up=70+this.rnd()*50}
 this.run(function*(){yield*s.wait(.8);yield*s.tween(.2,function(p){s.hud.win=ease(p)})}());
 while(this.coins.length)yield;
 yield*this.settle()},
settle:function*(){var s=this,rem=(this.WK.before+this.WK.total)%PER;yield*this.wait(.1);this.sound.tone(784,.5,.07,'triangle');this.sound.tone(1175,.7,.06,'triangle',0,.08);yield*this.tween(.6,function(p){s.hud.bar=ease(p);s.light=lerp(.55,.32,p)});s.setPhase('done')},

gather:function*(){var s=this,order=[7,3,5,8,0,4,6,2,1],L=order.length;
 for(var q=0;q<L;q++){this.throwNugget(order[q],{land:function(n){s.grow(n);s.metal.s=Math.min(1.06,s.metal.s+.055+.17*n.share)}});yield*this.wait(q===L-2?.24:.11)}
 while(this.nug.length)yield;
 this.run(function*(){yield*s.tween(.5,function(p){s.hud.effort=1-ease(p)})}());
 if(this.concept===1){this.ham.th=62;this.ham.dx=60;this.run(function*(){yield*s.wait(.2);yield*s.tween(.5,function(p){s.ham.a=1;s.ham.th=lerp(62,34,ease(p));s.ham.dx=60*(1-ease(p))})}())}
 yield*this.tween(.7,function(p){var e=ease(p);s.cam.z=lerp(1,1.5,e);s.cam.cy=lerp(590,628,e);s.room=lerp(1,.62,e)})},

/* 1. three blows that mean it */
heavy:function*(){var s=this;yield*this.gather();
 yield*this.raise(38,.16);yield*this.swing(.15,.6);this.impact(.62,{stage:1});yield*this.recoil(36,.42);
 yield*this.wait(.02);yield*this.raise(41,.12);yield*this.swing(.14,.7);this.impact(.76,{stage:2});yield*this.recoil(30,.4);
 // the long breath before the last one
 var L=this.light;this.run(function*(){yield*s.tween(.7,function(p){s.room=lerp(.62,.34,ease(p));s.metal.heat=1})}());
 yield*this.raise(43,.55);yield*this.wait(.2);yield*this.raise(46,.1);yield*this.swing(.13,1);this.impact(1.15);this.metal.stage=2;
 this.run(function*(){yield*s.wait(.3);yield*s.tween(1.4,function(p){s.room=lerp(.34,.8,ease(p))})}());
 yield*this.finale(12)},

/* a blow is a crack, the weight behind it, then the anvil ringing */
blowFeel:function(sh,last){if(last){[0,.032,.068].forEach(function(a,i){this.feel('final','t',1,[.9,.35,.05][i],0,a)},this);this.feel('final','c',1,.02,.42,.02,{e:'fade'});this.feel('final','c',.5,.75,1.1,.12,{e:'fade'});this.feel('final','t',.55,.3,0,.36);this.feel('final','t',.32,.3,0,.5);return}
 var i=.3+.66*sh;this.feel('blow','t',i,lerp(.85,.55,sh));this.feel('blow','c',i*.8,.08,.07+.1*sh,.012,{e:'fade'});if(sh>.38)this.feel('blow','c',.16+.12*sh,.7,.22+.2*sh,.05,{e:'fade'})},

/* the channel on the anvil's face. Effort runs into it; a coin is made only when it is full */
pour:function*(from,to,last,size){var s=this,g=this.gauge,m=this.metal,h=this.hud,v=from,made=0,all=Math.floor(to/PER)-Math.floor(from/PER);
 while(v<to){var base=Math.floor(v/PER)*PER,next=Math.min(to,base+PER),a=v;
  yield*this.tween((last?.06:.08)+(last?.07:.2)*(next-a)/PER,function(p){var x=lerp(a,next,p);g.f=(x-base)/PER;h.xp=x-base;m.s=size*(1-.9*(x-from)/(to-from))});
  v=next;if(next===base+PER){made++;g.full=1;g.f=0;h.xp=0;if(!(last&&made===all)){this.coinTo({x:(this.rnd()-.5)*18,y:-8},0,made+h.done,150);this.coins[this.coins.length-1].d=.56}}}
 yield*this.tween(.1,function(p){m.a=1-p});m.s=0},

/* 2. every muscle lands its own blow and earns its own coins */
perMuscle:function*(){var s=this,wk=this.WK,order=wk.skills.map(function(k,i){return i}).sort(function(a,b){return wk.skills[a][1]-wk.skills[b][1]||a-b}),bank=this.WK.before,m=this.metal;this.feel('start','t',.4,.3);this.feel('start','c',.22,.1,.55,.02,{e:'up'});
 this.hud.row=order;this.hud.rowA=0;this.hud.done=0;
 m.a=0;m.s=0;
 this.ham.th=62;this.ham.dx=60;this.run(function*(){yield*s.wait(.2);yield*s.tween(.45,function(p){s.ham.a=1;s.ham.th=lerp(62,32,ease(p));s.ham.dx=60*(1-ease(p))})}());
 yield*this.tween(.65,function(p){var e=ease(p);s.hud.effort=1-e;s.cam.z=lerp(1,1.3,e);s.cam.cy=lerp(590,600,e);s.room=lerp(1,.66,e);s.pouch.a=ease((p-.3)/.7);s.hud.rowA=e;s.gauge.a=e});
 for(var q=0;q<order.length;q++){var i=order[q],xp=this.WK.skills[i][1],last=q===order.length-1,sh=Math.sqrt(xp/22856),fast=q>1&&q<order.length-2;
  this.hud.big={i:i,t:this.t,last:last,hit:-1};this.hud.at=q;
  if(last){this.run(function*(){yield*s.tween(.5,function(p){s.room=lerp(.66,.36,ease(p));s.cam.z=lerp(1.3,1.46,ease(p));s.cam.cy=lerp(600,612,ease(p))})}());yield*this.wait(.18)}
  var landed=false;this.throwNugget(i,{from:{x:last?122:106,y:last?228:224},d:last?.46:.21,land:function(n){landed=true;s.grow(n);s.feel('land','t',.22+.3*sh,.12);m.stage=0;m.s=clamp(.5+sh*.62,.5,1.06)}});
  if(last){yield*this.raise(30,.34);
   // The strain: the hammer goes up slowly, and shakes harder the higher it gets.
   var st=lerp(.65,1,sh),t9=this.rt,h9=this.ham;this.touched=false;this.hud.hold=1;this.feel('strain','c',.68,.18,st-.1,.1,{e:'up'});for(var z=0,at=.12;at<st-.03;z++){this.feel('strain','t',.16+.3*at/st,.35,0,at);at+=lerp(.2,.075,at/st)}
   yield*this.tween(st,function(p){h9.th=lerp(30,45,outC(p))+Math.sin(s.rt*83)*.9*p*p;s.cam.shake=Math.max(s.cam.shake,1.9*p*p);s.room=Math.min(s.room,lerp(.5,.3,p));s.light=Math.max(s.light,.45+.35*p)});
   // Hold a finger down and it stays up, straining, for as long as you dare.
   var held=0,nx=0;while(this.down&&held<2.5){held+=1/60;if(this.rt>=nx){nx=this.rt+.1;this.feel('hold','c',Math.min(.85,.62+held*.1),.2,.11);this.feel('hold','t',Math.min(.6,.4+held*.08),.4)}h9.th=45+Math.sin(s.rt*83)*(.9+held*.35);s.cam.shake=Math.max(s.cam.shake,1.9+held*.7);yield}
   this.hud.hold=0}else yield*this.raise(28+sh*12,.15);
  while(!landed)yield;
  if(last)yield*this.wait(.1);
  yield*this.swing(last?.13:.105,.3+sh*.7);
  var pw=last?lerp(.7,1.15,sh):clamp(.34+sh*.62,.4,.85);this.impact(pw,{stage:last?2:1});this.blowFeel(sh,last&&sh>.5);this.hud.big.hit=this.t;this.hud.skills[i].spent=1;this.hud.done=q+1;
  var size=m.s,rec=false;
  if(last){this.scale=.35;yield*this.wait(.12);this.scale=1;yield*this.wait(.14);this.run(function*(){yield*s.recoil(36,.4)}())}
  else this.run(function*(){yield*s.recoil(23,.17);rec=true}());
  var lastMade=Math.floor((bank+xp)/PER)>Math.floor(bank/PER);yield*this.pour(bank,bank+xp,last,size);bank+=xp;
  if(!last){while(!rec)yield;while(!this.hurry&&this.coins.some(function(k){return k.t<k.d*.45}))yield;yield*this.wait(this.hurry?0:.02);this.hurry=false}
 }
 this.run(function*(){var h=s.ham;yield*s.tween(.5,function(p){h.th=64*ease(p);h.dx=130*ease(p);h.a=1-ease((p-.7)/.3)})}());
 while(this.coins.length)yield;
 var b=this.hud,z1=this.cam.z,y1=this.cam.cy,r1=this.room,coin=lastMade;
 if(coin){b.winN++;this.sound.shine();this.hero={x:0,y:-1,r:20,tilt:1.148,heat:.7,a:1,pop:0};this.feel('rise','c',.42,.45,.55,.14,{e:'up'});this.feel('rise','t',.62,.7,0,.74);this.feel('rise','t',.95,.55,0,.86);this.feel('rise','c',.3,.3,.5,.88,{e:'fade'})}
 else if(!b.winN){b.none=1;this.feel('kept','c',.3,.15,.6,.05,{e:'up'});this.feel('kept','t',.4,.2,0,.68)}
 yield*this.tween(.75,function(p){var e=ease(p);b.win=e;b.rowA=1-e;b.bigA=1-e;s.cam.z=lerp(z1,1.16,e);s.cam.cy=lerp(y1,556,e);s.room=lerp(r1,.8,e);if(coin){s.hero.y=lerp(-1,-158,outC(p));s.hero.r=lerp(20,60,e);s.hero.tilt=lerp(1.148,Math.PI*2,e);s.hero.heat=lerp(.7,.12,e)}});b.big=null;
 // the coin that rises is the last of them, so it is counted as it arrives
 if(coin){this.hero.pop=1;this.pouch.count++;this.pouch.pulse=1;b.pulse=1;this.sound.coin(6)}
 yield*this.settle()},

/* 3. the player swings */
skip:function(){if(this.phase==='done')return;var v=this.sound.on;this.sound.on=false;this.mute=true;if(this.o.onfeelstop)this.o.onfeelstop();if(this.phase!=='forging')this.begin();var n=0;this.auto=true;this.down=false;this.touched=false;while(this.phase!=='done'&&n++<4000)this.step(1/40);this.parts=[];this.puffs=[];this.flash=0;this.sound.on=v;this.mute=false;this.feel('skip','t',.6,.5)},
press:function(){this.touched=true;this.auto=false;this.down=true;if(this.phase==='forging'&&this.concept===2)this.hurry=!(this.hud.big&&this.hud.big.last)},
release:function(){this.down=false},
yours:function*(){var s=this,h=this.ham,b=this.hud;yield*this.gather();h.th=60;h.dx=60;yield*this.tween(.4,function(p){h.a=1;h.th=lerp(60,15,ease(p));h.dx=60*(1-ease(p))});b.pips=0;
 for(var k=0;k<3;k++){
  b.prompt=k===0?'Hold to raise the hammer':k===1?'Again, hold':'Once more. Make it count';var pt=this.t,idle=0,ch=0;
  this.run(function*(){yield*s.tween(.25,function(p){b.pa=p})}());
  // Nobody touching it for a while: it swings itself, so nobody is stuck.
  while(!this.down){if(this.t-pt>(this.touched?4:.55)){this.auto=true;this.down=true;this.ghost=1}yield}
  var t0=this.t,mine=!this.auto,top=k===2?46:39,from=h.th;b.prompt='Hold';
  while(this.down){ch=clamp((this.t-t0)/(k===2?1.05:.75),0,1);h.th=lerp(from,top,ease(ch))+(ch>=1?Math.sin(this.rt*70)*.35:0);b.charge=ch;this.room=lerp(this.room,lerp(.62,k===2?.3:.45,ch),.12);this.metal.heat=1;this.light=Math.max(this.light,.35+.4*ch);if(ch>=1&&!s.full){s.full=1;b.prompt='Let go';s.sound.tone(1250,.25,.07,'sine')}
   if(!mine&&this.t-t0>(k===2?1.4:.95))this.down=false;yield}
  s.full=0;this.ghost=0;b.pa=0;b.charge=0;var pw=k===2?.8+.35*ch:.42+.38*ch;
  yield*this.swing(.15,pw);this.impact(pw,{stage:Math.min(2,k+1)});b.pips=k+1;
  if(k<2){yield*this.recoil(14,.4);this.run(function*(){var r=s.room;yield*s.tween(.3,function(p){s.room=lerp(r,.62,p)})}())}}
 this.run(function*(){yield*s.wait(.3);b.pips=-1;yield*s.tween(1.4,function(p){s.room=lerp(.34,.8,ease(p))})}());
 yield*this.finale(12)},

/* ------------------------------------------------------------ simulation */
step:function(dt){this.rt+=dt;
 if(this.stopT>0){this.stopT-=dt;this.cam.ph+=dt;return}
 var d=dt*this.scale,i,p,s=this;this.t+=d;this.ham.prev=this.ham.th;
 var list=this.co;for(i=0;i<list.length;i++)if(list[i]&&list[i].next().done)list[i]=null;this.co=this.co.filter(Boolean);
 var floor=this.phase==='forging'?.42*this.metal.a*this.metal.s*this.metal.heat:0;if(this.hero)floor=.6;this.light=Math.max(floor,this.light-d*(this.light>1?3.4:1.5));this.flash=Math.max(0,this.flash-d*7);
 var c=this.cam;c.shake*=Math.pow(.0009,d);c.kick*=Math.pow(.0016,d);c.ph+=d;
 // springs give metal and leather their give
 var sp=function(o,k,q){o.sv+=(-o.sq*k-o.sv*q)*d;o.sq+=o.sv*d};sp(this.metal,900,26);sp(this.pouch,520,15);
 if(this.hero)this.hero.pop=Math.max(0,this.hero.pop-d*2.2);this.pouch.pulse=Math.max(0,this.pouch.pulse-d*4);this.hud.pulse=Math.max(0,this.hud.pulse-d*4.5);this.gauge.full=Math.max(0,this.gauge.full-d*4);this.hud.skills.forEach(function(k){if(k.lit>0&&k.lit<=1)k.lit=Math.max(.001,k.lit-d*1.1)});
 for(i=this.parts.length;i--;){p=this.parts[i];p.l+=d;if(p.l>p.d){this.parts.splice(i,1);continue}p.vy+=900*d;p.vx*=1-1.3*d;p.x+=p.vx*d;p.y+=p.vy*d;var on=Math.abs(p.x)<(p.g===999?0:104);if(on&&p.y>p.g&&p.vy>0&&p.y<p.g+30){p.y=p.g;p.vy*=-.38;p.vx*=.7;p.b++}}
 for(i=this.nug.length;i--;){p=this.nug[i];p.t+=d;var u=clamp(p.t/p.d,0,1),e=u*u*(1.7-.7*u);p.px=p.x;p.py=p.y;p.x=lerp(p.x0,0,ease(u))+Math.sin(u*Math.PI)*p.side;p.y=lerp(p.y0,-14,e)-Math.sin(u*Math.PI)*16;p.rot+=p.vr*d;
  for(var q=0;q<2;q++)this.puffs.push({hot:1,x:p.x+(this.rnd()-.5)*p.r*.8,y:p.y+(this.rnd()-.5)*p.r*.8,vx:(this.rnd()-.5)*18,vy:-20*this.rnd(),r:p.r*(.75+this.rnd()*.55),t:0,d:.22+this.rnd()*.24,a:.62});
  if(this.rnd()<.7)this.parts.push({x:p.x,y:p.y,vx:(this.rnd()-.5)*90,vy:-30-this.rnd()*80,g:6,l:0,d:.25+this.rnd()*.4,s:1.25,b:0});
  if(u>=1){this.nug.splice(i,1);if(p.land)p.land(p)}}
 for(i=this.puffs.length;i--;){p=this.puffs[i];p.t+=d;if(p.t>p.d)this.puffs.splice(i,1);else if(p.t>0){p.x+=p.vx*d;p.y+=p.vy*d;p.vx*=1-1.6*d}}
 for(i=this.rings.length;i--;){this.rings[i].t+=d;if(this.rings[i].t>.5)this.rings.splice(i,1)}
 for(i=0;i<this.coins.length;i++){p=this.coins[i];p.t+=d;if(p.t>=p.d&&!p.done){p.done=true;this.bank(p)}}this.coins=this.coins.filter(function(k){return!k.done});
 // embers drifting up out of the dark
 if(this.rnd()<d*9)this.puffs.push({ember:1,x:(this.rnd()-.5)*300,y:60+this.rnd()*120,vx:(this.rnd()-.5)*18,vy:-26-this.rnd()*34,r:1+this.rnd()*.8,t:0,d:3+this.rnd()*3,a:.8,w:this.rnd()*6})},

/* --------------------------------------------------------------- drawing */
glowAt:function(img,x,y,rx,ry,a){if(a<=.003)return;var c=this.x;c.globalAlpha=Math.min(1,a);c.drawImage(img,x-rx,y-ry,rx*2,ry*2);c.globalAlpha=1},
text:function(str,x,y,size,color,a,align){if(a<=.003)return;var c=this.x,px=size/16;str=String(str);var F=this.A.fonts||(this.A.fonts={}),i,w=0,ch;
 var get=function(col){return F[col]||(F[col]=tint(s.A.font,col))},s=this;var isC=function(i){return str[i]===','};
 for(i=0;i<str.length;i++)w+=isC(i)?px*4:FW[str.charCodeAt(i)-32]*size;var sx=align==='left'?x:align==='right'?x-w:x-w/2,k=size/64;c.save();c.globalAlpha*=Math.min(1,a);
 for(var pass=0;pass<2;pass++){var o=pass?0:Math.max(1,px*.8),cx=sx,im=get(pass?color:'#000000');c.fillStyle=pass?color:'#000';for(i=0;i<str.length;i++){if(isC(i)){['##.','##.','.#.','#..'].forEach(function(row,j){for(var q=0;q<3;q++)if(row[q]==='#')c.fillRect(cx+o+q*px,y+o+(j-2)*px,px*1.03,px*1.03)});cx+=px*4}else{ch=str.charCodeAt(i)-32;if(ch)c.drawImage(im,(ch%16)*64,Math.floor(ch/16)*96,64,96,cx+o-8*k,y+o-64*k,64*k,96*k);cx+=FW[ch]*size}}}c.restore()},
coin:function(x,y,r,tilt,roll,heat){var c=this.x,A=this.A,k=Math.cos(tilt),n=Math.sin(tilt),sy=Math.max(.03,Math.abs(k)),th=r*.2*Math.abs(n),L=Math.max(1,Math.ceil(th/.7)),i;
 c.save();c.translate(x,y);c.rotate(roll||0);
 for(i=L;i>0;i--){c.save();c.translate(0,th*(i/L));c.scale(1,sy);c.drawImage(i%2||r<20?A.coine:A.coind,-r,-r,2*r,2*r);c.restore()}
 c.save();c.scale(1,sy);c.drawImage(A.coin,-r,-r,2*r,2*r);if(heat>0){c.globalAlpha*=heat;c.globalCompositeOperation='lighter';c.drawImage(A.kglow,-r,-r,2*r,2*r);c.drawImage(A.coinr,-r,-r,2*r,2*r)}
 // a glint as the face turns through the light
 var gl=Math.pow(Math.max(0,1-Math.abs(sy-.72)*5),2);if(gl>.02&&r<30){c.globalAlpha=gl*.7;c.globalCompositeOperation='lighter';c.drawImage(A.coinh,-r,-r,2*r,2*r)}
 c.restore();c.restore()},
drawGauge:function(){var g=this.gauge,c=this.x,A=this.A;if(g.a<=0)return;var X=-44,L=100,Y=33,hgt=8,k=this.phase==='done'?1:.85+.15*Math.sin(this.rt*6);c.save();c.globalAlpha=g.a;
 c.fillStyle='rgba(255,190,110,.22)';c.beginPath();c.roundRect(X-2,Y-1,L+4,hgt+4,5);c.fill();c.fillStyle='#0b0805';c.beginPath();c.roundRect(X-2,Y-2,L+4,hgt+4,5);c.fill();
 var w=L*clamp(g.full>.6?1:g.f,0,1);if(w>1){var q=c.createLinearGradient(0,Y,0,Y+hgt);q.addColorStop(0,'#ffd873');q.addColorStop(.5,'#ff9a2c');q.addColorStop(1,'#c4500f');c.fillStyle=q;c.beginPath();c.roundRect(X,Y,w,hgt,3);c.fill();c.fillStyle='rgba(255,250,220,.9)';c.fillRect(X+Math.max(0,w-2.5),Y+1,2.5,hgt-2);
  c.globalCompositeOperation='lighter';this.glowAt(A.gOr,X+w/2,Y+4,w/2+16,20,.55*k*g.a);this.glowAt(A.gHot,X+w,Y+4,13,13,.7*g.a);if(g.full>0)this.glowAt(A.gHot,X+L/2,Y+4,L*.8,26,g.full*g.a);c.globalCompositeOperation='source-over'}
 // the coin it is filling towards: a cold shape until the channel is full
 c.globalAlpha=g.a;c.fillStyle='#0b0805';c.beginPath();c.arc(X+L+16,Y+4,13,0,7);c.fill();c.globalAlpha=g.a*.34;c.drawImage(A.coin,X+L+5,Y-7,22,22);if(g.full>0){c.globalAlpha=g.a*g.full;c.drawImage(A.coinh,X+L+4,Y-8,24,24);c.globalCompositeOperation='lighter';this.glowAt(A.gHot,X+L+16,Y+4,30,30,g.full)}c.restore()},
drawMetal:function(){var m=this.metal;if(m.a<=0||m.s<=0)return;var c=this.x,A=this.A,h=this.ham,cell=136*m.s,q=m.sq-(h.a>0&&h.th<4&&this.hitAt!=null?.16*(1-h.th/4):0),sx=1-q*.5,sy=(1+q)*[.95,.86,.8][m.stage],w=cell*sx,H2=cell*sy,k='metal'+m.stage;
 c.save();c.translate(0,lerp(9,19,m.s));this.glowAt(A.gSh,0,-9*m.s,64*m.s,20*m.s,.8*m.a);c.globalAlpha=m.a;c.drawImage(A[k],-w/2,-H2*.775,w,H2);
 var pulse=.9+.1*Math.sin(this.rt*9);c.globalAlpha=m.a*clamp(m.heat*[.4,.34,.2][m.stage]+this.flash*.6,0,1)*pulse;c.globalCompositeOperation='lighter';c.drawImage(A[k+'h'],-w/2,-H2*.775,w,H2);c.restore()},
drawHammer:function(th,alpha){var c=this.x,A=this.A,h=this.ham,S=.2222/.6,L=268;if(alpha<=.003)return;
 // The hand is off the right of the screen. Everything turns about it.
 c.save();c.globalAlpha=alpha;var top=this.metal.a>0?lerp(6,[-24,-7,1][this.metal.stage],this.metal.s)-this.metal.sq*8:4;c.translate(L+h.dx-th*.55,top+18-th*1.55);c.rotate(th*Math.PI/180);c.translate(-L,-18);c.scale(S,S);
 var ox=-204,oy=-411,k=clamp(th/30,0,1),lt=clamp(this.light*1.1+this.flash,0,1)*clamp(1-th/75,0,1);
 if(k>.02){c.save();c.translate(0,0);c.scale(1,k);c.drawImage(A.hface,ox,oy);if(lt<1){var ga=c.globalAlpha;c.globalAlpha=ga*(1-lt)*.8;c.drawImage(A.fdark,ox,oy);c.globalAlpha=ga}c.globalCompositeOperation='lighter';c.globalAlpha=alpha*lt*.26;c.drawImage(A.fhot,ox,oy);c.restore()}
 c.drawImage(A.hbody,ox,oy);c.globalAlpha=alpha*(1-lt)*.62;c.drawImage(A.hdark,ox,oy);c.globalCompositeOperation='lighter';c.globalAlpha=alpha*lt*.95;c.drawImage(A.hhot,ox,oy);c.restore()},
draw:function(){var c=this.x,A=this.A,s=this,cam=this.cam,i,p,a;c.setTransform(this.dpr,0,0,this.dpr,0,0);c.globalCompositeOperation='source-over';c.globalAlpha=1;c.fillStyle=BG;c.fillRect(0,0,W,H);c.imageSmoothingQuality='high';
 var z=cam.z*(1+cam.kick),shx=Math.sin(cam.ph*91)*cam.shake*.55,shy=Math.cos(cam.ph*73)*cam.shake;
 c.save();c.translate(201+shx,cam.cy+shy);c.scale(z,z);c.translate(-cam.x,0);
 var px=-510*PS,py=-990*PS;c.drawImage(A.plate,px,py,402,603);
 var tg=c.createLinearGradient(0,py,0,py+110);tg.addColorStop(0,BG);tg.addColorStop(1,'rgba(20,17,9,0)');c.fillStyle=tg;c.fillRect(px-2,py-1,406,111);
 // torches breathe
 var fl=.75+.16*Math.sin(this.rt*11)+.12*Math.sin(this.rt*17.3+1)+.08*Math.sin(this.rt*31);
 c.globalCompositeOperation='lighter';[[42,480],[982,480]].forEach(function(t){s.glowAt(A.gOr,px+t[0]*PS,py+t[1]*PS,78,92,.34*fl*s.room);s.glowAt(A.gHot,px+t[0]*PS,py+(t[1]-14)*PS,13,19,.35*fl*s.room)});c.globalCompositeOperation='source-over';
 // the room falls away and the metal lights it
 if(this.room<1){c.globalAlpha=(1-this.room)*.94;c.fillStyle='#070503';c.fillRect(-420,-520,840,1000);c.globalAlpha=1}
 c.globalCompositeOperation='lighter';c.globalAlpha=clamp(this.light*.62,0,1);c.drawImage(A.lit,px,py,402,603);if(this.light>1){c.globalAlpha=clamp((this.light-1)*.6,0,.7);c.drawImage(A.lit,px,py,402,603)}c.globalAlpha=1;
 // spill on the anvil's face
 this.glowAt(A.gOr,0,2,118,36,this.light*.75);c.globalCompositeOperation='source-over';
 // contact shadow, tighter as the hammer drops
 var h=this.ham;if(h.a>0&&h.th<60){var q=1-h.th/60;this.glowAt(A.gSh,8+h.th*.9,3,lerp(96,58,q),lerp(24,13,q),.75*q*h.a)}
 this.rings.forEach(function(r){var u=r.t/.5,e=outC(u);c.save();c.beginPath();c.rect(-107,-31,214,57);c.clip();c.globalCompositeOperation='lighter';c.globalAlpha=(1-u)*(1-u)*.3*r.p;c.strokeStyle='#ffc873';c.lineWidth=(1-u)*9+1;c.beginPath();c.ellipse(0,2,36+e*88*r.p,13+e*30*r.p,0,0,7);c.stroke();c.restore()});
 this.drawGauge();this.drawMetal();
 if(this.hero&&this.hero.y>-30)this.coin(this.hero.x,this.hero.y,this.hero.r,this.hero.tilt,0,this.hero.heat);
 // hammer, with the fast part of the swing smeared as a camera would see it
 if(h.a>0){var dv=h.prev-h.th;if(dv>2.2&&this.stopT<=0){for(i=5;i>0;i--)this.drawHammer(h.th+dv*i*.42,h.a*.17*(1-i/7))}this.drawHammer(h.th,h.a);}
 // hot light on top of everything the blow touched
 c.globalCompositeOperation='lighter';if(this.metal.a>0){var g=this.metal.s*this.metal.heat;this.glowAt(A.gOr,0,-14,92*this.metal.s+20,54*this.metal.s+10,.5*g)}
 if(this.flash>0){this.glowAt(A.gHot,0,-6,60+150*this.flash,34+92*this.flash,this.flash*1.1);this.glowAt(A.gW,0,-4,40+70*this.flash,8+16*this.flash,this.flash*1.4)}
 this.puffs.forEach(function(p){if(p.t<=0)return;var u=p.t/p.d;if(p.hot)s.glowAt(A.gHot,p.x,p.y,p.r*(1.25-u*.8),p.r*(1.25-u*.8),p.a*(1-u));else if(p.ember){c.globalAlpha=p.a*Math.sin(u*Math.PI)*(.55+.45*Math.sin(p.w+p.t*5));c.fillStyle='#ff9a3c';c.fillRect(p.x+Math.sin(p.w+p.t)*8,p.y,p.r,p.r);c.globalAlpha=1}});
 c.globalCompositeOperation='source-over';this.puffs.forEach(function(p){if(p.t<=0||p.hot||p.ember)return;var u=p.t/p.d;s.glowAt(A.gSm,p.x,p.y,p.r*(.7+u*1.6),p.r*(.6+u*1.3),p.a*.34*(1-u)*Math.min(1,u*8))});
 this.nug.forEach(function(p){var r=p.r*1.42;c.save();c.translate(p.x,p.y);c.rotate(p.rot);c.drawImage(A.metal0,-r,-r*.98,2*r,2*r);c.globalCompositeOperation='lighter';c.globalAlpha=.6;c.drawImage(A.metal0h,-r,-r*.98,2*r,2*r);c.restore()});
 c.globalCompositeOperation='lighter';this.nug.forEach(function(p){s.glowAt(A.gHot,p.x,p.y,p.r*2,p.r*2,.5)});
 // sparks: short chains of square pixels, white to amber to red
 this.parts.forEach(function(p){var u=p.l/p.d,v=Math.hypot(p.vx,p.vy),n=clamp(Math.round(v/70),1,7),col=u<.18?'#fffbe6':u<.42?'#ffe27a':u<.7?'#ff9f2e':'#d8481a';c.fillStyle=col;for(var j=0;j<n;j++){c.globalAlpha=(1-u*u)*(1-j/(n+1));c.fillRect(p.x-p.vx/v*j*p.s*1.05,p.y-p.vy/v*j*p.s*1.05,p.s,p.s)}});c.globalAlpha=1;c.globalCompositeOperation='source-over';
 if(this.hero&&this.hero.y<=-30){var hb=Math.sin(this.rt*1.7)*3,hr=this.hero.r*(1+.16*this.hero.pop),ht=this.hero.tilt+(this.phase==='done'?Math.sin(this.rt*1.1)*.28:0);c.globalCompositeOperation='lighter';this.glowAt(A.gOr,this.hero.x,this.hero.y,this.hero.r*2.5,this.hero.r*2.5,.7);c.globalCompositeOperation='source-over';this.coin(this.hero.x,this.hero.y+hb,hr,ht,0,Math.max(this.hero.heat,this.hero.pop*.8))}
 c.restore();
 // the scene sinks into the page at top and foot
 var gr=c.createLinearGradient(0,0,0,H);gr.addColorStop(0,'rgba(20,17,9,1)');gr.addColorStop(.1,'rgba(20,17,9,.86)');gr.addColorStop(.36,'rgba(20,17,9,0)');gr.addColorStop(.74,'rgba(20,17,9,0)');gr.addColorStop(.9,'rgba(20,17,9,.93)');gr.addColorStop(1,'rgba(20,17,9,1)');c.fillStyle=gr;c.fillRect(0,0,W,H);
 if(this.flash>.4){c.globalCompositeOperation='lighter';this.glowAt(A.gOr,201,cam.cy-20,420,420,(this.flash-.4)*.42);c.globalCompositeOperation='source-over'}
 this.drawHud()},
button:function(label,a){if(a<=0)return;var c=this.x,g=c.createLinearGradient(0,800,0,854);g.addColorStop(0,'#8B6A35');g.addColorStop(1,'#6b5229');c.save();c.globalAlpha=a;c.fillStyle='rgba(0,0,0,.5)';c.beginPath();c.roundRect(24,802,354,54,6);c.fill();c.fillStyle=g;c.beginPath();c.roundRect(24,800,354,54,6);c.fill();c.strokeStyle='#A67C45';c.lineWidth=1;c.stroke();c.restore();this.text(label,201,835,24,CREAM,a)},
chip:function(label,x,w){var c=this.x;c.fillStyle='rgba(51,41,28,.85)';c.strokeStyle='rgba(139,106,53,.7)';c.lineWidth=1;c.beginPath();c.roundRect(x,42,w,34,17);c.fill();c.stroke();this.text(label,x+w/2,65,17,CREAM,1)},
drawHud:function(){var c=this.x,A=this.A,b=this.hud,s=this,i,k,e=b.effort,p=this.pouch;
 this.text('The Kinetic Forge',201,65,18,MUTED,1);this.chip(this.sound.on?'Sound on':'Sound off',16,86);if(this.phase!=='done')this.chip('Skip',324,62);
 this.bt=clamp((this.bt||0)+((this.phase==='ready'||this.phase==='done')?.08:-.14),0,1);this.button(this.pouch.a>.5?'View rewards':'Forge your effort',this.bt);

 if(e>0){this.text('Your effort, ready to forge',201,132,29,CREAM,e);this.text(fmt(this.WK.total*b.count),201,186,44,YEL,e);this.text('workout XP earned',201,207,17,CREAM,e);
  for(i=0;i<b.skills.length;i++){k=b.skills[i];var q=this.cellXY(i),sk=this.WK.skills[i],gone=k.lit>0?1-k.lit:0,pop=k.lit>.6?(k.lit-.6)*.5:0,al=e*(gone>0?lerp(1,.42,clamp(gone*2,0,1)):1),r=22*(1+pop);
   c.globalAlpha=al;c.drawImage(A['s'+sk[0]],q.x-r,q.y-r-3,2*r,2*r);c.globalAlpha=1;if(k.lit>.3){c.globalCompositeOperation='lighter';this.glowAt(A.gHot,q.x,q.y,46,46,(k.lit-.3)*e);c.globalCompositeOperation='source-over'}
   this.text(sk[0],q.x,q.y+29,15,MUTED,al);this.text('+'+fmt(sk[1]*ease((b.count*1.7-i*.05)/1.2)),q.x,q.y+46,18,YEL,al)}}
 if(b.row&&b.rowA>0){for(i=0;i<b.row.length;i++){var x=201+(i-(b.row.length-1)/2)*40,done=i<b.done,cur=i===b.at&&!done,r2=cur?17:14;c.globalAlpha=b.rowA*(done?1:cur?1:.34);c.drawImage(A['s'+this.WK.skills[b.row[i]][0]],x-r2,124-r2,r2*2,r2*2);c.globalAlpha=1;if(done){c.globalAlpha=b.rowA;c.fillStyle='#4CE887';c.fillRect(x-10,145,20,3);c.globalAlpha=1}}}
 if(b.big){var g=b.big,u=this.t-g.t,hit=g.hit>=0?this.t-g.hit:-1,ba=clamp(u/.1,0,1)*(b.bigA==null?1:b.bigA),sc=hit>=0?1+.22*Math.max(0,1-hit*5):lerp(.7,1,outBack(u/.2)),n=this.WK.skills[g.i];c.save();c.translate(g.last?122:106,g.last?236:232);c.scale(sc,sc);var R=g.last?40:34;c.globalAlpha=ba;c.drawImage(A['s'+n[0]],-R,-R-8,2*R,2*R);c.globalAlpha=1;this.text(n[0],0,R+16,g.last?28:24,CREAM,ba);this.text('+'+fmt(n[1])+' XP',0,R+(g.last?50:42),g.last?34:26,YEL,ba);c.restore()}
 if(b.win>0&&b.none){this.text('Effort carried forward',201,168,34,CREAM,b.win);this.text(fmt(PER-b.xp)+' XP to your next Kinetic',201,202,24,YEL,b.win)}else if(b.win>0){var o=1+.13*b.pulse;c.save();c.translate(201,190);c.scale(o,o);this.text('+'+b.winN,0,0,72,YEL,b.win);c.restore();this.text('Kinetics forged',201,222,26,CREAM,b.win)}
 b.hA=clamp((b.hA||0)+(b.hold?.08:-.14),0,1);this.text(this.down?'Holding. Let go to strike':'Hold to put more into it',201,835,22,CREAM,b.hA*.9);
 if(b.pips>=0)for(i=0;i<3;i++){c.fillStyle=i<b.pips?YEL:'rgba(168,158,126,.35)';c.fillRect(201+(i-1)*22-6,166,12,12)}
 if(b.pips>=0&&(b.pa>0||b.charge>0)){this.text(b.prompt,201,150,25,CREAM,Math.max(b.pa,b.charge>0?1:0));var gx=201,gy=792,ch=b.charge;c.save();c.lineWidth=5;c.strokeStyle='rgba(168,158,126,.3)';c.beginPath();c.arc(gx,gy,30,0,7);c.stroke();if(ch>0){c.strokeStyle=ch>=1?'#FFF6C8':YEL;c.beginPath();c.arc(gx,gy,30,-1.571,-1.571+6.283*ch);c.stroke()}var pr=this.down?17:20+Math.sin(this.rt*5)*2;c.fillStyle=this.down?'rgba(255,233,63,.9)':'rgba(242,230,201,.55)';c.beginPath();c.arc(gx,gy,pr,0,7);c.fill();c.restore()}
 // pouch
 if(p.a>0){var pw=126*(1-p.sq*.6),ph=125*(1+p.sq);c.save();c.globalAlpha=p.a;this.glowAt(A.gSh,p.x,p.y+58,74,17,.9*p.a);c.globalAlpha=p.a;c.drawImage(A.pouch,p.x-pw/2,p.y+62-ph,pw,ph);c.restore();if(p.pulse>0){c.globalCompositeOperation='lighter';this.glowAt(A.gHot,p.x+2,p.y-34,50,34,p.pulse*.6);c.globalCompositeOperation='source-over'}
  this.text('Your pouch',174,p.y-6,21,CREAM,p.a,'left');this.text(fmt(p.count),174,p.y+36,46+5*p.pulse,YEL,p.a,'left')}
 // coins in the air belong to the screen, above everything
 var from,w;this.coins.forEach(function(k){if(k.t<=0)return;var u=k.t/k.d,cam=s.cam;w={x:201+(k.x-cam.x)*cam.z,y:cam.cy+k.y*cam.z};var tx=p.x+2,ty=p.y-38,x=lerp(w.x,tx,ease(u))+Math.sin(u*Math.PI)*k.side*.55,y=lerp(w.y,ty,u*u)-Math.sin(Math.min(1,u*1.06)*Math.PI)*k.up,r=k.r*lerp(1.25,.92,u);if(u>.9)c.globalAlpha=(1-u)*10;s.coin(x,y,r,k.a0+k.t*k.va,k.roll,Math.max(0,.7-u*1.6));c.globalAlpha=1});
 if(s.gauge.a>0)this.text(fmt(b.xp)+' / 4,000 XP to the next',174,p.y+60,16,MUTED,s.gauge.a*p.a,'left');else if(b.bar>0){var rem=(this.WK.before+this.WK.total)%PER,f=rem/PER;c.globalAlpha=b.bar;c.fillStyle='#0A0906';c.fillRect(174,p.y+48,196,7);c.fillStyle=YEL;c.fillRect(174,p.y+48,196*f*b.bar,7);c.globalAlpha=1;this.text(fmt(rem)+' / 4,000 XP to the next',174,p.y+72,15,MUTED,b.bar,'left')}}
};
window.IronForge={load:load,Forge:Forge,NAMES:NAMES,W:W,H:H};
})();
/* The feel board: what the hand gets, drawn as a score that plays with the forge. */
(function(){'use strict';
var F='-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif',INK='#F2E6C9',MUT='#A89E7E',DIM='#6f6650',ROW=4.1,PW=424;
var TODAY=[[0,.45,.15],[1.6,.75,1],[2.8,.75,1],[4.1,1,1],[5.8,.6,.5],[5.95,.85,.5]];
var SAY={count:['Counting up','A light tick as the XP climbs'],start:['The forge wakes','A low swell as the hammer comes in'],land:['Effort lands','A dull, soft thud on the anvil'],blow:['A blow','A sharp crack, then the weight behind it'],coin:['A coin drops in','A crisp tap, stronger with every coin'],strain:['The strain','A rumble that shakes harder as the hammer rises'],hold:['You hold it there','It keeps shaking until you let go'],final:['The last blow','Full strength, then the anvil rings in your hand'],rise:['The Kinetic rises','A smooth swell and two bright taps'],kept:['Nothing lost','A soft swell: the effort is saved'],skip:['Skipped','One tap and you are done']};
// dull blows are deep amber, crisp ones run to pale gold
function col(s,a){var A=[214,92,28],B=[255,190,60],C=[255,246,205],u=s<.5?s*2:(s-.5)*2,p=s<.5?A:B,q=s<.5?B:C;return'rgba('+p.map(function(v,i){return Math.round(v+(q[i]-v)*u)}).join()+','+a+')'}
function level(e,t){var u=t-e.t;if(u<0)return 0;if(e.k==='t')return u<.09?e.i*(1-u/.09):0;if(u>e.d)return 0;var p=u/e.d;return e.i*(e.e==='up'?.18+.82*p*p:e.e==='fade'?Math.pow(1-p,1.7):1)}
// run the whole thing once with no pictures to learn the score
function rehearse(canvas,art){var L=[],g=new window.IronForge.Forge(document.createElement('canvas'),art,{concept:2,dpr:.1,onfeel:function(v){L.push(v)}});g.start();var n=0,t0=0;while(g.phase!=='done'&&n++<3000){g.step(1/60);if(g.phase==='ready'){L.length=0;t0=g.rt;g.begin();L.forEach(function(v){v.t=v.t})}}return{list:L.map(function(v){var o=Object.assign({},v);o.t-=t0;return o}),end:g.rt-t0}}
function Panel(canvas,art){this.c=canvas;var d=this.dpr=Math.min(2.5,window.devicePixelRatio||2);canvas.width=PW*d;canvas.height=874*d;this.x=canvas.getContext('2d');this.score=rehearse(canvas,art);this.live=[];this.t0=0;this.own=false;ROW=Math.max(4.1,this.score.end/3+.03)}
Panel.prototype={
 begin:function(rt){this.live=[];this.t0=rt;this.own=false},
 add:function(v){this.live.push(v)},
 stop:function(rt){this.live=this.live.filter(function(v){return v.t<=rt});this.live.forEach(function(v){if(v.k==='c')v.d=Math.min(v.d,Math.max(.01,rt-v.t))});this.own=true},
 level:function(rt){var m=0;for(var i=this.live.length;i--;){var e=this.live[i];if(rt-e.t<2)m=Math.max(m,level(e,rt))}return m},
 say:function(rt){var b=null;this.live.forEach(function(e){if(e.t<=rt&&rt-e.t<Math.max(.45,e.d+.2)&&(!b||e.t>=b.t-.001))b=e});return b&&SAY[b.n]},
 w:function(s,x,y,z,c,wt,al){var g=this.x;g.font=(wt||400)+' '+z+'px '+F;g.fillStyle=c;g.textAlign=al||'left';g.fillText(s,x,y)},
 marks:function(L,t0,off,y,h,a,upto){var g=this.x,PX=PW/ROW;L.forEach(function(e){var t=e.t-t0-off;if(e.t-t0>upto||t>ROW||t+e.d<0)return;var x=t*PX;if(e.k==='c'){var n=Math.max(2,Math.ceil(e.d*PX/2)),i;for(i=0;i<n;i++){var tt=e.t+e.d*i/n;if(tt-t0>upto)break;var hh=level(e,tt+1e-6)*h,xx=x+i*e.d*PX/n;if(xx<0||xx>PW)continue;g.fillStyle=col(e.s,a*.5);g.fillRect(xx,y-hh,e.d*PX/n+.4,hh)}}else if(x>=-2&&x<PW){g.fillStyle=col(e.s,a);g.fillRect(x,y-e.i*h,3.4,e.i*h)}})},
 draw:function(f){var g=this.x,s=this,rt=f.rt,on=f.phase==='forging'||f.phase==='done',t=on?rt-this.t0:-1,d=this.dpr;g.setTransform(d,0,0,d,0,0);g.clearRect(0,0,PW,874);
  var say=this.say(rt)||(f.phase==='done'?['Done','Your hand is still again']:['Ready','Press Forge your effort']);
  this.w('What your hand feels',0,58,15,MUT,500);this.w(say[0],0,96,32,INK,650);this.w(say[1],0,122,16,MUT);
  var v=this.level(rt);g.fillStyle='#2b2418';g.fillRect(0,140,PW,8);g.fillStyle=col(.5,1);g.fillRect(0,140,PW*v,8);
  this.w('Today: a soft tap, three knocks and a success buzz',0,186,14,MUT,500);g.fillStyle='#2b2418';g.fillRect(0,236,PW,1);TODAY.forEach(function(e){g.fillStyle=col(e[2],.9);g.fillRect(e[0]*PW/6.6,236-e[1]*36,3.4,e[1]*36)});
  this.w('A blow for every muscle, with full haptics',0,276,14,MUT,500);
  var top=350,gap=92,H=58,rows=Math.max(3,Math.ceil(this.score.end/ROW));
  for(var i=0;i<3;i++){var y=top+i*gap;g.fillStyle='#2b2418';g.fillRect(0,y,PW,1);var off=i*ROW;
   if(!this.own)this.marks(this.score.list,0,off,y,H,on?.24:.8,1e9);
   if(on){this.marks(this.live,this.t0,off,y,H,1,t);if(f.phase!=='done'&&t>=off&&t<off+ROW){g.fillStyle='#FFF6CD';g.fillRect((t-off)*PW/ROW,y-H-8,1.5,H+14)}}}
  var names=this.names||(this.names=this.label());if(!this.own)names.forEach(function(n){var i=Math.floor(n[0]/ROW);if(i<3)s.w(n[1],Math.min(PW-n[2],(n[0]-i*ROW)*PW/ROW),top+i*gap+17,12,DIM)});
  var ly=610;this.w('Taller is stronger',0,ly,13,MUT);var gr=g.createLinearGradient(196,0,330,0);[0,.5,1].forEach(function(q){gr.addColorStop(q,col(q,1))});this.w('Dull',160,ly,13,MUT);g.fillStyle=gr;g.fillRect(196,ly-9,134,9);this.w('Crisp',340,ly,13,MUT);
  var K=[['Knock','One hit. Any strength, from a dull thud to a crisp click.'],['Rumble','Lasts as long as we like, and can swell, fade or shake.'],['Layers','Crack, weight and ring together make one hammer blow.'],['Touch','It answers your finger: hold the last blow up, then let go.'],['Silence','A still moment before each hit makes the hit feel harder.']];
  K.forEach(function(k,i){var y=655+i*37;s.w(k[0],0,y,15,INK,600);s.w(k[1],72,y,13.5,MUT)})},
 label:function(){var L=this.score.list,o=[],b=0,seen={};L.forEach(function(e){if(e.n==='blow'&&!b){b=1;o.push([e.t,'Eight blows, building up',150])}else if(e.n!=='blow'&&{strain:1,final:1,rise:1}[e.n]&&!seen[e.n]){seen[e.n]=1;o.push([e.t,{strain:'The strain',final:'The last blow, then coins',rise:'The Kinetic rises'}[e.n],{strain:70,final:150,rise:100}[e.n]])}});return o}};
// hear the buzz too, when Sound is on: about what a phone makes on a table
function Buzz(){this.o=null}Buzz.prototype.set=function(snd,v){if(!snd.on||!snd.c){if(this.g)this.g.gain.value=0;return}if(!this.o){var c=snd.c;this.o=c.createOscillator();this.o.type='triangle';this.o.frequency.value=165;this.g=c.createGain();this.g.gain.value=0;this.o.connect(this.g);this.g.connect(snd.g);this.o.start()}this.g.gain.setTargetAtTime(v*.3,snd.c.currentTime,.006)};
window.IronFeel={Panel:Panel,Buzz:Buzz,level:level,rehearse:rehearse}})();
