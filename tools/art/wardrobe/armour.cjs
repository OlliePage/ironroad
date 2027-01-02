// From the repository root, with the locked wardrobe dependencies installed:
// node tools/art/wardrobe/armour.cjs [--check]
//
// Register the complete paintings once for the garment makers. Portraits
// use the same fitted pieces for a single item and the finished outfit.
const fs = require('node:fs');
const assert = require('node:assert/strict');
const {createCanvas, loadImage, Path2D, ImageData} = require('@napi-rs/canvas');
const rig = require('./rig-config.json');
const masters = 'design/style/portrait-poses/armour';
const output = 'design/assets/PortraitGear/armour';
const check = process.argv.includes('--check');
const width = 1024, height = 1536;
const accessories = {};

function write(file, data) {
  if (check) assert(fs.readFileSync(output + '/' + file).equals(data), 'Stale ' + file);
  else fs.writeFileSync(output + '/' + file, data);
}

// Register each painting and all of its hand-traced contours together.
// Interpolate displacements between anatomical landmarks. The two grips
// are hard constraints shared with the weapon and shield painters.
function landmarks(pose, source, name) {
  const two = pose === 'two';
  const target = two ? {
    shoulders: [[202, 348], [554, 326]], elbows: [[115, 542], [678, 491]],
    belt: [394, 658], knees: [[214, 1012], [593, 1006]],
    ankles: [[141, 1356], [656, 1376]], soles: [[108, 1483], [700, 1521]],
  } : {
    shoulders: [[320, 345], [675, 345]], elbows: [[266, 519], [730, 519]],
    belt: [497, 658], knees: [[354, 1015], [641, 1015]],
    ankles: [[306, 1380], [681, 1380]], soles: [[267, 1521], [718, 1521]],
  };
  const pairs = [];
  function match([x, y], [a, b]) { pairs.push([x, y, a - x, b - y]); }
  for (const joint of ['shoulders', 'elbows', 'knees', 'ankles', 'soles']) {
    for (const i of [0, 1]) match(target[joint][i], source[joint][i]);
  }
  for (const side of [-1, 0, 1]) {
    match([target.belt[0] + side * 151, target.belt[1]],
      [source.belt[0] + side * source.beltWidth / 2, source.belt[1]]);
  }
  for (const i of [0, 1]) {
    const [x, y] = rig[pose].grips[i], [a, b] = source.grips[i];
    match([x, y], [a, b]);
    for (const sign of [-1, 1]) match([x + sign * 52, y], [a + sign * 52, b]);
  }
  // Match the rivet in the Ironbound chest strap before the y=396 join.
  if (name === 'mix-12' || name === 'rook-mix-12') {
    const rival = name.startsWith('rook');
    if (two) match([365,371], rival ? [371,402] : [369,384]);
    else match([495,366], rival ? [498,388] : [495,383]);
  }
  if (name === 'lean') {
    // The navel stays put as the skin softens.
    if (two) match([384,566], [389,570]);
    else match([493,577], [498,574]);
  }
  // Preserve the relative depth of a visor or hood above the eyes.
  const cx = two ? 383 : 511;
  const cy = two ? 146 : 141;
  match([cx, cy], source.eyes);
  match([cx, 20], [source.eyes[0], 20]);
  return pairs;
}

function registration(pairs) {
  const grid = 8;
  const row = y => {
    const result = [];
    for (let x = 0; x <= width; x += grid) {
      let total = 0, dx = 0, dy = 0;
      for (const [a,b,u,v] of pairs) {
        const d = (x-a)**2 + (y-b)**2 + 1;
        const weight = 1 / (d * Math.sqrt(d));
        dx += weight * u;
        dy += weight * v;
        total += weight;
      }
      result.push([dx / total, dy / total]);
    }
    return result;
  };
  const map = new Int32Array(width * height);
  let north = row(0);
  for (let y = 0; y < height; y += grid) {
    const south = row(y + grid);
    for (let j = 0; j < grid; j++) {
      const t = j / grid;
      const offsets = north.map(([u,v], k) => [u*(1-t)+south[k][0]*t, v*(1-t)+south[k][1]*t]);
      for (let x = 0; x < width; x++) {
        const k = Math.floor(x / grid), u = x / grid - k;
        const sx = x + Math.round(offsets[k][0] * (1-u) + offsets[k+1][0] * u);
        const sy = y+j + Math.round(offsets[k][1] * (1-u) + offsets[k+1][1] * u);
        map[(y+j)*width+x] = sx < 0 || sx >= width || sy < 0 || sy >= height ? -1 : sy * width + sx;
      }
    }
    north = south;
  }
  return map;
}

