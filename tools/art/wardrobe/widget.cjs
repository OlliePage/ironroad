// Front fittings for the large Skills widget. Run from the root with the
// locked wardrobe dependencies. Coordinates refer to front.cjs's 312 x 488
// paintings. Leave room beside the fists for the head of a hanging weapon.
const { createCanvas, loadImage, Path2D } = require('@napi-rs/canvas');
const fs = require('node:fs');
const assert = require('node:assert/strict');
const output = 'design/assets/WidgetGear';
const builds = ['1', '20', '40', '60', '80', '99', 'Upper', 'Lower'];
// Arm and leg fits vary independently on the two mixed paintings.
const shoulders = [0, 0, 1, 1, 2, 3, 2, 1];
const legs = [0, 0, 0, 0, 1, 2, 0, 1];
const hands = [
  [80, 260, 228], [80, 260, 228], [80, 260, 231], [80, 260, 231],
  [74, 264, 236], [57, 266, 253], [74, 264, 236], [77, 264, 234],
];

// Grip and shaft angle measured on a 128 px square of each catalogue painting.
// Final length in portrait pixels. Long hafts stand upright at the shoulder.
const weapons = {
  ironbound_barbell: [26, 68, -30, 161],
  blued_steel_barbell: [36, 73, -34, 161],
  moor_cudgel: [40, 89, -51, 163],
  rusted_dirk: [42, 88, -50, 93],
  wood_axe: [39, 91, -51, 159],
  pitch_torch: [36, 92, -51, 164, true],
  iron_maul: [40, 90, -51, 184],
  ash_spear: [53, 72, -49, 387, true],
  quarry_blade: [43, 88, -47, 220],
  ember_brand: [50, 88, -50, 211],
  reeve_hammer: [43, 91, -56, 179],
  hart_spear: [50, 73, -49, 381, true],
  abbot_blade: [39, 88, -50, 230],
  ash_king_brand: [37, 90, -49, 207],
  stack_pin_dirk: [40, 89, -46, 105],
  plate_flail: [37, 89, -56, 185],
  braemar_hammer: [39, 91, -46, 214],
  fellrunners_spear: [52, 72, -46, 349, true],
  sandbag_cosh: [51, 78, -58, 124],
  chalked_hatchet: [40, 90, -54, 146],
  skipping_rope_lash: [30, 79, -68, 112],
  hex_bar_halberd: [49, 73, -49, 368, true],
  larch_caber: [54, 76, -45, 361, true],
  tidewrack_greatsword: [45, 83, -46, 304, true],
  wheelwrights_axle: [64, 63, -29, 218],
  star_iron_barbell: [63, 65, -46, 173],
  lodestone_barbell: [63, 65, -46, 173],
};

function weapon(g, id, image, x, y) {
  const [gx, gy, angle, length, high] = weapons[id];
  const mace = ['ironbound_barbell', 'blued_steel_barbell'].includes(id);
  const reach = high ? 228 : length / 1.22;
  const tip = /plate_flail|skipping/.test(id) ? 57 : high ? 14 : 21;
  const tilt = Math.atan2(x - tip, id === 'pitch_torch' ? 128 : reach);
  g.translate(x, y);
  // Leave the painted fingers in front of the shaft, including over the
  // thumb. The rest of the weapon passes in front of the forearm.
  g.beginPath();
  g.rect(-352, -512, 704, 1024);
  g.moveTo(x < 60 ? 18 : 11, -1);
  g.ellipse(-2, -1, x < 60 ? 20 : 13, x < 60 ? 18 : 15, 0, 0, Math.PI * 2);
  g.clip('evenodd');
  g.rotate((high ? -Math.PI / 2 - tilt : Math.PI / 2 + tilt) - angle * Math.PI / 180);
  const scale = length / 114;
  g.scale(scale, scale);
  if (high) {
    // Thin the long shaft across its own axis without shortening its reach.
    g.rotate(angle * Math.PI / 180);
    g.scale(1, 0.62);
    g.rotate(-angle * Math.PI / 180);
  }
  g.translate(-gx, -gy);
  // The loose wrist strap in the inventory hangs from an upturned handle.
  // Tuck the end into the fist when carried head down.
  if (mace) {
    g.filter = 'brightness(1.32)';
    g.beginPath();
    g.rect(gx - 10, 0, 128, gy + 8);
    g.clip();
  }
  g.drawImage(image, 0, 0, 128, 128);
}

