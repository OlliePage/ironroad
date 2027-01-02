// Export the two approved poses and their clothing at portrait scale.
// Run after widget.cjs and held-weapons.cjs from the root. No app-side JS.
const fs = require('node:fs');
const assert = require('node:assert/strict');
const { createCanvas, loadImage, Path2D } = require('@napi-rs/canvas');
const rig = require('./rig-config.json');
const front = require('../../../design/assets/WidgetGear/index.json');
const output = 'design/assets/PortraitGear';
const check = process.argv.includes('--check');

// Build names are compatibility keys for shared catalogues. All of them
// sample the same skeleton. Eleven muscle values, never a slot or a median,
// control the contours and skin detail in the native renderer.
const builds = ['1','20','40','60','80','99','Upper','Lower'].map(k => 'TravellerFront'+k);

function save(file, data) {
  if (check) assert(fs.readFileSync(output + '/' + file).equals(data), 'Stale ' + file);
  else fs.writeFileSync(output + '/' + file, data);
}

function drawing(width = 1024, height = 1536) {
  const g = createCanvas(width, height).getContext('2d');
  g.imageSmoothingQuality = 'high';
  return g;
}

function frame(file, x, y, width, height) {
  return { file, x: Math.round(x), y: Math.round(y), width: Math.round(width), height: Math.round(height) };
}

function bounds(g) {
  const {width, height} = g.canvas;
  const data = g.getImageData(0, 0, width, height).data;
  let x = width, y = height, right = -1, bottom = -1;
  for (let u = 0; u < width * height; u++) {
    if (data[u * 4 + 3] <= 8) continue;
    const i = u % width, j = Math.floor(u / width);
    x = Math.min(x, i);
    y = Math.min(y, j);
    right = Math.max(right, i);
    bottom = Math.max(bottom, j);
  }
  assert(right >= x && bottom >= y, 'Empty painting');
  return [x, y, right - x + 1, bottom - y + 1];
}

function paint(name, g, scale = .5) {
  const box = bounds(g);
  if (scale === .5) {
    for (const i of [0,1]) {
      box[i+2] = ((box[i]+box[i+2]+1)&~1) - (box[i]&~1);
      box[i] &= ~1;
    }
  }
  const layer = drawing(Math.ceil(box[2] * scale), Math.ceil(box[3] * scale));
  layer.drawImage(g.canvas, ...box, 0, 0, layer.canvas.width, layer.canvas.height);
  save(name + '.png', layer.canvas.toBuffer('image/png'));
  return frame(name, ...box);
}

function clipped(source, path) {
  const g = drawing();
  g.clip(new Path2D(path));
  g.drawImage(source, 0, 0);
  return g;
}

// Redraw skin in front of the clothing but behind the weapon. The finger
// layer is the only skin painted over the weapon.
const forearms = {
  one: 'M154 700L186 578L312 580L287 704L275 887H139Z M694 580L819 578L852 886H718Z',
  two: 'M134 648Q182 617 225 637Q261 630 266 659Q286 680 277 692Q268 704 248 718Q227 740 213 739L132 722Z M461 481Q459 476 468 470Q465 459 479 454Q476 439 492 439Q490 423 503 421Q519 411 538 422L557 438L569 469L593 478L585 551Q536 527 517 527Q492 522 476 503Q455 493 461 481Z',
};
// Only the outer arc and setting of a ring are visible around a curled
// finger. Sample the actual metalwork or petals from the catalogue.
function ring(id, icon, pose, key) {
  const g = drawing();
  const lotus = id === 'lotus_band';
  assert(lotus || id === 'quarryman_ring', 'No fitted setting for '+id);
  if (pose === 'two') {
    g.translate(488, 473);
    g.rotate(-1.03);
  } else {
    g.translate(788, 841);
    g.rotate(.61);
  }
  g.scale(.88,.88);
  g.shadowColor = '#2b0f06';
  g.shadowBlur = 2;
  g.shadowOffsetY = 2;
  const metal = g.createLinearGradient(-11,0,11,0);
  const tones = lotus ? ['#5e3512','#e5aa41','#ffee98','#ad6420','#573318']
                      : ['#302420','#71675d','#c4c4c9','#474147','#221e23'];
  tones.forEach((c,i) => metal.addColorStop(i/4,c));
  g.fillStyle = metal;
  g.fill(new Path2D('M-11 3Q-2 -5 11 3L11 -6Q1 -14 -11 -6Z'));
  g.scale(icon.width/768,icon.height/768);
  if (lotus) {
    g.clip(new Path2D('M-12 -8L-3 -16L10 -14L14 -4L3 5L-8 2Z'));
    g.drawImage(icon,254,79,433,363,-14,-17,28,23);
  } else {
    g.clip(new Path2D('M-10 -9L5 -14L10 -5L8 -1L-5 4L-10 -2Z'));
    g.drawImage(icon,257,55,359,332,-11,-15,22,20);
  }
  return {layer:paint(key,g,1)};
}

const identity = require('./rook-identity.cjs');
const head = require('./rook-head.cjs');

