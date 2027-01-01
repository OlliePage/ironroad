// Export the two approved poses and their clothing at portrait scale.
// Run after widget.cjs and held-weapons.cjs from the root. No app-side JS.
const fs = require('node:fs');
const assert = require('node:assert/strict');
const { createCanvas, loadImage, Path2D } = require('@napi-rs/canvas');
const rig = require('./rig-config.json');
const front = require('../../../design/assets/WidgetGear/index.json');
const output = 'design/assets/PortraitGear';
const check = process.argv.includes('--check');

// Scale the upper and lower body separately. Keep the fists, eyes and toes
// registered to the painting. Mixed builds use the same two half-fits.
const builds = {
  TravellerFront1: [-.14, -.12], TravellerFront20: [-.07, -.06],
  TravellerFront40: [0, 0], TravellerFront60: [.055, .045],
  TravellerFront80: [.115, .09], TravellerFront99: [.17, .14],
  TravellerFrontUpper: [.115, -.06], TravellerFrontLower: [-.07, .09],
  Rook: [-.07, -.06],
};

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

function mix(a, b, p) { return a + (b - a) * Math.max(0, Math.min(1, p)); }

// Interpolate between anatomical landmarks. Hands stay put as the shoulders
// broaden, and the stance stays fixed below the calves, even on mixed builds.
function body(source, two, upper, lower) {
  const g = drawing();
  g.drawImage(source, 0, 0);
  if (!upper && !lower) return g;
  const pixels = g.getImageData(0, 0, 1024, 1536);
  const src = new Uint32Array(pixels.data.buffer).slice();
  const out = new Uint32Array(pixels.data.buffer);
  const chest = two ? 391 : 498;
  for (let y = 210; y < 1400; y++) {
    const top = mix(0, upper, (y - 210) / 95) * mix(1, .38, (y - 400) / 198);
    const size = mix(top, lower, (y - 610) / 290) * mix(1, 0, (y - 1120) / 276);
    for (let x = 0; x < 1024; x++) {
      const side = Math.abs(x - chest);
      const fixedArm = two
        ? mix(0, 1, (y - 350) / 85) * mix(1, 0, (y - 760) / 90)
        : mix(0, 1, (y - 530) / 142) * mix(1, 0, (y - 870) / 80);
      const pin = mix(0, 1, (side - 72) / (two ? 45 : 135)) * fixedArm;
      const sx = Math.round(chest + (x - chest) / (1 + size * (1 - pin)));
      out[y * 1024 + x] = sx < 0 || sx >= 1024 ? 0 : src[y * 1024 + sx];
    }
  }
  g.putImageData(pixels, 0, 0);
  return g;
}

// The rival keeps his own face, shirt, belt and clothes. The bent arms
// use the same grip registration as the traveller's two weapon poses.
function rival(g, rook, two) {
  const mid = two ? 391 : 498;
  const collar = two ? 371 : 488;
  g.clearRect(0, 0, 1024, 243);
  g.save();
  g.beginPath();
  g.moveTo(collar - 139, 0);
  g.lineTo(collar + 140, 0);
  g.lineTo(collar + 140, 250);
  g.lineTo(mid + 164, 306);
  g.lineTo(mid + 103, 469);
  g.lineTo(mid + 125, 630);
  g.lineTo(mid - 125, 630);
  g.lineTo(mid - 112, 470);
  g.lineTo(mid - 164, 294);
  g.lineTo(collar - 139, 240);
  g.closePath();
  g.clip();
  g.drawImage(rook, 212, 0, 440, 730, mid - 189, 9, 378, 638);
  g.restore();
  g.clearRect(mid + 129, 555, 60, 54);
  const sleeve = two
    ? 'M111 405L161 267L272 242L309 336L250 438L126 416Z M452 324L501 219L659 251L654 384L560 418Z'
    : 'M245 432L234 251L355 263L376 362L333 456Z M618 370L635 260L731 270L753 432L658 460Z';
  const sleeves = clipped(g.canvas, sleeve);
  sleeves.globalCompositeOperation = 'source-atop';
  sleeves.fillStyle = 'rgba(45,28,27,.82)';
  sleeves.fillRect(0, 0, 1024, 1536);
  g.drawImage(sleeves.canvas, 0, 0);
  g.clearRect(0, 607, 1024, 929);
  g.drawImage(rook, 256, 694, 350, 71, mid - 148, 590, 296, 72);
  for (let y = 648; y < 1519; y++) {
    const v = (y - 648) / 871;
    const sy = 755 + Math.floor(1010 * v);

    const gap = mix(0, two ? 121 : 56, (v - .23) / .62);
    for (const side of [-1, 1]) {
      const start = side < 0 ? 431 : 434;
      const sw = mix(152, 201, v / .17) + mix(0, 86, (v - .58) / .42);
      const dx = mid + side * gap;
      const dw = sw * .9;
      g.drawImage(rook, start - (side < 0 ? sw : 0), sy, sw, 1,
        dx - (side < 0 ? dw : 0), y, dw, 1);
    }
  }
}