// Closed hands and single boots need their own front drawings. Use the
// material colours and edging of each set, with a high left-hand light.
const materials = {
  plate: ['#241c1d', '#534c4a', '#747373', '#c8c6be', '#c3b4a4'],
  blackiron: ['#110e14', '#252538', '#51596a', '#afb7ce', '#e3a048'],
  still: ['#0d1020', '#1d2748', '#354d79', '#718caa', '#ffd473'],
  abbey: ['#33251c', '#7e6148', '#b89b72', '#fffada', '#bb8143'],
  fellrunners: ['#19120c', '#453726', '#67623a', '#c2ac73', '#995569'],
  tidewalker: ['#18100c', '#4d2d1f', '#855333', '#d9a679', '#6291ae'],
  stoker: ['#191311', '#32211c', '#663522', '#ad7045', '#fa792a'],
  wayfarer: ['#1e1615', '#43322c', '#725340', '#d0bfb0', '#ada5a1'],
  roadwarden: ['#2b190d', '#56301b', '#89522a', '#ca9663', '#d49544'],
  knurled: ['#1d1414', '#4a3030', '#794a32', '#d8a576', '#8b8881'],
  twinbell: ['#19141a', '#473139', '#87533a', '#cc9469', '#64758d'],
  hide: ['#1e120c', '#542d1d', '#935229', '#d8a167', '#dca359'],
};

