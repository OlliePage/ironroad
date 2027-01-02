// From the repository root, with the locked wardrobe dependencies installed:
// node tools/art/wardrobe/armour.cjs [--check]
//
// Work from the complete painted figures. Resolve the contacts at full
// resolution, then share only identical sections of the finished outfits.
const fs = require('node:fs');
const assert = require('node:assert/strict');
const {createCanvas, loadImage, Path2D, ImageData} = require('@napi-rs/canvas');
const rig = require('./rig-config.json');
const masters = 'design/style/portrait-poses/armour';
const output = 'design/assets/PortraitGear/armour';
const check = process.argv.includes('--check');
const width = 1024, height = 1536;
const names = ['', 'leather', 'ironbound', 'plate', 'blackiron'];
const book = {}, accessories = {};
const saved = new Map();

function write(file, data) {
  if (check) assert(fs.readFileSync(output + '/' + file).equals(data), 'Stale ' + file);
  else fs.writeFileSync(output + '/' + file, data);
}

// All joins land on the same sampling grid. Two overlapping rows of the
// same painting avoid a thin transparent line when a small view resizes it.
function piece(key, top, end, paint) {
  if (saved.has(key)) return saved.get(key);
  const pixels = paint();
  let left = width, right = 0, first = end, last = top;
  for (let y = top; y < end; y++) {
    for (let x = 0; x < width; x++) {
      if ((pixels[y * width + x] >>> 24) < 8) continue;
      left = Math.min(left, x);
      right = Math.max(right, x + 1);
      first = Math.min(first, y);
      last = Math.max(last, y + 1);
    }
  }
  assert(right > left && last > first, 'Empty ' + key);
  const x = left & ~1, y = first & ~1, w = (right + 1 & ~1) - x, h = (last + 1 & ~1) - y;
  const source = createCanvas(width, height).getContext('2d');
  source.putImageData(new ImageData(new Uint8ClampedArray(pixels.buffer), width, height), 0, 0);
  const dest = createCanvas(w / 2, h / 2).getContext('2d');
  dest.imageSmoothingQuality = 'high';
  dest.drawImage(source.canvas, x, y, w, h, 0, 0, w / 2, h / 2);
  write(key + '.png', dest.canvas.toBuffer('image/png'));
  const layer = {file: 'armour/' + key, x, y, width: w, height: h};
  saved.set(key, layer);
  return layer;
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
  return {pixels, fingers, hands:contour(source.gloves), lower, upper:lower.map(v => 1-v),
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

// Taper a painted variation back into its matching chest or upper thigh.
// Every section is already registered and is identical at its boundary.
function join(pixels, original, start, end, backwards = false) {
  if (pixels === original) return pixels;
  const result = pixels.slice();
  for (let y = start; y < end; y++) {
    const t = Math.min(1, Math.max(0, (y-start-4)/(end-start-9)));
    const k = backwards ? 1-t : t;
    for (let i = y*width; i < (y+1)*width; i++) {
      const a = pixels[i], b = original[i];
      if ((a >>> 24) < 160 || (b >>> 24) < 160) {
        const opacity = Math.round((a >>> 24)*(1-k) + (b >>> 24)*k);
        const paint = (a >>> 24) > (b >>> 24) ? a : b;
        result[i] = opacity < 14 ? 0 : (paint & 0xffffff) | opacity << 24;
        continue;
      }
      let c = 0;
      for (let j = 0; j < 32; j += 8) {
        c |= Math.round((a >>> j & 255)*(1-k) + (b >>> j & 255)*k) << j;
      }
      result[i] = c;
    }
  }
  return result;
}

function shade(c, factor) {
  return (c & 0xff000000) | ((c & 255)*factor) | (((c>>8 & 255)*factor)<<8) | (((c>>16 & 255)*factor)<<16);
}

// Extend the material just beneath a lip into its cast shadow. This is
// confined to the join, including the insides of cuffs and the belt ties.
function lining(base, mask, i, step, limit) {
  for (let d = 1; d <= limit; d++) {
    const p = i + step*d;
    if (!mask[p] && (base[p] >>> 24) > 180) {
      const q = p + step * (1 + Math.floor(d * .36));
      const colour = (base[q] >>> 24) > 180 && !mask[q] ? base[q] : base[p];
      return shade(colour, .85 - .4 * d / limit);
    }
  }
  return 0;
}

// Keep the shadow under the belt and move the folds up to its lower edge.
// The far hand in the guard covers part of the hip. It stays in front of
// the changed leg, as do the ends of a leather drawstring.
function waist(body, legs, two) {
  const pixels = body.pixels.slice();
  const centre = two ? 394 : 497;
  function hem(art, x) {
    const at = Math.min(centre+148, Math.max(two ? 286 : centre-148, x));
    for (let y = 615; y < 736; y++) {
      if (art.lower[y*width+at]) return y;
    }
    return 694;
  }
  for (let x = 0; x < width; x++) {
    const target = hem(body, x), source = hem(legs, x);
    const side = Math.abs(x-centre);
    for (let y = target; y < 944; y++) {
      const i = y*width+x;
      if (body.hands[i]) continue;
      if (!two && side > 211 && y < 714) continue;
      if (side < 148 && !body.lower[i]) continue;
      const falloff = Math.max(0,(890-y)/(890-target));
      const p = i + width * Math.round((source-target)*falloff);
      if (legs.hands[p]) {
        const hip = 218 + (740-y)*.6;
        pixels[i] = two && x > hip ? lining(legs.pixels,legs.hands,p,width,108) : 0;
      } else if (!legs.lower[p] && side < 148) {
        pixels[i] = lining(legs.pixels,legs.upper,p,width,145);
      } else {
        pixels[i] = legs.pixels[p];
      }
    }
  }
  return pixels;
}

function middle(jacket, body, legs, two) {
  const pixels = body === legs ? jacket.pixels : waist(jacket, legs, two);
  return join(join(pixels, body.pixels, 396, 426, true), legs.pixels, 918, 944);
}

function shins(legs, feet) {
  if (legs === feet) return legs.pixels;
  const pixels = legs.pixels.slice();
  for (let i = 1080*width; i < pixels.length; i++) {
    if (feet.boots[i] || i >= 1418*width) pixels[i] = feet.pixels[i];
  }
  return pixels;
}

function fingers(hand) {
  return hand.pixels.map((c, i) => hand.fingers[i] ? c : 0);
}

async function stance(pose) {
  const prefix = pose + '-';
  const two = pose === 'two';
  const art = [null];
  for (const name of names.slice(1)) art.push(await painting(pose, name));
  const pairs = {};
  for (const id of ['guard-jerkin','rook-leather','rook-ironbound','mix-12','mix-23','mix-32',
                    'mix-34','mix-43','rook-mix-12','rook-mix-21','rook-mix-23','boots-12','boots-23','boots-32',
                    'glove-12','glove-21','glove-23','glove-32','glove-34','glove-43']) {
    pairs[id] = await painting(pose, id);
  }
  if (!two) {
    // Some one-handed repaints left a translucent wash between the fists
    // and hips. Use the matching registered outlines as a holdout matte.
    for (const code of ['21','23','32','34','43']) {
      const body = art[code[0]], gloves = art[code[1]];
      const changed = pairs['glove-'+code].pixels;
      for (let i = 390*width; i < 950*width; i++) {
        const x = i%width, y = Math.floor(i/width);
        const hand = y >= 706 && y < 904 && (x < 283 || x > 710);
        const matte = hand ? gloves.pixels[i] : body.pixels[i];
        const alpha = Math.min(matte >>> 24, changed[i] >>> 24);
        changed[i] = alpha < 14 ? 0 : (changed[i] & 0xffffff) | alpha << 24;
      }
    }
  }
  const relaxed = (await painting(pose, 'lean')).pixels;
  const stomach = piece(prefix+'relaxed', 394, 630, () => relaxed.map((c,i) => {
    const u = (i%width-(two ? 382 : 496))/77;
    const v = (Math.floor(i/width)-510)/116;
    const depth = Math.max(0,Math.min(1,(1-u*u-v*v)*3));
    return (c & 0xffffff) | (Math.round(depth*(c>>>24)) << 24);
  }));
  const abbey = await painting(pose, 'abbey');
  const lined = await abbeyLining(pose, abbey);
  book[prefix+'abbey'] = {layers:[piece(prefix+'abbey', 0, 308, () => abbey.pixels),
    piece(prefix+'abbey-body', 306, height, () => abbey.pixels)],
    rival:piece(prefix+'rook-abbey', 0, 308, () => lined),
    fingers:piece(prefix+'abbey-fingers', 0, height, () => fingers(abbey))};
  for (let grade = 1; grade <= 3; grade++) {
    for (let bits = 0; bits < 32; bits++) {
      // The five OutfitLadder slots, from the most significant bit.
      const [h,b,l,g,f] = [4,3,2,1,0].map(i => grade + (bits >> i & 1));
      const id = prefix+[h,b,l,g,f].join('');
      if (book[id]) continue;
      const body = art[b], legs = art[l];
      const head = h === b ? body : pairs[h === 2 && b === 1 ? 'guard-jerkin' : 'mix-'+h+b];
      const other = pairs[h === b ? 'rook-'+names[h] : 'rook-mix-'+h+b];
      const jacket = b === g ? body : pairs['glove-'+b+g];
      const lower = pairs['boots-'+l+f];
      const layers = [
        piece(prefix+'neck-'+h+b, 0, 400, () => join(head.pixels, body.pixels, 370, 400)),
        piece(prefix+'waist-'+b+l+g, 396, 944, () => middle(jacket, body, legs, two)),
        piece(prefix+'legs-'+l+f, 940, height, () => lower ?
          join(lower.pixels, legs.pixels, 940, 984, true) : shins(legs, art[f])),
      ];
      const rival = other && piece(prefix+'rook-'+h+b, 0, 400, () => join(other.pixels,body.pixels,370,400));
      assert.equal(!!rival, h <= 2);
      book[id] = {layers, rival, relaxed:b === 2 ? stomach : undefined, fingers:piece(prefix+'fingers-'+(b === g ? g : ''+b+g), 0, height, () => fingers(jacket))};
    }
  }
}

// The full-size item paintings retain details lost on a widget strip.
// The near folds come down over the kit. The back of each loop is hidden
// behind the neck or belt. Keep the scarf tails clear of the high hand.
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
    if (sash) [w,h] = [314,218];
    if (scarf) [w,h] = [207,271];
    const g = createCanvas(Math.round(w/2),Math.round(h/2)).getContext('2d');
    g.imageSmoothingQuality = 'high';
    if (sash || scarf) {
      g.scale(g.canvas.width/100,g.canvas.height/100);
      g.clip(new Path2D(sash ? 'M0 14 Q50 34 100 14V100H0Z' : 'M0 3 Q44 39 100 6V100H0Z'));
      g.drawImage(image,l,t,sw,sh,0,0,100,100);
    } else {
      g.drawImage(image,l,t,sw,sh,0,0,g.canvas.width,g.canvas.height);
    }
    write(id+'.png',g.canvas.toBuffer('image/png'));
    for (const pose of icon ? ['one'] : ['one','two']) {
      const centre = pose === 'one' ? 497 : 394;
      const x = book ? 816 : icon ? 770 : centre;
      const y = book ? 794 : icon ? 818-h/2 : sash ? 577 : scarf ? 236 : 269;
      accessories[pose+'-'+id] = {file:'armour/'+id, x:Math.round(x-w/2), y:Math.round(y),
        width:g.canvas.width*2, height:g.canvas.height*2};
    }
  }
}

async function main() {
  if (!check) fs.mkdirSync(output, {recursive:true});
  for (const pose of ['one', 'two']) await stance(pose);
  assert.equal(Object.keys(book).length, 190);
  await extras();
  write('extras.json', Buffer.from(JSON.stringify(accessories)+'\n'));
  write('index.json', Buffer.from(JSON.stringify(book)+'\n'));
  assert.equal(fs.readdirSync(output).filter(p => p.endsWith('.png')).length, saved.size + new Set(Object.values(accessories).map(v => v.file)).size);
  console.log(Object.keys(book).length, 'outfits,', saved.size, 'unique sections');
}

module.exports = {painting};
if (require.main === module) main().catch(e => { console.error(e); process.exitCode = 1; });