// Redraw skin in front of the clothing but behind the weapon. The finger
// layer is the only skin painted over the weapon.
const forearms = {
  one: 'M154 700L186 578L312 580L287 704L275 887H139Z M694 580L819 578L852 886H718Z',
  two: 'M24 522L126 478L175 545L212 597L230 628Q264 627 280 673L280 698L220 743H90Z M459 473Q475 412 527 410L565 431L612 470L688 426L743 478L738 570L574 560L556 535L480 510Z',
};
const gloves = {
  one: ['M168 713L253 716L278 879H167Z', 'M748 719L821 704L832 875H708Z'],
  two: ['M119 647L187 594L286 638L290 755H159Z', 'M455 470L500 396L612 466L609 560L458 519Z'],
};
const dye = {
  plate: [143, 146, 151], blackiron: [65, 65, 86], leather: [128, 69, 33],
  abbey: [193, 170, 131], fellrunners: [107, 107, 61], still: [58, 67, 104],
  stoker: [140, 58, 22], knurled: [133, 94, 68], twinbell: [123, 74, 54],
  tidewalker: [42, 92, 122], linen: [209, 186, 144],
};

function glove(id, source, pose) {
  const two = pose === 'two';
  const rgb = dye[id.split('_')[0]];
  assert(rgb, 'No glove material: ' + id);
  const g = clipped(source, gloves[pose].join(' '));
  const pixels = g.getImageData(0, 0, 1024, 1536);
  for (let i = 0; i < pixels.data.length; i += 4) {
    const d = pixels.data;
    if (!d[i + 3]) continue;
    const level = (.49 * d[i] + .42 * d[i + 1] + .09 * d[i + 2]) / 147;
    for (let c = 0; c < 3; c++) d[i + c] = level * rgb[c] + Math.max(0, level - 1) * 106;
  }
  g.putImageData(pixels, 0, 0);
  g.globalCompositeOperation = 'source-atop';
  for (const [x, y, tilt] of two ? [[164,647,-.7],[580,499,1.78]] : [[209,747,.09],[784,743,-.1]]) {
    g.save();
    g.translate(x, y);
    g.rotate(tilt);
    if (/wrist|bracers|palm/.test(id)) {
      g.clearRect(-90, 24, 180, 129);
    }
    const band = g.createLinearGradient(-49, 0, 48, 0);
    band.addColorStop(0, '#241d1c');
    band.addColorStop(.34, 'rgb(' + rgb.join(',') + ')');
    band.addColorStop(.46, '#e9d7be');
    band.addColorStop(.58, 'rgb(' + rgb.join(',') + ')');
    band.addColorStop(1, '#211e23');
    for (const v of /wrap/.test(id) ? [-30, -18, -6, 6, 18] : [-25, 14]) {
      g.fillStyle = band;
      g.fillRect(-70, v, 140, 9);
      g.fillStyle = '#261b18';
      g.fillRect(-70, v + 8, 140, 3);
    }
    g.restore();
  }
  return g;
}