async function main() {
  if (!check) for (const path of ['pose', 'kit']) fs.mkdirSync(output + '/' + path, {recursive: true});
  const extras = JSON.parse(fs.readFileSync(output+'/armour/extras.json'));
  const {handles,gauntlets} = require('./handles.cjs');
  const book = {poses: {}, items: {}, handles:await handles({drawing,paint})};
  const catalogue = fs.readFileSync('docs/art/item-audit.csv', 'utf8').trim().split('\n').slice(1)
    .map(line => line.split(',')).filter(row => row[3]);
  assert.deepEqual(catalogue.map(row => row[0]).sort(), Object.keys(front).sort());
  const inventory = new Map(catalogue.map(row => [row[0], row[5]]));
  for (const pose of ['one', 'two']) {
    const spec = rig[pose];
    const two = pose === 'two';
    const basePath = 'design/style/portrait-poses/';
    const trained = await loadImage(basePath + spec.body);
    const starter = await loadImage(basePath + 'linen/'+pose+'.png');
    const source = drawing().canvas;
    assert(starter.width === spec.width && starter.height === spec.height);
    source.getContext('2d').drawImage(starter,0,0);
    const rook = await loadImage(basePath+'rook/'+pose+'.png');
    assert(rook.width === spec.width && rook.height === spec.height);
    const rival = identity(source, rook, pose);
    const fingerPath = spec.frontHands.join(' ');
    const fingers = paint('pose/' + pose + '-fingers', clipped(source, fingerPath), .75);
    const forearm = paint('pose/' + pose + '-forearms', clipped(source, forearms[pose]));
    const definition = require('./definition.cjs')({source,trained,pose,drawing,paint});
    const context = {pose,paint,drawing,source,rival};
    const tailoring = {
      ...await require('./tailoring.cjs')(context),
      ...await require('./breastplates.cjs')(context),
      ...await require('./greaves.cjs')(context),
      ...await gauntlets(context),
      ...await require('./handwear.cjs')(context),
    };
    // Keep both bodies on exactly the same sampling grid, even when one
    // haircut extends a pixel higher than the other.
    function registered(name, image) {
      const g = drawing(512,768);
      g.drawImage(image,0,0,512,768);
      save(name+'.png',g.canvas.toBuffer('image/png'));
      return frame(name,0,0,1024,1536);
    }
    const person = registered('pose/'+pose+'-linen',source);
    const other = registered('pose/'+pose+'-rook',rival);
    for (const build of builds) {
      book.poses[pose+'-'+build] = {base:person,rival:other,definition,forearm,fingers};
    }
    for (const [id, strip] of Object.entries(front)) {
      const slot = strip.slot;
      const item = book.items[id] ||= {slot, fits: {}};
      const key = 'kit/' + pose + '-' + id;
      if (slot === 'weapon') {
        if (!spec.weapons[id]) continue;
        assert(!item.weapon, 'Two poses for ' + id);
        item.weapon = frame('weapon/' + id, ...spec.weaponFrame);
        item.twoHanded = two;
        if (!two) item.handle = String(180 + spec.weapons[id].heading);
        const file = await loadImage(output + '/' + item.weapon.file + '.png');
        assert(file.width === item.weapon.width && file.height === item.weapon.height, id);
        continue;
      }
      if (slot === 'shield' && two) continue;
      if (slot==='neck' || slot==='cape' || slot==='shield') {
        const layer=extras[pose+'-'+id];
        assert(layer || ['road_amulet','tidewater_amulet'].includes(id),'Missing accessory '+id);
        const fit=await require('./fastenings.cjs')({...context,id,key,slot,inventory:inventory.get(id),layer});
        for (const name of builds) item.fits[pose+'-'+name]=fit;
        continue;
      }
      const fitted = tailoring[id] || (slot === 'ring' && ring(id,await loadImage(inventory.get(id)),pose,key));
      if (fitted) {
        for (const name of builds) item.fits[pose + '-' + name] = fitted;
        continue;
      }
      if (slot === 'head') {
        const common = {id, pose, inventory:inventory.get(id), paint, drawing};
        const lining = await head({...common,key,rook:rival});
        const face = await head({...common,key:key+'-player',rook:source,player:true});
        for (const name of builds) item.fits[pose + '-' + name] = {layer:face.layer, rival:lining.layer};
        continue;
      }
      throw Error('Missing '+pose+' fitting for '+id);
    }
  }
  const hands = Object.keys(book.items).filter(id => book.items[id].slot === 'hands');
  assert.deepEqual(new Set(Object.keys(book.handles)), new Set(['bare', ...hands]));
  for (const [id, item] of Object.entries(book.items)) {
    if (item.slot === 'weapon') assert(item.weapon, 'Missing weapon ' + id);
    else assert(Object.keys(item.fits).length === (item.slot === 'shield' ? 8 : 16), 'Missing fit ' + id);
  }
  save('index.json', Buffer.from(JSON.stringify(book) + '\n'));
  console.log(Object.keys(book.poses).length + ' portraits, ' + Object.keys(book.items).length + ' equipped items.');
}

main().catch(e => { console.error(e); process.exitCode = 1; });