async function painting(pose, name) {
  const path = masters + '/' + pose + '/' + name;
  const source = JSON.parse(fs.readFileSync(path + '.json'));
  const image = await loadImage(path + '.png');
  assert.deepEqual([image.width, image.height], source.size);
  assert.deepEqual(source.size, [width,height]);
  const map = registration(landmarks(pose, source, name));
  const g = createCanvas(width, height).getContext('2d');
  g.drawImage(image, 0, 0);
  const rgba = new Uint32Array(g.getImageData(0, 0, width, height).data.buffer);
  const pixels = new Uint32Array(map.length);
  for (let i = 0; i < map.length; i++) {
    const colour = rgba[map[i]];
    if ((colour >>> 24) > 5) pixels[i] = colour;
  }
  if (name.startsWith('mix-') || name.startsWith('rook-') ||
      name.startsWith('boots-') || name === 'lean' || name === 'guard-jerkin') return {pixels};
  function contour(path) {
    assert(path, 'Missing contour on ' + name);
    g.clearRect(0, 0, width, height);
    for (const d of [path].flat()) g.fill(new Path2D(d));
    const mask = g.getImageData(0, 0, width, height).data;
    const result = new Uint8Array(map.length);
    for (let i = 0; i < map.length; i++) result[i] = +(mask[map[i]*4+3] >= 128);
    return result;
  }
  const fingers = contour(source.fingers);
  if (name === 'abbey') return {pixels, fingers};
  const lower = contour(source.lower);
  return {pixels, fingers, head:source.head && contour(source.head), hands:contour(source.gloves), lower, upper:lower.map(v => 1-v),
    boots:name.startsWith('glove-') ? null : contour(source.boots)};
}

// The Abbey neckline and folds belong to the finished painting. Trace
// its opening independently for each grip and relight the face inside.
async function abbeyLining(pose, abbey) {
  const two = pose === 'two';
  const head = await loadImage('design/style/portrait-poses/rook/' + pose + '.png');
  const base = await loadImage('design/style/portrait-poses/' + rig[pose].body);
  const portrait = require('./rook-identity.cjs')(base, head, pose);
  const layer = createCanvas(width, height).getContext('2d');
  layer.putImageData(new ImageData(new Uint8ClampedArray(abbey.pixels.buffer), width, height), 0, 0);
  layer.translate(two ? 175 : 300, 0);
  layer.clip(new Path2D(two
    ? 'M102 196Q142 56 210 58Q264 52 288 195Q300 229 240 249Q213 259 194 282Q144 249 114 237Q90 222 102 196Z'
    : 'M107 201Q149 76 222 74Q268 72 283 137L305 202Q315 231 246 254L201 284Q160 258 126 246Q99 230 107 201Z'));
  layer.drawImage(portrait, two ? -169 : -300, -12);
  const shade = layer.createRadialGradient(205, 169, 47, 205, 163, 112);
  shade.addColorStop(0, 'rgba(22,10,6,0)');
  shade.addColorStop(1, 'rgba(22,10,6,.86)');
  layer.fillStyle = shade;
  layer.fillRect(48, 0, 281, 300);
  return new Uint32Array(layer.getImageData(0, 0, width, height).data.buffer);
}