// Fold the standing cuts around the two stances. Tops use the calibrated
// study boxes; legs follow the spread of the feet below the belt.
function clothing(id, strip, art, two) {
  const offset = strip.offsets.TravellerFront40;
  const g = drawing(strip.width, strip.height);
  g.drawImage(art, -offset * strip.width, 0);
  const canvas = g.canvas;
  const [left, top, w, h] = bounds(g);
  const mid = two ? 398 : 497;
  const face = two ? 375 : 505;
  const slot = strip.slot;
  const boxes = two ? rig.pilotFits.items : rig.pilotFits.rest;
  const centred = (x, y, width, height) => [x - width / 2, y, width, height];
  let box;
  if (slot === 'body') {
    box = boxes[id] || centred(mid, 233, strip.width * 3.04, 435);
  } else if (slot === 'cape') {
    box = boxes[id] || (id === 'ironbelly_sash'
      ? centred(mid, 556, 360, 190)
      : centred(mid, 256, 648, id === 'belted_plaid' ? 700 : 980));
  } else if (slot === 'head') {
    if (/helm/.test(id)) box = centred(face, -5, 260, 276);
    else if (/goggles/.test(id)) box = centred(face + 8, 118, 174, 65);
    else if (/wreath|laurel/.test(id)) box = centred(face, 30, 223, 94);
    else if (id.endsWith('_cap')) box = centred(face, -3, 221, 120);
    else box = centred(face, -4, 283, 332);
  } else if (slot === 'neck') {
    box = centred(mid, 237, strip.width * 3.14, strip.height * 2.9);
  } else if (slot === 'shield') {
    const shield = rig.one.offHand;
    const extent = (shield.sizes[id] || shield.defaultSize) * .81;
    const ratio = extent / Math.max(w, h);
    box = centred(770, 818 - h * ratio / 2, w * ratio, h * ratio);
  } else if (slot === 'ring') {
    box = two ? [472, 458, 29, 27] : [736, 818, 28, 26];
  } else if (slot === 'feet') {
    const boots = drawing(410, 148);
    const low = /studs|slippers|sandals/.test(id);
    const ends = two ? [[28, 1496], [576, 1524]] : [[188, 1524], [605, 1524]];
    for (const side of [0, 1]) {
      const [x, y] = ends[side];
      const targetHeight = low ? 118 : 272;
      const half = Math.floor(strip.width / 2);
      const shoe = drawing(half, strip.height);
      shoe.drawImage(canvas, -side * half, 0);
      boots.drawImage(shoe.canvas, ...bounds(shoe), x / 2, (y - 1232 - targetHeight) / 2, 94, targetHeight / 2);
    }
    return { g: boots, box: [0, 1232, 820, 296] };
  } else if (slot === 'legs') {
    const short = /leather|fellrunners|kilt/.test(id);
    const skirt = /skirt|kilt/.test(id);
    const height = short ? 564 : skirt ? 810 : 830;
    const pants = drawing(370, Math.ceil(height / 2));
    const waist = skirt ? 598 : 438;
    const half = Math.floor(w / 2);
    for (let y = 0; y < pants.canvas.height; y++) {
      const v = y / pants.canvas.height;
      const sy = top + v * (h - 1);
      const spread = skirt ? 0 : mix(0, two ? 119 : 38, (v - .27) * (short ? 1.0 : 1.9));
      const legWidth = (waist / 2 + (short ? 52 : -12) * v) / 2;
      for (const i of [0, 1]) {
        const dx = 185 + (i ? spread / 2 : -spread / 2 - legWidth);
        pants.drawImage(canvas, left + half * i, sy, half, 1, dx, y, legWidth + .5, 1);
      }
    }
    return { g: pants, box: centred(mid, 576, 740, height) };
  } else throw Error('No pose for ' + id);
  if (slot !== 'shield' && slot !== 'ring') return { g, box };
  const crop = drawing(w, h);
  crop.drawImage(canvas, -left, -top);
  return {g: crop, box};
}

