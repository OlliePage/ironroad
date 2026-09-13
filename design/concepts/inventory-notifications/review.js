// Local design prototype. Uses sample data only; no app/server mutation.
const art = '../../../Apps/Shared/SkillAssets.xcassets/';
const skillArt = '../../../Apps/Shared/SkillIcons.xcassets/';
const coin = '../../../Apps/Shared/KineticsAssets.xcassets/KineticCoin.imageset/KineticCoin.png';
const weapon = art + 'EquipmentIronboundBarbell.imageset/EquipmentIronboundBarbell@3x.png';
const bell = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M10 3h4v2h3v3h2v8h2v3H3v-3h2V8h2V5h3z" fill="currentColor"/><path d="M9 20h6v2H9z" fill="currentColor"/><path d="M8 9h2v6H8z" fill="#f5e1a5" opacity=".5"/></svg>';
const stages = [
  ['Single coin', '1', coin, 'single'],
  ['Three coins', '3', '../coin-pouch/coins-three.png', 'stack'],
  ['Coin pile', '15', '../coin-pouch/coins-pile.png', 'pile'],
  ['Light pouch', '16', '../coin-pouch/pouch-light.png', 'light'],
  ['Full pouch', '60', '../coin-pouch/pouch-full.png', 'full'],
  ['Overflowing', '250', '../coin-pouch/pouch-overflowing-v2.png', 'overflow']
];
let stage = 3;
const inventoryStorageKey = 'ironroad-design-inventory-v1';
function loadInventory() {
  try {
    const saved=JSON.parse(localStorage.getItem(inventoryStorageKey));
    if(Array.isArray(saved)&&saved.length===28&&saved.every(item=>item===null||item==='currency'||item==='weapon')&&saved.filter(item=>item==='currency').length===1&&saved.filter(item=>item==='weapon').length<=1) return saved;
  } catch {}
  return ['currency',...Array(27).fill(null)];
}
let bag=loadInventory();
let equipped=!bag.includes('weapon');
function saveInventory() { try { localStorage.setItem(inventoryStorageKey,JSON.stringify(bag)); } catch {} }
function moveItem(from,to) {
  if(from===to||!bag[from]||to<0||to>=28) return;
  [bag[from],bag[to]]=[bag[to],bag[from]];
  saveInventory();
  document.getElementById('inventory-announcement').textContent='Item moved to slot '+(to+1)+'.';
}
const seed = [
  {id:'upper', title:'Upper body complete', copy:'+8,240 XP · 2 Kinetics', time:'10:42', group:'Today', icon:coin, read:false, workout:'upper'},
  {id:'chest', title:'Chest reached level 24', copy:'From your upper-body workout', time:'10:42', group:'Today', icon:skillArt+'SkillChest.imageset/SkillChest.png', read:false, workout:'upper'},
  {id:'legs', title:'Leg day complete', copy:'+6,120 XP · 1 Kinetic', time:'18:06', group:'Yesterday', icon:coin, read:true, workout:'legs'}
];
const storageKey = 'ironroad-design-notifications-v1';
function loadNotifications() {
  try {
    const stored = JSON.parse(localStorage.getItem(storageKey));
    if (!Array.isArray(stored)) return seed.map(n=>({...n}));
    return seed.filter(n=>stored.some(s=>s.id===n.id)).map(n=>({...n,read:stored.find(s=>s.id===n.id).read===true}));
  } catch { return seed.map(n=>({...n})); }
}
let notifications = loadNotifications();
let undo = null;
const screens = [
  {id:'inventory-phone', tab:'Inventory', tray:false, detail:null},
  {id:'notification-phone', tab:'Log', tray:true, detail:null}
];
// Match ShellDestination.topRow / bottomRow; navigation order is outside this redesign.
const tabs = ['Skills','Quests','Inventory','Equipment','Map','Home','Log','Settings'];
function saveNotifications() {
  try { localStorage.setItem(storageKey,JSON.stringify(notifications.map(n=>({id:n.id,read:n.read})))); } catch {}
}
function image(src,alt,klass) { return '<img src="'+src+'" alt="'+(alt||'')+'"'+(klass?' class="'+klass+'"':'')+'>'; }
function nav(names,screen,position) {
  return '<nav class="rail '+position+'" aria-label="'+position+' tabs">'+names.map(name=>'<button class="nav '+(screen.tab===name&&!screen.detail?'active ':'')+(name==='Map'?'locked':'')+'" data-tab="'+name+'" aria-pressed="'+(screen.tab===name&&!screen.detail)+'"'+(name==='Map'?' disabled aria-label="Map, locked"':'')+'>'+image(art+'Navigation/Nav'+name+'.imageset/Nav'+name+'@3x.png')+'<span>'+name.toUpperCase()+'</span></button>').join('')+'</nav>';
}
function currencyCell(index) {
  const s = stages[stage];
  return '<div class="slot currency" data-slot="'+index+'" data-item="currency" role="button" tabindex="0" aria-describedby="reorder-help" aria-label="Slot '+(index+1)+', '+s[1]+' Kinetics. Drag to move.">'+image(s[2],s[0],s[3])+'<span class="count">'+formatKinetics(s[1])+'</span></div>';
}
function inventoryPanel() {
  const cells=bag.map((item,i)=>item==='currency'?currencyCell(i):item==='weapon'
    ? '<button class="slot weapon" data-slot="'+i+'" data-item="weapon" data-action="equip" aria-describedby="reorder-help" aria-label="Slot '+(i+1)+', Ironbound barbell. Drag to move, tap to equip.">'+image(weapon,'Ironbound barbell')+'</button>'
    : '<div class="slot" data-slot="'+i+'" aria-label="Empty inventory slot '+(i+1)+'"></div>').join('');
  return '<h3>INVENTORY</h3><div class="inventory">'+cells+'</div><div class="summary">'+bag.filter(Boolean).length+' OF 28 SLOTS USED</div>';
}
function equipmentPanel() {
  const sockets = [['Head',50,10.7],['Cape',28,29.9],['Neck',50,29.9],['Ammunition',72,29.9],['Weapon',20,48.9],['Body',50,48.9],['Shield',80,48.9],['Legs',50,68.6],['Hands',20,88.2],['Feet',50,88.2],['Ring',80,88.2]];
  return '<h3>EQUIPMENT</h3><div class="equipment-grid">'+sockets.map(([name,x,y])=>{
    const occupied = name==='Weapon'&&equipped;
    const src=occupied?weapon:art+'Equipment/Equipment'+name+'.imageset/Equipment'+name+'@3x.png';
    return '<div class="worn-slot '+(occupied?'':'empty')+'" style="left:'+x+'%;top:'+y+'%" aria-label="'+name+': '+(occupied?'Ironbound barbell':'empty')+'">'+image(src)+'</div>';
  }).join('')+'</div><div class="equipment-summary">'+(equipped?'1':'0')+' OF 11 SLOTS EQUIPPED</div>'+(equipped?'<div class="item-caption"><span>Ironbound barbell</span><button data-action="unequip">Unequip</button></div>':'');
}
function logPanel() {
  return '<h3>ADVENTURE LOG</h3><p class="section-label">TODAY</p><button class="workout-row" data-workout="upper">'+image(art+'Navigation/NavLog.imageset/NavLog@3x.png')+'<span><strong>Upper body</strong><small>10:42 · 48 min</small></span><span class="xp">8,240</span></button><p class="section-label">YESTERDAY</p><button class="workout-row" data-workout="legs">'+image(art+'Navigation/NavLog.imageset/NavLog@3x.png')+'<span><strong>Leg day</strong><small>18:06 · 52 min</small></span><span class="xp">6,120</span></button>';
}
function detailPanel(id) {
  const upper=id==='upper';
  return '<button class="simple-back" data-action="back">‹ Adventure Log</button><div class="workout-detail"><p>'+(upper?'TODAY · 10:42':'YESTERDAY · 18:06')+'</p><h4>'+(upper?'Upper body':'Leg day')+'</h4><p>'+(upper?'48':'52')+' minutes</p><div class="workout-rewards"><span>'+(upper?'8,240':'6,120')+' XP</span><span>'+image(coin)+' '+(upper?'2':'1')+' Kinetic'+(upper?'s':'')+'</span></div><div class="skill-lines">'+(upper?'<div><span>Chest</span><span>+3,600 XP</span></div><div><span>Shoulders</span><span>+2,320 XP</span></div><div><span>Triceps</span><span>+2,320 XP</span></div>':'<div><span>Quads</span><span>+3,200 XP</span></div><div><span>Hamstrings</span><span>+1,760 XP</span></div><div><span>Calves</span><span>+1,160 XP</span></div>')+'</div></div>';
}
function skillsPanel() {
  const skills = [['Chest',24],['Back',23],['Shoulders',21],['Biceps',22],['Triceps',21],['Forearms',16],['Core',19],['Quads',23],['Hamstrings',21],['Glutes',20],['Calves',18],['Endurance',17],['Flexibility',14],['Conditioning',15],['Prayer',13]];
  return '<h3>SKILLS</h3><div class="skills-grid">'+skills.map(([name,level])=>'<div class="skill-tile">'+image(skillArt+'Skill'+name+'.imageset/Skill'+name+'.png',name)+'<span>'+level+'</span></div>').join('')+'</div>';
}
function panel(screen) {
  if(screen.detail) return detailPanel(screen.detail);
  if(screen.tab==='Inventory') return inventoryPanel();
  if(screen.tab==='Equipment') return equipmentPanel();
  if(screen.tab==='Log') return logPanel();
  if(screen.tab==='Skills') return skillsPanel();
  if(screen.tab==='Settings') return '<h3>SETTINGS</h3><div class="settings-row">Profile</div><div class="settings-row">Notifications</div><div class="settings-row">Workout diagnostics</div><div class="settings-row">Connection</div>';
  if(screen.tab==='Quests') return '<h3>QUESTS</h3><div class="quiet-empty">No active quests.</div>';
  return '';
}
function trayHTML(screen) {
  const unread=notifications.filter(n=>!n.read).length;
  let lastGroup='';
  const entries=notifications.map(n=>{
    const heading=n.group!==lastGroup?'<p class="day-label">'+n.group+'</p>':'';
    lastGroup=n.group;
    return heading+'<button class="notification-row" data-notification="'+n.id+'" data-read="'+n.read+'" aria-label="'+n.title+', '+(n.read?'read':'unread')+'"><span class="notification-icon">'+image(n.icon)+'</span><span><strong class="notification-title">'+n.title+'</strong><span class="notification-copy">'+n.copy+'</span><span class="notification-time">'+n.time+'</span></span><span class="unread-dot"></span></button>';
  }).join('');
  return '<div class="sheet-layer"><button class="sheet-scrim" data-action="close-tray" tabindex="-1" aria-label="Dismiss notifications"></button><section class="tray '+(screen.justOpened?'entering':'')+'" role="dialog" aria-label="Notifications"><div class="tray-heading"><h3>Notifications</h3></div><div class="tray-subtitle" aria-live="polite">'+(notifications.length?(unread?unread+' unread':'All read'):'')+'</div><div class="tray-actions"><button data-action="read-all"'+(unread?'':' disabled')+'>Mark all as read</button><button class="clear" data-action="clear-all"'+(notifications.length?'':' disabled')+'>Clear all</button></div><div class="notification-list">'+(notifications.length?entries:'<div class="empty-tray">'+bell+'<strong>All clear.</strong></div>')+'</div>'+(undo?'<div class="undo-line"><span>Notifications cleared</span><button data-action="undo">Undo</button></div>':'')+'</section></div>';
}
function renderPhone(screen) {
  const showBell=screen.tab==='Home'||screen.tab==='Log';
  if(!showBell) screen.tray=false;
  document.getElementById(screen.id).classList.toggle('has-notifications',showBell);
  const unread=notifications.filter(n=>!n.read).length;
  const content=panel(screen);
  const bellButton=showBell?'<button class="bell-button" data-action="toggle-tray" aria-expanded="'+screen.tray+'" aria-label="'+(screen.tray?'Close notifications':'Notifications')+(unread?', '+unread+' unread':'')+'">'+bell+(unread?'<span class="bell-badge">'+unread+'</span>':'')+'</button>':'';
  document.getElementById(screen.id).innerHTML='<div class="status"><span>10:57</span><span class="status-icons">▥ ▰</span></div><div class="app-surface"'+(screen.tray?' inert':'')+'><div class="world"></div>'+nav(tabs.slice(0,4),screen,'top')+(content?'<section class="panel">'+content+'</section>':'')+'<div class="island"><span class="resource">'+image(art+'WatchHitPoints.imageset/WatchHitPoints@3x.png','','heart')+'36</span><span class="resource">'+image(art+'Energy/RecoveryEnergyBoot.imageset/RecoveryEnergyBoot@3x.png')+'72</span><span class="resource">'+image(coin)+formatKinetics(stages[stage][1])+'</span></div>'+nav(tabs.slice(4),screen,'bottom')+'</div>'+bellButton+(screen.tray?trayHTML(screen):'')+'<div class="home-indicator"></div>';
}
function renderAll() { screens.forEach(screen=>{renderPhone(screen);screen.justOpened=false;}); }
function focusAction(screen,action) {
  const phone=document.getElementById(screen.id);
  const target=phone.querySelector('[data-action="'+action+'"]:not(:disabled)')||phone.querySelector('.tray button:not(:disabled)')||phone.querySelector('.bell-button');
  target?.focus({preventScroll:true});
}
screens.forEach(screen=>{
  const root=document.getElementById(screen.id);
  let itemDrag=null;
  let suppressTapUntil=0;
  root.addEventListener('dragstart',event=>event.preventDefault());
  root.addEventListener('pointerdown',event=>{
    const cell=event.target.closest('.inventory [data-item]');
    if(!cell||screen.tray||event.button!==0) return;
    event.preventDefault();cell.focus({preventScroll:true});root.setPointerCapture(event.pointerId);
    itemDrag={from:Number(cell.dataset.slot),x:event.clientX,y:event.clientY,cell,ghost:null,target:null};
  });
  root.addEventListener('pointermove',event=>{
    if(!itemDrag) return;
    if(!itemDrag.ghost&&Math.hypot(event.clientX-itemDrag.x,event.clientY-itemDrag.y)<5) return;
    if(!itemDrag.ghost) {
      const rect=itemDrag.cell.getBoundingClientRect();
      const ghost=itemDrag.cell.cloneNode(true);
      ghost.classList.add('drag-ghost');ghost.removeAttribute('tabindex');ghost.setAttribute('aria-hidden','true');
      ghost.style.width=rect.width+'px';ghost.style.height=rect.height+'px';
      document.body.append(ghost);itemDrag.ghost=ghost;itemDrag.cell.classList.add('drag-source');
    }
    itemDrag.ghost.style.left=event.clientX+'px';itemDrag.ghost.style.top=event.clientY+'px';
    const target=document.elementFromPoint(event.clientX,event.clientY)?.closest('.inventory [data-slot]');
    root.querySelectorAll('.drop-target').forEach(cell=>cell.classList.remove('drop-target'));
    itemDrag.target=target&&root.contains(target)?target:null;
    itemDrag.target?.classList.add('drop-target');
  });
  function endItemDrag(event) {
    if(!itemDrag) return;
    const active=itemDrag;itemDrag=null;
    if(active.ghost) {
      suppressTapUntil=Date.now()+300;
      active.ghost.remove();
      if(event.type!=='pointercancel'&&active.target) moveItem(active.from,Number(active.target.dataset.slot));
      renderAll();
      const destination=active.target?active.target.dataset.slot:active.from;
      root.querySelector('[data-slot="'+destination+'"][data-item]')?.focus({preventScroll:true});
    } else if(event.type==='pointerup'&&bag[active.from]==='weapon') {
      // Pointer capture redirects click to the root; keep the sample tap action.
      equipped=true;bag[active.from]=null;saveInventory();renderAll();
    }
  }
  root.addEventListener('pointerup',endItemDrag);
  root.addEventListener('pointercancel',endItemDrag);
  root.addEventListener('click',event=>{
    if(Date.now()<suppressTapUntil) {event.preventDefault();return;}
    const button=event.target.closest('button');
    if(!button||button.disabled) return;
    if(button.dataset.tab) { screen.tab=screen.tab===button.dataset.tab?'Home':button.dataset.tab;screen.detail=null;renderPhone(screen);return; }
    if(button.dataset.workout) { screen.tab='Log';screen.detail=button.dataset.workout;renderPhone(screen);return; }
    if(button.dataset.notification) {
      const n=notifications.find(n=>n.id===button.dataset.notification);
      n.read=true;saveNotifications();screen.tray=false;screen.tab='Log';screen.detail=n.workout;renderAll();root.querySelector('.simple-back')?.focus({preventScroll:true});return;
    }
    const action=button.dataset.action;
    if(action==='toggle-tray') { screen.tray=!screen.tray;screen.justOpened=screen.tray; }
    if(action==='close-tray') screen.tray=false;
    if(action==='read-all') { notifications.forEach(n=>n.read=true);saveNotifications(); }
    if(action==='clear-all') { undo=notifications.map(n=>({...n}));notifications=[];saveNotifications(); }
    if(action==='undo') { notifications=undo||notifications;undo=null;saveNotifications(); }
    if(action==='equip') {equipped=true;const slot=bag.indexOf('weapon');if(slot>=0) bag[slot]=null;saveInventory();}
    if(action==='unequip') {const slot=bag.indexOf(null);if(slot>=0){equipped=false;bag[slot]='weapon';saveInventory();}}
    if(action==='back') { screen.detail=null;screen.tab='Log'; }
    renderAll();
    focusAction(screen,action==='toggle-tray'&&screen.tray?'read-all':action==='close-tray'?'toggle-tray':action);
  });
  root.addEventListener('keydown',event=>{
    const cell=event.target.closest('.inventory [data-item]');
    if(cell&&event.altKey&&['ArrowLeft','ArrowRight','ArrowUp','ArrowDown'].includes(event.key)) {
      event.preventDefault();
      const from=Number(cell.dataset.slot);
      const delta={ArrowLeft:-1,ArrowRight:1,ArrowUp:-4,ArrowDown:4}[event.key];
      const to=from+delta;
      if(to>=0&&to<28){moveItem(from,to);renderAll();root.querySelector('[data-slot="'+to+'"]')?.focus({preventScroll:true});}
      return;
    }
    if(!screen.tray) return;
    if(event.key==='Escape') { event.preventDefault();screen.tray=false;renderPhone(screen);focusAction(screen,'toggle-tray'); }
    if(event.key==='Tab') {
      const buttons=[root.querySelector('.bell-button'),...root.querySelectorAll('.tray button:not(:disabled)')];
      if(!buttons.length) return;
      if(event.shiftKey&&document.activeElement===buttons[0]) {event.preventDefault();buttons.at(-1).focus();}
      if(!event.shiftKey&&document.activeElement===buttons.at(-1)) {event.preventDefault();buttons[0].focus();}
    }
  });
});
function renderStages() {
  document.getElementById('stage-controls').innerHTML=stages.map((s,i)=>'<button class="stage-button" data-stage="'+i+'" aria-pressed="'+(i===stage)+'" aria-label="Preview '+s[0]+', '+s[1]+' Kinetics">'+image(s[2])+'<span>'+s[1]+'</span></button>').join('');
  document.getElementById('stage-description').textContent=stages[stage][0]+'. '+(stage===2?'Loose coins through 15 Kinetics.':stage===3?'The first pouch, earned at 16 Kinetics.':stage>3?'Preview amount only; this threshold is still undecided.':'One inventory slot.');
}
document.getElementById('stage-controls').addEventListener('click',event=>{
  const button=event.target.closest('[data-stage]');
  if(!button) return;
  stage=Number(button.dataset.stage);renderStages();renderAll();
  document.querySelector('[data-stage="'+stage+'"]').focus({preventScroll:true});
});
document.getElementById('reset-notifications').addEventListener('click',()=>{
  notifications=seed.map(n=>({...n}));undo=null;saveNotifications();
  screens[1].tray=true;screens[1].tab='Log';screens[1].detail=null;
  renderAll();
});
renderStages();renderAll();