function extremity(g, id, boot) {
  const [ink, dark, middle, light, trim] = materials[id.split('_')[0]] || materials.hide;
  function form(path, w, colour, edge = ink) {
    const p = new Path2D(path);
    if (colour) {
      g.fillStyle = colour;
      g.fill(p);
    }
    g.lineJoin = g.lineCap = 'round';
    g.strokeStyle = edge;
    g.lineWidth = w;
    g.stroke(p);
  }
  function metal(x, y, a, b) {
    const gradient = g.createLinearGradient(x, y, a, b);
    [ink, middle, light, middle, dark, ink].forEach((c, i) => gradient.addColorStop(i / 5, c));
    return gradient;
  }
  if (boot) {
    const low = /studs|slippers/.test(id);
    if (id === 'rope_sandals') {
      form('M-12 -9 Q7 -2 33 -8', 6, null, '#734320');
      form('M-12 -9 Q7 -2 33 -8', 2, null, '#efc688');
      form('M-10 -10 Q-11 -33 19 -25 M6 -11 L-13 -33 M-12 -38 L13 -33', 4, null, '#74491c');
      return;
    }
    if (!low) {
      form('M-21 -83 Q0 -79 20 -84 L15 -41 L19 -27 L-17 -21Z', 2, metal(-22, 0, 22, 0));
      form('M-23 -87 Q0 -81 22 -88 L20 -74 Q0 -67 -22 -74Z', 2, metal(-21, 0, 26, 0));
      form('M-21 -74 Q0 -67 20 -74', 2, null, trim);
      if (/hobnailed|roadwarden/.test(id)) {
        for (let y = -67; y < -43; y += 6) form('M-6 ' + y + 'l13 5m0 -5l-13 5', 1.7, null, light);
      } else {
        form('M-17 -49 L16 -55 L16 -47 L-17 -41Z', 1.5, dark);
        form('M0 -51 L7 -52 L7 -46 L0 -45Z', 2, dark, trim);
      }
    }
    form('M-19 -14 L-19 -1 Q5 5 40 -1 L40 -12Z', 2, ink);
    form('M-19 -12 L-19 -33 Q2 -26 14 -39 Q20 -29 32 -23 Q44 -19 40 -8 Q24 -3 11 -7Z', 2, metal(-4, -40, 15, -6));
    if (id === 'wooden_heeled_boots') form('M-17 -10 L-17 1 L-2 1 L-2 -9Z', 1, middle);
    if (id === 'still_hour_slippers') form('M-18 -32 L19 -14 M13 -36 L-9 -16', 4, null, trim);
    form('M-19 -12 L11 -7 Q24 -3 40 -8', 1.5, null, trim);
    for (let i = 0; i < 3; i++) {
      g.translate(6, 3);
      form('M-8 -17 Q-3 -30 9 -32', 2, null, ink);
      form('M-7 -17 Q-2 -29 9 -31', 1, null, light);
    }
  } else {
    const palm = metal(-18, 0, 21, 0);
    form('M-14 -23 Q-19 -14 -19 5 L-11 15 L5 16 L14 8 L11 -22Z', 2, palm);
    for (let i = 0; i < 4; i++) {
      g.save();
      g.translate(-16 + 6 * i, -4 + i);
      form('M0 0 Q4 -4 6 0 L9 12 Q5 18 1 12Z', 1.3, metal(-2, 0, 9, -2));
      form('M1 6 L7 6', 1, null, dark);
      g.restore();
    }
    form('M4 -11 Q16 -16 16 3 L11 9 L6 6 L8 0 L1 -4Z', 1.6, palm);
    if (!id.includes('palm')) {
      form('M-18 -46 Q0 -40 19 -44 L14 -17 Q0 -12 -15 -17Z', 2, metal(-19, 0, 21, 0));
      for (const y of (id.includes('wrap') ? [-43, -37, -31, -25, -19] : [-43, -19])) {
        form('M-16 ' + y + 'q15 5 32 1', 2, null, trim);
      }
      if (/plate|iron|stoker|knurled|twinbell/.test(id)) form('M-6 -36 L8 -34 L5 -25 L-2 -22Z', 1.5, dark, trim);
    }
  }
}