function scaleBox([x, y, w, h], scale) {
  return [x - w * (scale - 1) / 2, y, w * scale, h];
}

async function main() {
  if (!check) for (const path of ['pose', 'kit']) fs.mkdirSync(output + '/' + path, {recursive: true});
  const rook = await loadImage('app/sources/Shared/SkillAssets.xcassets/RookFront.imageset/RookFront.png');
  const book = {poses: {}, items: {}};
  const catalogue = fs.readFileSync('docs/art/item-audit.csv', 'utf8').trim().split('\n').slice(1)
    .map(line => line.split(',')).filter(row => row[3]);
  assert.deepEqual(catalogue.map(row => row[0]).sort(), Object.keys(front).sort());
  for (const pose of ['one', 'two']) {
    const spec = rig[pose];
    const two = pose === 'two';
    const source = await loadImage('design/style/portrait-poses/' + spec.body);
    assert(source.width === 1024 && source.height === 1536);
    const fingerPath = spec.frontHands.join(' ');
    const fingers = paint('pose/' + pose + '-fingers', clipped(source, fingerPath), .75);
    const forearm = paint('pose/' + pose + '-forearms', clipped(source, forearms[pose]));
    for (const [build, [upper, lower]] of Object.entries(builds)) {
      const name = pose + '-' + build;
      const base = body(source, two, upper, lower);
      if (build === 'Rook') rival(base, rook, two);
      book.poses[name] = { base: paint('pose/' + name, base), forearm, fingers };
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
        const file = await loadImage(output + '/' + item.weapon.file + '.png');
        assert(file.width === item.weapon.width && file.height === item.weapon.height, id);
        continue;
      }
      if (slot === 'shield' && two) continue;
      if (slot === 'hands') {
        const hand = glove(id, source, pose);
        const layer = paint(key, hand, .65);
        const held = clipped(source, fingerPath);
        held.globalCompositeOperation = 'source-atop';
        held.drawImage(hand.canvas, 0, 0);
        const over = paint(key + '-fingers', held, .75);
        for (const name of Object.keys(builds)) item.fits[pose + '-' + name] = {layer, over};
        continue;
      }
      const art = await loadImage('design/assets/WidgetGear/' + id + '.png');
      const {g, box} = clothing(id, strip, art, two);
      if (id === 'rope_sandals') {
        // Open straps need bare toes beneath them even on Rook's booted base.
        g.globalCompositeOperation = 'destination-over';
        g.drawImage(source, 0, 1390, 820, 138, 0, 79, 410, 69);
      }
      bounds(g);
      const separate = slot === 'legs' || slot === 'feet';
      const file = separate ? key : 'kit/' + id;
      if (!two || separate) save(file + '.png', g.canvas.toBuffer('image/png'));
      for (const [name, [upper, lower]] of Object.entries(builds)) {
        const growth = slot === 'body' ? upper : slot === 'legs' ? lower * .6 :
          slot === 'cape' ? upper * .55 : 0;
        item.fits[pose + '-' + name] = {layer: frame(file, ...scaleBox(box, 1 + growth))};
      }
    }
  }
  for (const [id, item] of Object.entries(book.items)) {
    if (item.slot === 'weapon') assert(item.weapon, 'Missing weapon ' + id);
    else assert(Object.keys(item.fits).length === (item.slot === 'shield' ? 9 : 18), 'Missing fit ' + id);
  }
  save('index.json', Buffer.from(JSON.stringify(book) + '\n'));
  console.log(Object.keys(book.poses).length + ' portraits, ' + Object.keys(book.items).length + ' equipped items.');
}

main().catch(e => { console.error(e); process.exitCode = 1; });
