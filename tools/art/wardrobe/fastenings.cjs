// Shoulder closures, neck chains and the book's carrying strap. The
// back of a cloak is behind the whole figure, the front falls over both
// clavicles and under the cowl. All coordinates are on the standing rig.
const {Path2D,loadImage} = require('@napi-rs/canvas');

function stroke(g,d,passes) {
  g.lineCap='round';
  g.lineJoin='round';
  for (const [colour,width] of passes) {
    g.strokeStyle=colour;
    g.lineWidth=width;
    g.stroke(new Path2D(d));
  }
}

function cloak(g,id,two) {
  g.translate(two ? 389 : 497,two ? 204 : 211);
  if (two) g.rotate(-.077);
  const plaid=id==='belted_plaid';
  const [shadow,wool,light,trim]={
    tattered_cape:['#251912','#715439','#a88151','#c2975e'],
    chalked_cape:['#655248','#b1aba5','#f1e6d2','#9c7452'],
    cape_of_the_iron_bar:['#110f10','#403834','#766450','#d6a479'],
    cape_of_the_still_hour:['#0b1429','#1b3153','#446396','#e1ad60'],
    cape_of_the_long_road:['#141909','#344023','#667244','#dda757'],
    belted_plaid:['#1d271b','#49512b','#859042','#e3ad4a'],
  }[id];
  function fold(d,stops){
    const path=new Path2D(d);
    const shade=g.createLinearGradient(0,29,0,142);
    stops.forEach(([offset,colour])=>shade.addColorStop(offset,colour));
    g.fillStyle=shade;
    g.fill(path);
    stroke(g,d,[[shadow,3]]);
    if(plaid){
      g.save();
      g.clip(path);
      for(let x=-228;x<=148;x+=47) {
        const line='M'+x+' 28q39 36 35 104';
        stroke(g,line,[['#2117098c',23],['#bc8a38bb',11],['#2b2515aa',4]]);
      }
      stroke(g,'M-220 94Q-60 140 0 117Q80 97 217 99',[['#171909bb',27],['#ae7520ce',14],['#efbb64c2',3]]);
      g.restore();
    }
  }
  // Paint the underside, the gathered folds on each shoulder and the
  // rolled edging separately so no flat inventory cut crosses the chest.
  for (const side of [-1,1]) {
    g.save();
    g.scale(side,1);
    fold('M86 35Q122 51 167 58Q198 66 212 100Q170 97 156 139Q121 125 83 122Q30 116 4 102L0 76Q63 68 86 35Z',
      [[0,shadow],[.32,light],[.50,wool],[.64,shadow],[.86,wool],[1,shadow]]);
    fold('M69 21Q95 43 142 48Q175 51 188 69Q155 70 112 89Q51 120 0 98L-5 77Q65 56 69 21Z',
      [[0,shadow],[.19,wool],[.35,light],[.55,wool],[.8,shadow]]);
    stroke(g,'M68 27Q84 55 135 57 Q110 61 91 70Q42 94 5 85',[[shadow,9],[wool,6],[trim,2.9]]);
    stroke(g,'M14 105Q63 119 114 106 Q154 97 174 108',[[shadow,7],[trim,2.6]]);
    stroke(g,'M99 47Q143 59 161 59',[[light,3.9]]);
    g.restore();
  }
  const pin=plaid ? [90,84] : [0,86];
  const x=pin[0], y=pin[1];
  const brass=g.createRadialGradient(x-8,y-9,0,x,y,23);
  [[0,'#fff0b3'],[.26,'#d7a05a'],[.55,'#865026'],[.76,'#e0b573'],[1,'#1f0f07']].forEach(([k,v])=>brass.addColorStop(k,v));
  g.fillStyle=brass;
  g.beginPath();g.arc(x,y,23,0,Math.PI*2);g.fill();
  g.translate(x,y);
  stroke(g,'M-7 4L0 -9L6 3L-7 4',[[shadow,3.4],[trim,1.5]]);
}

function necklace(g,icon,id,two) {
  const stone=id==='tidewater_amulet';
  g.translate(two ? 389 : 497, two ? 228 : 235);
  if (two) g.rotate(-.055);
  const chain=stone ? 'M-64 6 Q-68 79 -1 105 Q63 74 63 6' :
    'M-63 5 Q-30 108 0 126 Q28 105 64 5';
  stroke(g,chain,[['#2d160a98',9],['#43210f',6],['#a37041',3.8],['#e2bb86',1.4]]);
  if(stone){
    g.save();
    g.translate(-38,93);
    g.clip(new Path2D('M29 0H48L50 12Q75 34 73 65Q71 93 40 98 Q2 94 3 68 Q-1 40 24 15Z'));
    g.drawImage(icon,icon.width*76/210,icon.height*114/210,icon.width*58/210,icon.height*75/210,0,0,76,98);
    g.restore();
  } else {
    g.drawImage(icon,-55,103,110,110);
  }
}

function strap(g) {
  // The spine hangs from two brass stops, below the closed off-hand.
  const d='M743 885 Q733 804 778 804 L818 805 Q854 806 864 863';
  stroke(g,d,[['#231309',19],['#71432a',15],['#ad7747',10],['#603415',7]]);
  for(const [x,y] of [[743,885],[864,863]]){
    const metal=g.createRadialGradient(x-3,y-3,0,x,y,10);
    for(const [t,c] of [[0,'#fff0bf'],[.36,'#cd9550'],[.83,'#773e1d'],[1,'#180f09']])metal.addColorStop(t,c);
    g.fillStyle=metal;
    g.beginPath();
    g.arc(x,y,10,0,Math.PI*2);
    g.fill();
  }
}

module.exports=async function({id,slot,pose,inventory,paint,drawing,key,layer}) {
  const two=pose==='two';
  if (slot==='shield' && id!=='book_of_the_dead' || id==='ironbelly_sash' || id==='llama_wool_scarf') {
    return {layer};
  }
  const surface=drawing(),g=drawing();
  if (id==='book_of_the_dead') strap(g);
  else {
    if (slot==='neck') necklace(g,await loadImage(inventory),id,two);
    else cloak(g,id,two);
  }
  surface.shadowColor='#170902ad';
  surface.shadowBlur=6;
  surface.shadowOffsetY=6;
  surface.drawImage(g.canvas,0,0);
  const detail=paint(key+'-fastening',surface,.75);
  return layer ? {layer,over:detail} : {layer:detail};
};