function fit(g, id, slot, image, index) {
  const [x, y, right] = hands[index];
  const upper = shoulders[index], lower = legs[index];
  // Map a chosen part of the source square onto the corresponding body part.
  function patch(left, top, width, height, sx = 16, sy = 16, sw = 96, sh = 96) {
    const s = image.width / 128;
    g.drawImage(image, sx * s, sy * s, sw * s, sh * s, left, top, width, height);
  }
  function centre(w, top, h, ...region) {
    patch(156 - w / 2, top, w, h, ...region);
  }
  function cut(path) {
    g.globalCompositeOperation = 'destination-out';
    g.fill(new Path2D(path));
    g.globalCompositeOperation = 'source-over';
  }
  switch (slot) {
    case 'weapon':
      return weapon(g, id, image, x, y);
    case 'shield': {
      const w = { basalt_tower_shield: 119, book_of_the_dead: 69, bumper_plate_buckler: 82 }[id] || 116;
      const h = { basalt_tower_shield: 187, wayfarer_shield: 149 }[id] || w;
      patch(right - w / 2, y - h / 2, w, h);
      break;
    }
    case 'cape':
      if (id === 'ironbelly_sash') centre(120, 187, 78, 12, 15, 104, 98);
      else centre(221, 78, id === 'belted_plaid' ? 233 : 324);
      break;
    case 'neck':
      if (id === 'llama_wool_scarf') centre(111, 65, 125);
      else if (id === 'tidewater_amulet') {
        centre(60, 76, 61, 16, 26, 96, 86);
      } else {
        g.strokeStyle = '#55311c';
        g.lineWidth = 3;
        g.stroke(new Path2D('M137 76 L156 112 L175 76'));
        g.strokeStyle = '#e7bc79';
        g.lineWidth = 1;
        g.stroke(new Path2D('M137 76 L156 112 L175 76'));
        centre(25, 107, 27);
      }
      break;
    case 'head':
      if (id.includes('helm')) centre(74, -3, 84);
      else if (id.includes('goggles')) centre(61, 28, 24, 14, 32, 100, 64);
      else if (id.includes('wreath') || id.includes('laurel')) {
        centre(72, 5, 38, 10, 12, 108, 104);
      } else if (id.endsWith('_cap')) centre(67, -3, 40, 16, 20, 96, 88);
      else {
        // Reveal the painted face inside the lining.
        centre(91, -3, 103);
        cut('M133 39 Q156 11 179 39 L176 58 Q165 87 143 69 Q133 59 133 39Z');
      }
      break;
    case 'body': {
      const width = [136, 147, 166, 194][upper];
      const sleeves = /robe|coat|hauberk|blackiron|golden/.test(id);
      const w = width + (sleeves ? 34 : 0);
      const top = sleeves ? 67 : 74;
      centre(w, top, 226 - top, 14, 15, 100, 98);
      // Cut the empty lining out of the neck and armholes. Coordinates
      // below are relative to the garment, so they grow with the chest.
      g.translate(156, top);
      g.scale(w / 150, (226 - top) / 150);
      if (!id.includes('harness')) {
        cut('M-25 -5 Q-24 26 0 26 Q24 24 24 -5Z');
        if (!sleeves) {
          const left = /jerkin|vest|tabard/.test(id);
          if (!left) g.scale(-1, 1);
          cut('M-80 12 L-49 12 C-36 22 -32 57 -49 64 L-80 66Z');
          cut('M80 17 L57 18 Q47 36 57 68 L80 68Z');
        } else if (id.includes('robe')) {
          for (const side of [-1, 1]) {
            g.save();
            g.scale(side, 1);
            cut('M39 99 Q45 71 80 65 L80 98Z');
            g.restore();
          }
        }
      }
      break;
    }
    case 'legs': {
      const width = [135, 156, 195][lower];
      if (/skirt|kilt/.test(id)) {
        centre(width + 83, 201, id === 'heather_kilt' ? 160 : 232);
        if (!id.includes('kilt')) {
          g.globalCompositeOperation = 'destination-over';
          g.fillStyle = id.startsWith('abbey') ? '#524233' : '#1c1c32';
          g.fill(new Path2D('M103 219 L209 219 L241 370 L75 370Z'));
        }
      } else {
        const short = /leather|fellrunners/.test(id);
        const h = short ? 155 : 240;
        // Fit the belt and each leg separately. The feet spread with growth.
        const sw = /greaves/.test(id) ? 66 : /chain/.test(id) ? 60 :
          /mile|tidewalker/.test(id) ? 69 : /quilted/.test(id) ? 70 : 89;
        if (short) {
          centre(width, 200, h, 64 - sw / 2, 16, sw, 96);
        } else {
          for (const side of [-1, 1]) {
            g.save();
            g.translate(156, 0);
            g.scale(side, 1);
            patch(0, 200, width / 2, h, 64, 16, sw / 2, 96);
            g.restore();
          }
        }
      }
      break;
    }
    case 'hands':
      for (const hand of [x, right]) {
        g.save();
        g.translate(hand, y);
        if (hand === right) g.scale(-1, 1);
        const scale = [0.85, 0.88, 1, 1.23][upper];
        g.scale(scale, scale);
        g.rotate(0.08);
        if (id === 'linen_wrist_wraps') {
          for (let n = 0; n < 5; n++) {
            g.fillStyle = ['#b98d5b', '#f2d099'][n % 2];
            g.fillRect(-14, -38 + 5 * n, 28, 5);
          }
        } else extremity(g, id, false);
        g.restore();
      }
      break;
    case 'ring':
      patch(right - 4, y + 3, 10, 10);
      break;
    case 'feet':
      for (const side of [-1, 1]) {
        g.save();
        g.translate(156 + side * [41, 51, 69][lower], 481);
        g.scale(side, 1);
        g.scale([1, 1.12, 1.25][lower], 1);
        extremity(g, id, true);
        g.restore();
      }
      break;
    default: throw new Error('Missing front fit for ' + id);
  }
}