async function extras() {
  const catalogue = fs.readFileSync('docs/art/item-audit.csv', 'utf8').trim().split('\n').slice(1);
  for (const line of catalogue) {
    const [id,,,slot,,file] = line.split(',');
    const scarf = id === 'llama_wool_scarf', sash = id === 'ironbelly_sash';
    if (!scarf && slot !== 'cape' && slot !== 'shield') continue;
    // The inventory shows the grip. The portrait shows the outer boss.
    const image = await loadImage(id === 'bumper_plate_buckler' ? masters+'/one/buckler.png' : file);
    const source = createCanvas(image.width, image.height).getContext('2d');
    source.drawImage(image,0,0);
    const rgba = source.getImageData(0,0,image.width,image.height).data;
    let l = image.width, r = 0, t = image.height, b = 0;
    for (let i = 0; i < rgba.length / 4; i++) {
      if (rgba[i*4+3] < 80) continue;
      const x = i%image.width, y = Math.floor(i/image.width);
      l = Math.min(l,x); r = Math.max(r,x); t = Math.min(t,y); b = Math.max(b,y);
    }
    const [sw,sh] = [r+1-l,b+1-t];
    const icon = slot === 'shield', book = id === 'book_of_the_dead';
    let w = icon ? (rig.one.offHand.sizes[id] || rig.one.offHand.defaultSize) * .81 : 612;
    let h = icon ? w : id === 'belted_plaid' ? 705 : 978;
    if (icon && sw > sh) h *= sh/sw;
    if (icon && sh > sw) w *= sw/sh;
    if (sash) [w,h] = [338,206];
    if (scarf) [w,h] = [207,271];
    const g = createCanvas(Math.round(w/2),Math.round(h/2)).getContext('2d');
    g.imageSmoothingQuality = 'high';
    if (book) {
      // The clasp on the folio is below the grip strap.
      g.translate(g.canvas.width/2,g.canvas.height/2);
      g.rotate(.09);
      g.drawImage(image,l,t,sw,sh,-g.canvas.width*.46,-g.canvas.height*.46,g.canvas.width*.92,g.canvas.height*.92);
    } else if (sash || scarf) {
      g.scale(g.canvas.width/100,g.canvas.height/100);
      g.clip(new Path2D(sash ? 'M0 14 Q50 34 100 14V100H0Z' : 'M0 3 Q44 39 100 6V100H0Z'));
      g.drawImage(image,l,t,sw,sh,0,0,100,100);
    } else if (!icon) {
      const plaid = id === 'belted_plaid';
      const cut = plaid ? .45 : .11;
      if(plaid){
        g.scale(g.canvas.width/100,g.canvas.height/100);
        g.clip(new Path2D('M27 0H73Q70 35 105 68V105H0V72Q26 40 27 0Z'));
        g.resetTransform();
      }
      if (plaid) g.drawImage(image,l,t+sh*cut,sw,sh*(1-cut),0,0,g.canvas.width,g.canvas.height);
      else require('./drapery.cjs')(g,id);
      g.globalCompositeOperation='source-atop';
      const shadow=g.createLinearGradient(0,0,0,g.canvas.height);
      shadow.addColorStop(0,'#170b04d6');
      shadow.addColorStop(1,'#12070639');
      g.fillStyle=shadow;
      g.fillRect(0,0,g.canvas.width,g.canvas.height);
    } else {
      g.drawImage(image,l,t,sw,sh,0,0,g.canvas.width,g.canvas.height);
    }
    write(id+'.png',g.canvas.toBuffer('image/png'));
    for (const pose of icon ? ['one'] : ['one','two']) {
      const centre = pose === 'one' ? 497 : 394;
      const x = book ? 804 : icon ? 770 : centre;
      const y = book ? 852 : icon ? 818-h/2 : sash ? 577 : scarf ? 236 : 269;
      accessories[pose+'-'+id] = {file:'armour/'+id, x:Math.round(x-w/2), y:Math.round(y),
        width:g.canvas.width*2, height:g.canvas.height*2};
    }
  }
}

async function main() {
  if (!check) fs.mkdirSync(output, {recursive:true});
  await extras();
  write('extras.json', Buffer.from(JSON.stringify(accessories)+'\n'));
  const assets = new Set(Object.values(accessories).map(v => v.file + '.png'));
  if (check) assert.deepEqual(new Set(fs.readdirSync(output).filter(f => f.endsWith('.png')).map(f => 'armour/'+f)), assets);
  console.log(assets.size, 'accessories');
}

module.exports = {painting, abbeyLining};
if (require.main === module) main().catch(e => { console.error(e); process.exitCode = 1; });
