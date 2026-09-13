// Presentation-only prototype. All numbers belong to the same fictional character.
const art = '../../../Apps/Shared/SkillAssets.xcassets/';
const skillArt = '../../../Apps/Shared/SkillIcons.xcassets/';
const coin = '../../../Apps/Shared/KineticsAssets.xcassets/KineticCoin.imageset/KineticCoin.png';
const sword = art+'Equipment/EquipmentWeapon.imageset/EquipmentWeapon@3x.png';
const book = '<svg class="book-art" viewBox="0 0 32 32" aria-hidden="true" shape-rendering="crispEdges"><path fill="#14160e" d="M2 6h10v2h8V6h10v21H20v2h-8v-2H2z"/><path fill="#705135" d="M3 8h9v2h8V8h9v17h-9v2h-8v-2H3z"/><path fill="#d1b777" d="M5 6h7v2h3v16h-3v-2H5zm15 2h3V6h5v16h-8v2h-3V8z"/><path fill="#f0d99b" d="M6 7h5v2h3v11h-3v-1H6zm15 2h3V7h3v12h-6v1h-3V9z"/><path fill="#927946" d="M7 11h5v1H7zm0 3h5v1H7zm13-3h5v1h-5zm0 3h5v1h-5z"/><path fill="#8e3928" d="M19 8h3v15h-1v-2h-2z"/></svg>';
const bell='<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M10 3h4v2h3v3h2v8h2v3H3v-3h2V8h2V5h3zM9 20h6v2H9z" fill="currentColor"/></svg>';
const skills=[['Chest',24],['Back',24],['Shoulders',20],['Biceps',22],['Triceps',22],['Forearms',1],['Core',18],['Quads',20],['Hamstrings',16],['Glutes',10],['Calves',10],['Endurance',1],['Flexibility',1],['Conditioning',1],['Prayer',1]];
const nonLifting=new Set(['Endurance','Conditioning','Flexibility','Prayer']);
function fitness(data) {
  const values=Object.fromEntries(data), lifts=data.filter(([name])=>!nonLifting.has(name)).map(([,level])=>level);
  return Math.floor(.25*lifts.reduce((a,b)=>a+b,0)/lifts.length+.25*Math.min(...lifts)+.2*(values.Endurance+values.Conditioning)+.05*(values.Flexibility+values.Prayer)+1e-10);
}
const total=skills.reduce((sum,[,level])=>sum+level,0), level=fitness(skills);
function nextLevels(name) {
  const current=skills.find(([n])=>n===name)[1];
  for(let amount=1;current+amount<=99;amount++) {
    if(fitness(skills.map(([n,l])=>[n,l+(n===name?amount:0)]))>level) return [name,current,current+amount,amount];
  }
  return null;
}
const routes=['Forearms','Endurance','Conditioning'].map(nextLevels).filter(Boolean);
const screens=[{id:'a',tab:'Home',page:null,popover:null},{id:'b',tab:'Log',page:null,popover:null},{id:'c',tab:'Wiki',page:null,popover:null}];
function image(src,alt='') { return '<img src="'+src+'" alt="'+alt+'">'; }
function skillImage(name) { return image(skillArt+'Skill'+name+'.imageset/Skill'+name+'.png'); }
function navigation(screen,names,position) {
 return '<nav class="rail '+position+'" aria-label="'+position+' navigation">'+names.map(name=>'<button class="nav '+(screen.tab===name?'active ':'')+(name==='Map'?'locked':'')+'" data-tab="'+name+'" aria-label="'+name+'" aria-pressed="'+(screen.tab===name)+'"'+(name==='Map'?' disabled':'')+'>'+(name==='Wiki'?book:image(art+'Navigation/Nav'+name+'.imageset/Nav'+name+'@3x.png'))+'<span>'+name.toUpperCase()+'</span></button>').join('')+'</nav>';
}
function title(text,showBell=false) { return '<div class="title-line"><h3>'+text+'</h3>'+(showBell?'<button class="bell" data-notifications aria-label="Notifications">'+bell+'</button>':'')+'</div>'; }
function hero() { return '<div class="fitness-hero"><span class="hero-label">FITNESS LEVEL</span><button class="fitness-trigger" data-fitness="hero" aria-label="Fitness level '+level+'. Show next-level requirements">'+image(sword)+'<span>'+level+'</span><span class="disclose">▾</span></button><p class="hero-next">Next level · '+(level+1)+'</p></div>'; }
function workouts() { return '<p class="quiet-heading">TODAY</p><button class="workout-row" data-workout>'+image(art+'Navigation/NavLog.imageset/NavLog@3x.png')+'<span><strong>Upper body</strong><small>10:42 · 48 minutes</small></span><span class="xp">+8,240 XP</span></button><p class="quiet-heading" style="margin-top:20px">YESTERDAY</p><button class="workout-row" data-workout>'+skillImage('Quads')+'<span><strong>Leg day</strong><small>18:06 · 52 minutes</small></span><span class="xp">+6,120 XP</span></button>'; }
function home(screen) {
 return title('HOME',true)+'<div class="panel-scroll">'+hero()+(screen.id==='a'?'<button class="home-wiki" data-open-wiki>'+book+'<span><strong>Adventurer’s Wiki</strong><small>Know your skills, rewards and resources</small></span><span class="arrow">›</span></button>':'')+'<p class="quiet-heading">YOUR SKILLS</p><div class="preview-skills">'+skills.slice(0,3).map(([name,n])=>'<div class="preview-skill">'+skillImage(name)+'<span>'+name+' <b>'+n+'</b></span></div>').join('')+'</div>'+workouts()+'</div>';
}
function skillsPanel() {
 return title('SKILLS')+'<button class="skills-fitness" data-fitness="hero" aria-label="Fitness level 5. Show next-level requirements">Fitness level '+level+' <span>▾</span></button><div class="skills-grid">'+skills.map(([name,n],i)=>'<button class="skill-tile" data-skill="'+name+'" aria-label="'+name+', level '+n+'"><span class="skill-name">'+name+'</span><span class="skill-pair">'+skillImage(name)+'<span class="skill-level">'+n+'<small>/'+n+'</small></span></span><span class="skill-meter"><span style="width:'+(n===1?0:23+i*4)+'%"></span></span></button>').join('')+'</div><div class="skills-total" aria-label="Total level '+total+'">Total level: '+total+'</div>';
}
const chapters=[['fitness','Fitness & total level','Why the two numbers are different',sword],['skills','Skills & XP','Training, levels and progress',skillArt+'SkillChest.imageset/SkillChest.png'],['kinetics','Kinetics','Forging coins and filling your pouch',coin],['energy','Energy','Recovery and your reserves',art+'Energy/RecoveryEnergyBoot.imageset/RecoveryEnergyBoot@3x.png'],['movement','Move Points','Movement and your journey',art+'Navigation/NavMap.imageset/NavMap@3x.png'],['equipment','Equipment','Your bag, worn items and bonuses',art+'Navigation/NavEquipment.imageset/NavEquipment@3x.png']];
function logSwitch(screen) { return '<div class="subtabs" role="tablist" aria-label="Log sections"><button role="tab" data-log-section="workouts" aria-selected="'+(screen.page!=='index')+'">Workouts</button><button role="tab" data-log-section="wiki" aria-selected="'+(screen.page==='index')+'">Wiki</button></div>'; }
function wikiIndex(screen) {
 const embedded=screen.id==='b'&&screen.tab==='Log';
 return title(embedded?'ADVENTURE LOG':'WIKI',embedded)+(embedded?logSwitch(screen):screen.id==='a'?'<button class="back" data-back>‹ Home</button>':'')+'<div class="panel-scroll"><p class="wiki-intro">A field guide to your progress.</p>'+chapters.map(([id,name,description,icon])=>'<button class="wiki-chapter" data-article="'+id+'">'+image(icon)+'<span><strong>'+name+'</strong><small>'+description+'</small></span><span class="arrow">›</span></button>').join('')+'</div>';
}
function nextOptions() { return routes.map(([name,current,target,amount])=>'<div class="level-option"><span>'+name+' <small>+'+amount+' levels</small></span><strong>'+current+' → '+target+'</strong></div>').join(''); }
function article(id) {
 if(id==='fitness') return '<button class="back" data-index>‹ Wiki</button><div class="panel-scroll article"><h3>Fitness & total level</h3><p>Two views of your training: everything you have earned, and how evenly your skills have grown.</p><div class="comparison"><div><strong>'+total+'</strong><span>Total level</span></div><div><strong>'+level+'</strong><span>Fitness level</span></div></div><h4>Why is Fitness '+level+'?</h4><p>Total level adds all 15 skills. Fitness gives more weight to balanced training, including your lowest lifting skill.</p><div class="calculation"><div><span>Lifting average · 17 × 25%</span><b>4.25</b></div><div><span>Lowest lifting · 1 × 25%</span><b>0.25</b></div><div><span>Cardio average · 1 × 40%</span><b>0.40</b></div><div><span>Flexibility / Prayer · 1 × 10%</span><b>0.10</b></div><div class="result"><span>Rounded down to a whole level</span><b>5</b></div></div><h4>Reach Fitness level 6</h4><p>Any one of these changes would be enough at your current skill levels:</p>'+nextOptions()+'<p class="source-note">These are alternatives. Smaller gains across several skills can also combine.</p><button class="article-link" data-article="skills">Skills & XP →</button></div>';
 const content={skills:['Skills & XP','Each skill grows through XP earned from training. Total level adds together the levels of all fifteen skills.','Levels 1–99','Level requirements rise as you progress. Open a skill to see its workout history and XP remaining to the next level.'],kinetics:['Kinetics','Every 4,000 eligible workout XP forges one Kinetic. Your skill XP stays with your skills.','Your coin pouch','Coins occupy one inventory slot. At 16 they become a light pouch; at 60 a full pouch; at 250 an overflowing pouch. Drag the slot to arrange your bag.'],energy:['Energy','Energy represents recovery. It is a separate resource from health, Move Points and Kinetics.','Reading your reserves','Energy ranges from 0 to 100. The boot in your resource island shows your current reserves. Recovery replenishes them over time.'],movement:['Move Points','Move Points belong to movement and your journey. They are separate from Kinetics.','The road ahead','Move Points are a resource for travel. Kinetics are your coins. The map is currently locked.'],equipment:['Equipment','The Inventory holds the items you carry. Equipped items appear in Equipment and leave the bag.','Arrange your inventory','Drag an item to an empty slot to move it. Drop it on another item to swap their positions. Your arrangement is saved.']}[id];
 return '<button class="back" data-index>‹ Wiki</button><div class="panel-scroll article"><h3>'+content[0]+'</h3><p>'+content[1]+'</p><h4>'+content[2]+'</h4><p>'+content[3]+'</p><button class="article-link" data-article="fitness">Fitness & total level →</button></div>';
}
function panel(screen) {
 if(screen.page==='notifications') return title('NOTIFICATIONS')+'<button class="back" data-back>‹ Back</button><div class="notice">Chest reached level 24<br><br>Upper body complete · +8,240 XP</div>';
 if(screen.page==='workout') return '<button class="back" data-back>‹ Adventure Log</button>'+title('UPPER BODY')+'<div class="notice">48 minutes · +8,240 XP<br>Chest · Back · Shoulders</div>';
 if(screen.page?.startsWith('skill:')) {const name=screen.page.slice(6),n=skills.find(([key])=>key===name)[1];return '<button class="back" data-back>‹ Skills</button>'+title(name.toUpperCase())+'<div class="fitness-hero">'+skillImage(name)+'<span class="hero-label">LEVEL '+n+'</span></div><button class="article-link" data-article="skills">How skill levels work →</button>';}
 if(screen.page==='index') return wikiIndex(screen);
 if(screen.page?.startsWith('article:')) return article(screen.page.slice(8));
 if(screen.tab==='Skills') return skillsPanel();
 if(screen.tab==='Home') return home(screen);
 if(screen.tab==='Wiki') return wikiIndex(screen);
 if(screen.tab==='Log') return title('ADVENTURE LOG',true)+(screen.id==='b'?logSwitch(screen):'')+'<div class="panel-scroll">'+workouts()+'</div>';
 if(screen.tab==='Equipment') return title('EQUIPMENT')+hero()+'<div class="equipment-presentation">'+image(art+'EquipmentIronboundBarbell.imageset/EquipmentIronboundBarbell@3x.png')+'<p class="quiet-heading">IRONBOUND BARBELL · EQUIPPED</p></div>';
 if(screen.tab==='Inventory') return title('INVENTORY')+'<div class="bag">'+Array.from({length:28},(_,i)=>'<div>'+(i===0?image('../../../Apps/Shared/KineticsAssets.xcassets/KineticsCoinPile.imageset/KineticsCoinPile.png')+'<span>8</span>':'')+'</div>').join('')+'</div><div class="skills-total">1 of 28 slots used</div>';
 if(screen.tab==='Settings') return title('SETTINGS')+'<div class="notice">Connection<br><br>Notifications<br><br>Workout diagnostics</div>';
 return title('QUESTS')+'<p class="simple-empty">Quests are locked</p>';
}
function popover(screen) { return '<div class="help-layer '+(screen.popover==='island'?'from-island':'')+'"><button class="help-scrim" data-dismiss-help aria-label="Dismiss Fitness explanation"></button><section class="fitness-popover" role="dialog" aria-label="Next Fitness level"><h4>Next Fitness level: '+(level+1)+'</h4><p>Any one of these would get you there:</p>'+nextOptions()+'<button class="article-link" data-article="fitness">How Fitness works →</button></section></div>'; }
function render(screen) {
 const top=screen.id==='c'?['Skills','Wiki','Inventory','Equipment']:['Skills','Quests','Inventory','Equipment'];
 const phone=document.getElementById('phone-'+screen.id);
 phone.innerHTML='<div class="status"><span>10:57</span><span class="status-icons">▥ ▰</span></div><div class="world"></div>'+navigation(screen,top,'top')+'<section class="panel"><div class="panel-content">'+panel(screen)+'</div></section><div class="island" aria-label="Resources"><span class="resource">'+image(art+'WatchHitPoints.imageset/WatchHitPoints@3x.png')+'36</span><button class="resource sword" data-fitness="island" aria-label="Fitness level 5. Show next-level requirements">'+image(sword)+'5</button><span class="resource">'+image(art+'Energy/RecoveryEnergyBoot.imageset/RecoveryEnergyBoot@3x.png')+'72</span><span class="resource">'+image(coin)+'8</span></div>'+navigation(screen,['Map','Home','Log','Settings'],'bottom')+(screen.popover?popover(screen):'')+'<div class="home-indicator"></div>';
 placeHelp(screen);
}
function placeHelp(screen) {
 const phone=document.getElementById('phone-'+screen.id), layer=phone.querySelector('.help-layer'), popup=phone.querySelector('.fitness-popover');
 if(!layer||!popup||screen.popover==='island') return;
 const anchor=phone.querySelector('[data-fitness="hero"]');
 if(anchor){const bounds=layer.getBoundingClientRect();popup.style.top=Math.max(10,Math.min(anchor.getBoundingClientRect().bottom-bounds.top+12,bounds.height-popup.offsetHeight-8))+'px';}
}
function openWiki(screen,page='index') { screen.tab=screen.id==='c'?'Wiki':screen.id==='b'?'Log':'Home';screen.page=page;screen.popover=null; }
function route(screen,target) {
 if(target.hasAttribute('data-tab')) {const tab=target.dataset.tab;screen.tab=tab;screen.page=null;screen.popover=null;}
 else if(target.hasAttribute('data-fitness')) {screen.popover=screen.popover?null:target.dataset.fitness;}
 else if(target.hasAttribute('data-dismiss-help')) screen.popover=null;
 else if(target.hasAttribute('data-open-wiki')||target.hasAttribute('data-index')) openWiki(screen);
 else if(target.hasAttribute('data-article')) openWiki(screen,'article:'+target.dataset.article);
 else if(target.hasAttribute('data-log-section')) {screen.page=target.dataset.logSection==='wiki'?'index':null;screen.popover=null;}
 else if(target.hasAttribute('data-back')) {screen.page=null;screen.popover=null;}
 else if(target.hasAttribute('data-skill')) screen.page='skill:'+target.dataset.skill;
 else if(target.hasAttribute('data-workout')) screen.page='workout';
 else if(target.hasAttribute('data-notifications')) screen.page='notifications';
 render(screen);
 const dialog=document.querySelector('#phone-'+screen.id+' .fitness-popover');
 if(dialog) dialog.querySelector('button').focus({preventScroll:true});
}
screens.forEach(screen=>{render(screen);document.getElementById('phone-'+screen.id).addEventListener('click',event=>{const button=event.target.closest('button');if(button&&!button.disabled)route(screen,button);});});
document.querySelectorAll('[data-scene]').forEach(button=>button.addEventListener('click',()=>{
 const scene=button.dataset.scene;
 document.querySelectorAll('[data-scene]').forEach(item=>item.setAttribute('aria-pressed',String(item===button)));
 screens.forEach(screen=>{
   screen.page=null;screen.popover=null;
   if(scene==='entry') screen.tab=screen.id==='a'?'Home':screen.id==='b'?'Log':'Wiki';
   if(scene==='skills') screen.tab='Skills';
   if(scene==='fitness'){screen.tab='Home';screen.popover='hero';}
   if(scene==='article')openWiki(screen,'article:fitness');
   render(screen);
 });
}));
document.addEventListener('keydown',event=>{if(event.key==='Escape')screens.forEach(screen=>{if(screen.popover){screen.popover=null;render(screen);}});});
document.querySelectorAll('[data-option]').forEach(button=>button.addEventListener('click',()=>{
 document.querySelectorAll('[data-option]').forEach(item=>item.setAttribute('aria-pressed',String(item===button)));
 document.querySelectorAll('.option').forEach(option=>option.classList.toggle('focused-option',option.id==='option-'+button.dataset.option));
 screens.forEach(placeHelp);
}));

window.addEventListener('resize',()=>screens.forEach(placeHelp));