// Store only the occupied rectangle and share identical frames between builds.
// The widget reads one strip at a time and flattens it into a single portrait.
// A badge beside the feet or a drifting grip must fail the export.
function checkGrip(id, i, data, body) {
  const [x, y] = hands[i];
  let contact = 0;
  for (let v = y - 19; v <= y + 20; v++) {
    for (let u = x - 20; u <= x + 20; u++) {
      if (data[((v + 12) * 352 + u + 20) * 4 + 3] < 60) continue;
      const p = (v * 312 + u) * 4 + 3;
      if ([0, 1, -1, 312, -312].some(d => body[p + d * 4] > 60)) contact++;
    }
  }
  assert(contact >= 2, 'Detached ' + id + ' on ' + builds[i]);
}

function strip(id, slot, image, portraits) {
  const frames = [], offsets = {};
  let x = 352, y = 512, maxX = 0, maxY = 0;
  for (const [i, build] of builds.entries()) {
    const canvas = createCanvas(352, 512), g = canvas.getContext('2d');
    g.translate(20, 12);
    g.imageSmoothingQuality = 'high';
    fit(g, id, slot, image, i);
    const data = Buffer.from(g.getImageData(0, 0, 352, 512).data.buffer);
    if (slot === 'weapon') checkGrip(id, i, data, portraits[i]);
    const same = frames.findIndex(frame => frame.data.equals(data));
    offsets['TravellerFront' + build] = same < 0 ? frames.length : same;
    if (same >= 0) continue;
    frames.push({ canvas, data });
    for (let p = 0; p < 352 * 512; p++) {
      if (data[p * 4 + 3] < 5) continue;
      const u = p % 352, v = Math.floor(p / 352);
      x = Math.min(x, u);
      y = Math.min(y, v);
      maxX = Math.max(maxX, u);
      maxY = Math.max(maxY, v);
    }
  }
  assert(maxX > x && maxY > y, 'Empty ' + id);
  assert(x > 0 && y > 0 && maxX < 351 && maxY < 511, 'Clipped ' + id);
  const width = maxX - x + 1, height = maxY - y + 1;
  const sheet = createCanvas(width * frames.length, height);
  const context = sheet.getContext('2d');
  frames.forEach(({ canvas }, i) => context.drawImage(canvas, x, y, width, height, i * width, 0, width, height));
  save(id + '.png', sheet.toBuffer('image/png'));
  return { slot, x, y, width, height, offsets };
}

function save(name, bytes) {
  const file = output + '/' + name;
  if (process.argv.includes('--check')) assert(fs.readFileSync(file).equals(bytes), 'Stale ' + file);
  else fs.writeFileSync(file, bytes);
}

async function main() {
  if (!process.argv.includes('--check')) fs.mkdirSync(output, { recursive: true });
  const portraits = await Promise.all(builds.map(async build => {
    const name = 'TravellerFront' + build;
    const art = await loadImage('app/sources/watchOS/WatchArt.xcassets/' + name + '.imageset/' + name + '.png');
    const g = createCanvas(312, 488).getContext('2d');
    g.drawImage(art, 0, 0);
    return g.getImageData(0, 0, 312, 488).data;
  }));
  const index = {};
  for (const row of fs.readFileSync('docs/art/item-audit.csv', 'utf8').trim().split('\n').slice(1)) {
    const [id, , , slot, , file] = row.split(',');
    if (slot) index[id] = strip(id, slot, await loadImage(file), portraits);
  }
  save('index.json', Buffer.from(JSON.stringify(index, null, 2) + '\n'));
}
main().catch(error => { console.error(error); process.exitCode = 1; });
