// Draw registered training accessories from scratch. Run with the same locked
// @napi-rs/canvas dependency as render.cjs. All positions are in atlas pixels.
// node tools/art/wardrobe/accessory-fits.cjs "$WORK/accessories"
const fs = require('node:fs');
const path = require('node:path');
const { createCanvas, Path2D } = require('@napi-rs/canvas');
const source = 'design/concepts/train/wardrobe';
const output = process.argv[2];
if (!output || process.argv.length !== 3) throw new Error('Provide a fresh output directory for the fitted sources');
fs.mkdirSync(output); // Never overwrite a hand correction or a reviewed export.
const ink = '#27150f';
const gold = ['#533010', '#996022', '#f3bb56', '#ffebae', '#ac6624', '#653718'];
const iron = ['#302526', '#745f59', '#fff2dc', '#a9a09c', '#5d5756', '#322727'];
const hide = ['#331b11', '#79401e', '#d89155', '#994e2b', '#693416', '#341910'];
const linen = ['#583922', '#ac8151', '#f7d995', '#fff0be', '#cc935a', '#7f482a'];
const red = ['#3e0f08', '#972210', '#ff7c37', '#bf3510', '#8c1b13', '#500e06'];
let canvas, g;

function start(w, h) {
  canvas = createCanvas(w, h);
  g = canvas.getContext('2d');
  g.lineCap = g.lineJoin = 'round';
}
function shade(x, y, u, v, colors) {
  const fill = g.createLinearGradient(x, y, u, v);
  colors.forEach((color, i) => fill.addColorStop(i / (colors.length - 1), color));
  return fill;
}
function path2(d, fill, stroke = ink, w = 3) {
  const p = typeof d === 'string' ? new Path2D(d) : d;
  if (fill) {
    g.fillStyle = fill;
    g.fill(p);
  }
  if (stroke) {
    g.strokeStyle = stroke;
    g.lineWidth = w;
    g.stroke(p);
  }
}
function seam(d, color, w) {
  path2(d, null, color, w);
}
function braid(d, colors, w) {
  seam(d, ink, w + 3);
  seam(d, colors[1], w);
  seam(d, colors[2], w * 0.52);
  seam(d, colors[3], w * 0.18);
}
function disc(x, y, r, colors = gold) {
  const light = g.createRadialGradient(x - r * 0.35, y - r * 0.55, 0.01, x, y, r);
  [colors[3], colors[2], colors[1], colors[0]].forEach((v, i) => light.addColorStop(i / 3, v));
  g.beginPath();
  g.arc(x, y, r, 0, Math.PI * 2);
  g.fillStyle = light;
  g.fill();
  g.lineWidth = Math.max(1, r * 0.13);
  g.strokeStyle = ink;
  g.stroke();
}
function stitch(d, w = 2, colour = '#ffd28a') {
  g.setLineDash([w * 2.2, w * 1.45]);
  seam(d, colour, w);
  g.setLineDash([]);
}
function clip(d, fn) {
  g.save();
  g.clip(new Path2D(d));
  fn();
  g.restore();
}

// A fine directional nap, fixed phase for identical exports on every run.
function grain(strength) {
  const { width: w, height: h } = canvas;
  const frame = g.getImageData(0, 0, w, h),
    px = frame.data;
  let seed = 1789;
  for (let y = 0; y < h; y++)
    for (let x = 0; x < w; x++) {
      const i = (y * w + x) * 4;
      if (!px[i + 3]) continue;
      seed = (1664525 * seed + 1013904223) >>> 0;
      const n =
        (seed / 4294967296 - 0.5) * 1.2 +
        0.32 * Math.sin(1.4 * x + 0.93 * y) * Math.sin(0.76 * x - 1.13 * y) +
        0.15 * Math.cos(0.31 * x + 0.2 * y) * Math.sin(0.42 * x - 0.19 * y);
      for (let k = 0; k < 3; k++) px[i + k] += n * strength;
    }
  g.putImageData(frame, 0, 0);
}
function save(item, like, part, description) {
  grain(part === 'grip' ? 11 : 19);
  const base = path.join(output, item);
  const target = path.join(base, 'paint');
  fs.mkdirSync(target, { recursive: true });
  const credit = 'Ironroad original Canvas drawing using tools/art/wardrobe/accessory-fits.cjs';
  const file = path.join(target, part);
  const prompts = [
    'origin: generated',
    'date: 2026-12-30',
    'tool: tools/art/wardrobe/accessory-fits.cjs',
    'reference 1: ' + source + '/' + (part === 'grip' ? 'upper' : 'extras') + '.png',
    'reference 2: app/sources/Shared/SkillAssets.xcassets/Items/Item_' + item + '.imageset/Item_' + item + '@3x.png',
    'prompt: ' +
      description +
      ' Match the ' +
      like +
      ' attachment in the training atlas. Render the isolated ' +
      part +
      ' on a transparent canvas.',
  ];
  fs.writeFileSync(path.join(base, 'fit.json'), JSON.stringify({ item, like, credit }, null, 2) + '\n');
  fs.writeFileSync(file + '.png', canvas.toBuffer('image/png'));
  fs.writeFileSync(file + '.prompt.txt', prompts.join('\n') + '\n');
}

function crest(kind) {
  g.save();
  g.translate(-300, -12);
  g.rotate(1.36);
  const mark = (d) => braid(d, gold, 9);
  if (kind === 'bar') {
    g.rotate(0.52);
    mark('M-69 0H69');
    for (const x of [-51, 51]) {
      path2('M' + (x - 11) + ' -30h22v60h-22Z', shade(x, -30, x, 30, gold));
      disc(x, 0, 7, iron);
    }
  }
  if (kind === 'hour') {
    mark('M-69 0Q0 -65 69 0Q0 63 -69 0Z M0 -64V-34M0 32V76M-43 -29L-54 -43M43 -29L54 -43');
    disc(0, 0, 17, gold);
    path2('M0 47l13 22-13 26-13-26Z', shade(-13, 54, 13, 54, gold));
  }
  if (kind === 'road') {
    path2(
      'M0 -87Q-52 -61 4 -35Q61 -12 9 20Q-22 46 -25 86L22 86Q13 44 38 19Q76 -19 11 -43Q-29 -56 0 -87Z',
      shade(-25, 24, 50, -12, gold),
    );
    seam('M-17 81Q-11 43 24 14Q60 -15 0 -38', '#ffdfa2', 4);
  }
  g.restore();
}
const cloaks = [
  [
    'chalked_cape',
    'chalk',
    ['#453431', '#a08a76', '#f6dfc1', '#fff6e0', '#d8c3ab', '#6f5d51'],
    'Light chalk linen, dark edge binding, fine gilt stitching and a leather buckle.',
  ],
  [
    'cape_of_the_iron_bar',
    'bar',
    ['#181416', '#443b37', '#83786b', '#b2a396', '#625951', '#261e1d'],
    'Smoke-grey wool with a diagonal iron bar in beaten brass and a squared hem.',
  ],
  [
    'cape_of_the_long_road',
    'road',
    ['#171b13', '#3a4121', '#798043', '#b4a76a', '#595d2a', '#212815'],
    'Deep moss wool, curling road embroidery, gold binding and a pointed train.',
  ],
  [
    'cape_of_the_still_hour',
    'hour',
    ['#121522', '#202843', '#455984', '#909dc0', '#33405b', '#151d33'],
    'Midnight blue with sun-eye embroidery, gilt double piping and scalloped edge.',
  ],
  [
    'belted_plaid',
    'plaid',
    ['#1d2319', '#46471e', '#808042', '#b0a252', '#525329', '#292b17'],
    'Ochre windowpane tartan over olive folds, a sturdy leather clasp and hand-tied fringe.',
  ],
];

// Pleats share a single brooch, but flare along different curves at the hem.
// Light catches the top of each fold and darkens under its neighbour.
// Let the cloth lift in the slipstream. Ripples start at the brooch and
// build towards the free edge, with the deeper folds casting more shade.
function billow(index) {
  const w = 828,
    h = 646;
  const original = g.getImageData(0, 0, w, h).data,
    surface = g.createImageData(w, h);
  const target = surface.data;
  for (let y = 0; y < h; y++)
    for (let x = 0; x < w; x++) {
      const depth = Math.min(1, Math.max(0, (767 - x) / 605));
      const phase = x * 0.015 + y * 0.003 + index * 0.7;
      const fold = y * 0.021 + x * 0.009 + index;
      const u = Math.round(x - 16 * depth * Math.cos(fold) + 6 * Math.sin(phase) * depth);
      const v = Math.round(y + (y - 320) * 0.08 * depth + depth * (54 * Math.sin(phase) + 13 * Math.cos(fold)));
      if (u < 0 || v < 0 || u >= w || v >= h) continue;
      const i = (y * w + x) * 4,
        j = (v * w + u) * 4;
      const light = 1 + depth * (0.18 * Math.cos(phase) + 0.1 * Math.cos(fold));
      for (let k = 0; k < 3; k++) target[i + k] = original[j + k] * light;
      target[i + 3] = original[j + 3];
    }
  g.putImageData(surface, 0, 0);
}
function mantle([id, kind, fabric, detail], index) {
  start(828, 646);
  g.save();
  g.translate(767, 121);
  g.rotate(-0.44);
  const plaid = kind === 'plaid',
    chalk = kind === 'chalk';
  const trim = chalk ? hide : gold;
  const lengths = [
    [581, 644, 684, 660, 612, 550],
    [600, 630, 652, 614, 569, 532],
    [530, 576, 637, 715, 603, 509],
    [565, 628, 673, 649, 600, 552],
    [528, 609, 658, 657, 549, 471],
  ][index];
  const edge = [-167, -110, -37, 54, 143, 222, 269];
  for (let j = 5; j >= 0; j--) {
    const len = lengths[j],
      top = edge[j],
      low = edge[j + 1],
      sway = 25 * Math.sin(index + j * 0.87);
    const corner = kind === 'bar' ? 4 : kind === 'hour' ? 48 : 22;
    const end =
      'M' + -len + ' ' + top + 'Q' + (-len - corner) + ' ' + ((top + low) / 2 - 3) + ' ' + (-len + 4) + ' ' + low;
    const pleat =
      'M5 -21 C-254 ' +
      (top * 0.41 + sway - 63) +
      ' -342 ' +
      (top - 56 + sway) +
      ' ' +
      -len +
      ' ' +
      top +
      ' ' +
      end.slice(end.indexOf('Q')) +
      ' C-371 ' +
      (low + 67 + sway) +
      ' -183 ' +
      (low * 0.67 + sway + 29) +
      ' 5 24Z';
    const grad = shade(-len, top, -len + top * 0.12, low + 29, [
      fabric[0],
      fabric[4],
      fabric[3],
      fabric[2],
      fabric[1],
      fabric[0],
    ]);
    path2(pleat, grad, ink, 6);
    clip(pleat, () => {
      for (let t = 0; t < 1; t += 0.004) {
        const y0 =
          -21 * (1 - t) ** 3 +
          3 * (1 - t) ** 2 * t * (top * 0.41 + sway - 63) +
          3 * (1 - t) * t * t * (top - 56 + sway) +
          t ** 3 * top;
        const y1 =
          24 * (1 - t) ** 3 +
          3 * (1 - t) ** 2 * t * (low * 0.67 + sway + 29) +
          3 * (1 - t) * t * t * (low + 67 + sway) +
          t ** 3 * low;
        const xx = 5 * (1 - t) ** 3 - 3 * (1 - t) ** 2 * t * 254 - 3 * (1 - t) * t * t * 342 + t ** 3 * -len;
        // Supply a smooth bed for the painted bands below.
        g.fillStyle = shade(xx, y0, xx, y1, [fabric[0], fabric[3], fabric[2], fabric[4], fabric[1], fabric[0]]);
        g.fillRect(xx - 6, y0 - 14, 9, y1 - y0 + 26);
      }
      // The threads follow the fall of the fabric.
      const flow = (y) =>
        'M4 0 C-208 ' + (y * 0.48 + sway - 21) + ' -347 ' + (y + sway) + ' ' + (-len - 55) + ' ' + (y + 6);
      if (plaid) {
        for (let x = 95; x < len + 35; x += 100) {
          const cross = 'M' + -x + ' -290q-47 235 20 625';
          seam(cross, '#26180777', 41);
          seam(cross, '#f4b3339e', 22);
          seam(cross, '#342a14b0', 5);
        }
        seam(flow(low - 24), '#f0a72bab', 27);
        seam(flow(low - 24), '#351e1066', 6);
      }
      seam(flow(low - 14), '#230e095b', 8);
      seam(flow(low - 21), '#ffd69f29', 5);
      if (j === 0 || j === 5) {
        const outside = j === 0 ? top + 14 : low - 9;
        braid(flow(outside), trim, 11);
        stitch(flow(outside + (j === 0 ? 12 : -12)), 3);
      }
      g.fillStyle = shade(-355, 0, 20, 0, ['#1c0b0000', '#27170718', '#270d0344']);
      g.fillRect(-775, -350, 800, 750);
    });
    braid(end, trim, plaid ? 15 : 10);
    if (kind === 'hour') {
      g.save();
      g.translate(12, 0);
      braid(end, gold, 4);
      g.restore();
    }
    if (plaid)
      for (let y = top + 4; y <= low - 2; y += 6) {
        const x = -len - 11 * Math.sin((Math.PI * (y - top)) / (low - top));
        const d = 'M' + x + ' ' + y + 'q-13 0 -29 ' + (5 + 7 * Math.sin(y));
        seam(d, ink, 6);
        seam(d, y % 4 ? '#be7624' : '#f6b04a', 3.4);
      }
  }
  if (!chalk && !plaid) crest(kind);
  path2('M-144 -20 Q-82 -113 16 -32 L13 13Q-57 -34 -143 -10Z', shade(0, -70, -10, 0, fabric), ink, 6);
  if (plaid || chalk) {
    path2('M-107 -54Q-54 -35 -37 -59L-24 41Q-75 50 -106 19Z', shade(-104, -20, -19, -33, hide), ink, 5);
    braid('M-90 -28L-50 -33L-41 23L-83 29Z', gold, 7);
  }
  disc(0, 0, 31, iron);
  disc(0, 0, 20, gold);
  g.restore();
  billow(index);
  save(id, 'tattered_cape', 'cape', detail);
}

function bar(x, y, w, h, colors) {
  path2('M' + x + ' ' + y + 'h' + w + 'v' + h + 'h' + -w + 'Z', shade(x, y, x, y + h, colors), ink, 1.5);
}
function tie(x, y, color, detail) {
  g.save();
  g.translate(x, y);
  g.rotate(-1.02);
  braid('M-23 2Q-4 -4 26 -1', color, 6);
  braid('M-24 6Q-3 1 22 4', color, 5);
  if (detail === 'knot') {
    braid('M3 4Q20 18 17 25M4 4Q-7 11 -10 25', color, 4);
    disc(3, 3, 6, color);
  } else {
    path2('M-12 -7h24v16h-24Z', shade(-10, -7, -10, 9, iron), ink, 2);
    path2('M-7 -4h14v10h-14Z', '#3b2316', ink, 1);
    seam('M0 -1L-1 8', '#efcf93', 2);
  }
  g.restore();
}

const shortGloves = [
  [
    'twinbell_bracers',
    ['#1d171d', '#433440', '#756d7e', '#bdafad', '#5d5161', '#2c2229'],
    'Smoky grey and brown half gloves with burgundy cords and a brass dumbbell badge.',
  ],
  [
    'fellrunners_gloves',
    ['#211913', '#3f3d1e', '#8d8b45', '#c7b576', '#626034', '#242012'],
    'Heather-green fingerless wool with a plum binding and stitched brown finger guards.',
  ],
  ['abbey_handwraps', linen, 'Oatmeal linen strips on a dark leather pad with a twisted straw cuff and brass stud.'],
  [
    'still_hour_handwraps',
    ['#281910', '#8f6a46', '#f9e5b7', '#fff1cd', '#c69b65', '#65401e'],
    'Ivory wraps with a blue cuff, gold binding and an embroidered gold wheel.',
  ],
  [
    'linen_wrist_wraps',
    ['#4c2e18', '#a57850', '#dfb073', '#ffdb9b', '#caa374', '#644a30'],
    'Tan linen crossing at the wrist, brass-coloured selvage and bare fingers.',
  ],
];
const dusk = ['#160e23', '#282445', '#5c6e9a', '#8999c4', '#263358', '#191829'];
const flesh = ['#4b200d', '#a64a24', '#ffad5d', '#fac07a', '#dc7434', '#6a3116'];
const plum = ['#210e22', '#442537', '#9e5a7a', '#e8a0b2', '#773554', '#311825'];
function shortGrip([id, cloth, detail], k) {
  start(138, 86);
  const half = k <= 1;
  // Palm swelling above the handle. The common registration is (70,50).
  const hand = 'M12 55Q12 31 32 9L54 17Q74 9 90 15L107 21Q123 38 111 55Q102 73 81 78L57 75Q36 61 12 55Z';
  path2(hand, shade(50, 12, 63, 79, k === 4 ? flesh : cloth), ink, 5);
  const back = 'M13 55Q15 23 30 11L61 18Q96 8 104 25Q80 27 64 64L52 73L12 55Z';
  path2(back, shade(42, 11, 60, 72, cloth), ink, 3);
  if (!half) {
    clip(back, () => {
      for (let t = 0; t < 5; t++) {
        g.save();
        g.translate(7 + t * 13, -1);
        g.rotate(0.14 * t);
        path2('M-8 14Q17 22 78 3L78 21Q35 39 -8 37Z', shade(21, 9, 25, 32, cloth), '#5c3726', 1.5);
        g.restore();
      }
      if (k === 4) {
        path2('M2 53L80 2L92 9L21 74Z', shade(27, 26, 45, 43, linen), ink, 2);
        stitch('M12 54L84 7', 1.5);
      }
    });
  } else {
    stitch('M30 15Q58 23 80 17Q94 15 98 21', 1.7);
  }
  // Four independent bent fingers. Half-gloves terminate before the first joint.
  for (let i = 3; i >= 0; i--) {
    g.save();
    g.translate([67, 79, 91, 102][i], [46, 34, 27, 22][i]);
    g.rotate(-0.33 + i * 0.035);
    const finger = 'M-10 5Q-10 -5 1 -6Q11 -6 12 7L11 26Q5 38 -5 33L-10 28Z';
    path2(finger, shade(-10, 0, 12, 0, k === 2 || k === 3 ? cloth : flesh), ink, 3);
    if (k !== 4) {
      const strip = half ? hide : cloth;
      path2('M-10 6Q-10 -5 1 -5Q11 -5 12 6L12 15Q1 10 -10 17Z', shade(-10, 5, 11, 1, strip), ink, 2);
      seam('M-7 14Q3 10 10 13', half ? '#d28b53' : '#fff0bf', 1.8);
    }
    seam('M-5 21Q0 18 8 20', '#763920aa', 1.6);
    g.restore();
  }
  if (k === 0) {
    tie(29, 34, red, 'knot');
    bar(45, 33, 29, 6, gold);
    bar(45, 27, 7, 18, gold);
    bar(67, 27, 7, 18, gold);
  } else if (k === 1) {
    tie(28, 34, plum, 'knot');
    stitch('M49 34Q59 25 74 25', 2, '#f4d690');
  } else if (k === 2) {
    path2('M19 59Q16 38 40 15L53 20Q31 45 36 66Z', shade(23, 56, 42, 19, hide), ink, 2.3);
    braid('M14 54Q15 28 33 12', linen, 7);
    stitch('M14 54Q15 28 33 12', 2.5, '#a16431');
    disc(33, 35, 6);
  } else if (k === 3) {
    path2('M8 51Q8 29 29 7L61 17Q39 36 37 68Z', shade(25, 10, 30, 66, dusk), ink, 3);
    seam('M11 50Q10 29 31 10M40 64Q40 41 59 18', '#eeb851', 3);
    disc(31, 34, 10);
    disc(31, 34, 7, dusk);
    for (let a = 0; a < Math.PI * 2; a += Math.PI / 4) {
      g.save();
      g.translate(31, 34);
      g.rotate(a);
      seam('M0 0L13 0', '#fbc15a', 1.8);
      g.restore();
    }
  } else {
    braid('M11 56Q12 31 32 10', gold, 4);
  }
  save(id, 'leather_palm_guards', 'grip', detail);
}
const longGloves = [
  [
    'knurled_gauntlets',
    hide,
    iron,
    'Chestnut hide with a diamond-knurled palm, silver knuckle plate and square buckle.',
  ],
  [
    'blackiron_gauntlets',
    ['#151011', '#333239', '#6a7280', '#838fa2', '#414552', '#140f12'],
    gold,
    'Blue-black iron lames, brass seams and a pair of gold cuff rivets.',
  ],
  [
    'stoker_gauntlets',
    ['#100c0a', '#251816', '#564036', '#795949', '#372321', '#1a0f0e'],
    red,
    'Charred leather with ember-orange cuffs, brass studs and a black strap.',
  ],
  ['tidewalker_gloves', hide, dusk, 'Waxed brown leather, slate-blue oilskin at the cuff and a buckled hide strap.'],
];
function longGrip([id, cloth, accent, detail], k) {
  start(201, 152);
  const black = k === 1;
  const metal = k === 0 || black;
  const cuff = k === 0 ? hide : black ? cloth : accent;
  // Forearm approaches the grip from the upper left. Hand pivot (138,100).
  const sleeve = 'M9 59Q13 17 51 8L121 67Q93 92 92 116L9 59Z';
  path2(sleeve, shade(38, 14, 4, 70, cuff), ink, 6);
  clip(sleeve, () => {
    for (let i = 0; i < 4; i++) {
      g.save();
      g.translate(20 * i, 16 * i);
      path2('M-4 48Q8 16 40 7Q24 17 18 54Z', shade(32, 33, 12, 61, ['#fff3bb34', '#ffffff00']), null);
      g.restore();
    }
    if (k === 0)
      for (let j = -5; j < 12; j++) {
        seam('M' + j * 13 + ' 0l40 84M' + j * 13 + ' 0l-53 82', '#311c10ac', 2);
      }
  });
  braid('M9 63Q7 21 50 8', metal ? accent : iron, 8);
  if (k > 1) {
    path2('M19 74Q20 36 65 16L87 36Q46 54 43 91Z', shade(49, 26, 21, 77, cloth), ink, 4);
    disc(36, 56, 5);
    disc(58, 37, 5);
    braid('M35 40L55 58', gold, 5);
  } else if (black) {
    disc(29, 58, 6);
    disc(53, 27, 6);
  } else {
    tie(58, 57, hide, 'buckle');
  }
  const palm = 'M89 83Q103 55 128 63L162 67Q186 77 182 103L157 123Q117 132 93 109Z';
  path2(palm, shade(130, 61, 120, 122, cloth), ink, 6);
  braid('M76 104Q76 76 103 57', metal ? accent : hide, 9);
  braid('M89 115Q87 86 115 64', metal ? accent : hide, 6);
  if (k === 0) {
    path2('M105 88Q106 75 121 68L162 73L151 93L116 105Z', shade(124, 66, 137, 95, iron), ink, 4);
    disc(119, 83, 4, iron);
  } else {
    seam('M112 75Q128 67 161 77', black ? '#b5bac9' : '#bd8b60', 4);
    stitch('M105 85Q134 77 164 83', 2);
  }
  for (let i = 3; i >= 0; i--) {
    g.save();
    g.translate([128, 143, 159, 173][i], [107, 94, 86, 80][i]);
    g.rotate(-0.21 + i * 0.04);
    const finger = 'M-12 4Q-9 -9 1 -8Q13 -7 13 6L12 26Q7 35 -6 33L-11 27Z';
    path2(finger, shade(-11, 0, 13, 0, cloth), ink, 4);
    seam('M-9 13Q0 10 11 13', '#27130e', 3);
    if (metal) {
      path2('M-10 0Q-6 -8 3 -7Q12 -4 12 5L12 12Q1 9 -10 14Z', shade(-9, 0, 13, 0, black ? cloth : iron), ink, 2);
      seam('M-9 13Q1 9 11 12', black ? '#f8ba54' : '#d5bca2', 2.5);
      disc(2, 2, 3.5, accent);
    } else {
      seam('M-6 -2Q4 -8 9 1', '#dab180', 2);
      stitch('M-7 17Q0 14 9 16', 1.4);
      seam('M-4 22Q-3 25 0 27', '#ffc79689', 2);
    }
    g.restore();
  }
  save(id, 'plate_gauntlets', 'grip', detail);
}

// A ribbed textile end shared by the felt sash and llama wool scarf.
function fringe(x, y, length, colors, turn, scale = 1) {
  g.save();
  g.translate(x, y);
  g.rotate(turn);
  g.scale(scale, 1);
  const end =
    'M-38 0Q-28 ' + length * 0.5 + ' -56 ' + length + 'L38 ' + (length + 8) + ' Q67 ' + length * 0.42 + ' 36 0Z';
  path2(end, shade(-45, 0, 47, 0, colors), ink, 6);
  clip(end, () => {
    for (let i = -55; i < 45; i += 7) {
      const stroke = 'M' + i + ' 0 Q' + (i + 20) + ' ' + length * 0.5 + ' ' + (i - 3) + ' ' + (length + 10);
      seam(stroke, '#310d0026', 3);
      stitch(stroke, 1.5, '#ffcf997a');
    }
    for (let n of [18, 45]) seam('M-64 ' + (length - n) + 'l118 11', '#ffdb8e', 6);
    stitch('M-64 ' + (length - 32) + 'l118 11', 6, '#ffdb8e');
  });
  for (let i = -54; i < 38; i += 7) {
    const tassel = 'M' + i + ' ' + (length + 4 + i * 0.09) + 'q-3 14 -10 ' + (29 + 5 * Math.sin(i));
    seam(tassel, '#562613', 8);
    seam(tassel, colors[2], 5);
    seam(tassel, '#f9b467', 2);
  }
  g.restore();
}
function sash() {
  start(828, 646);
  g.save();
  g.translate(414, 323);
  const roll =
    'M-249 -57Q-241 -92 -202 -96Q7 -123 210 -84Q243 -72 247 -28L242 35Q228 81 171 77Q34 95 -206 72Q-261 67 -253 -5Z';
  path2(roll, shade(0, -114, 0, 92, red), ink, 8);
  clip(roll, () => {
    for (let y of [-104, -45, 10]) {
      const wrap = 'M-299 ' + y + 'q194 48 608 -10l5 83q-360 -2 -622 8Z';
      path2(wrap, shade(4, y + 6, 2, y + 91, red), '#702111', 5);
      seam('M-303 ' + (y + 11) + 'q196 44 612 -9', '#ffc157', 6);
    }
    g.save();
    g.translate(-312, 0);
    for (let i = 0; i < 17; i++) {
      const h = 7 - Math.abs(7 - i) ** 2 * 0.55;
      seam('M' + i * 38 + ' ' + h + 'l19 -16 19 16', '#ffbb57', 6);
    }
    g.restore();
  });
  fringe(130, 14, 136, red, 0.31);
  fringe(161, 4, 146, red, -0.3);
  path2('M104 -96 Q153 -108 201 -74 Q179 -9 204 61 L112 76 Q78 -15 104 -96Z', shade(91, 19, 205, 12, red), ink, 8);
  seam('M132 -91Q111 12 135 67M171 -81Q153 -11 177 61', '#efac4a', 7);
  g.restore();
  save(
    'ironbelly_sash',
    'tattered_cape',
    'cape',
    'Wrap the red Gatepost sash in overlapping folds at the waist. Add the gold chevrons, side knot and two short fringed ends.',
  );
}

function scarf() {
  start(377, 549);
  const wool = ['#481909', '#ac4316', '#ec822a', '#ffc66a', '#ce581b', '#66220e'];
  fringe(197, 127, 281, wool, 0.145, 1.23);
  fringe(269, 98, 348, wool, -0.06, 1.17);
  for (let j = 0; j < 3; j++) {
    g.save();
    g.translate(180 + j * 3, 72 + j * 42);
    g.rotate(j === 1 ? -0.16 : 0.015);
    const band = 'M-154 -25Q-157 -56 -107 -55C-33 -51 117 -26 149 -49Q183 13 118 44Q-9 74 -132 26Q-153 21 -154 -25Z';
    path2(band, shade(2, -48, -2, 56, wool), ink, 7);
    clip(band, () => {
      for (let t = -150; t <= 150; t += 8) {
        const turn = j === 1 ? -1 : 1;
        const thread = 'M' + t + ' -62q' + turn * 24 + ' 46 8 124';
        seam(thread, '#56140022', 4);
        stitch(thread, 2.6, '#ffce7166');
      }
      seam('M-158 -30Q51 11 155 -46', '#ffd27292', 5);
      seam('M-171 7Q-10 72 164 6', '#9c310a75', 6);
    });
    g.restore();
  }
  g.save();
  g.translate(213, 138);
  g.rotate(0.35);
  path2('M-44 -67Q9 -83 72 -33Q48 -2 51 48Q-3 64 -70 20Q-41 1 -44 -67Z', shade(-62, 15, 59, -4, wool), ink, 6);
  for (let i = -43; i < 44; i += 7) stitch('M' + i + ' -56q16 45 -6 81', 2, '#ffbd58aa');
  g.restore();
  save(
    'llama_wool_scarf',
    'road_amulet',
    'amulet',
    'Three overlapping coils of burnt orange llama wool at the neck, binding knot, shaded ribbing and twin pale geometric borders above the fringes.',
  );
}

function seaGlass() {
  start(377, 549);
  const loop = 'M154 351C31 269 -8 83 89 59C160 40 229 46 214 157Q207 279 154 351Z';
  braid(loop, linen, 19);
  stitch(loop, 5, '#784e2c');
  for (let i = 0; i < 3; i++) {
    g.save();
    g.translate(100 + 19 * i, 293 + 19 * i);
    g.rotate(-0.72);
    bar(-15, -4, 28, 15, gold);
    g.restore();
  }
  const sea = ['#082223', '#093e3b', '#138979', '#50c9ab', '#b3fff5'];
  const gem = 'M142 337Q111 339 85 395Q50 461 88 498Q116 526 188 507Q237 491 227 438Q209 333 142 337Z';
  const gloss = g.createRadialGradient(121, 388, 3, 158, 424, 111);
  [...sea].reverse().forEach((v, i) => gloss.addColorStop(i / 4, v));
  path2(gem, gloss, ink, 8);
  seam('M102 398Q111 374 137 369', '#d9fff3cf', 12);
  seam('M101 493Q157 513 200 482', '#4dbca2aa', 8);
  disc(94, 417, 4, ['#70b69e', '#91dfd6', '#bffafa', '#edffff']);
  path2('M121 338Q119 305 143 305Q182 308 180 341L173 363Q139 346 117 373Z', shade(115, 341, 180, 342, gold), ink, 6);
  braid('M118 377Q139 348 177 364', gold, 11);
  save(
    'tidewater_amulet',
    'road_amulet',
    'amulet',
    'Turquoise-green sea glass, a hand-formed brass bail and twisted ochre cord. Catch a rounded pale highlight on the upper left.',
  );
}

cloaks.forEach(mantle);
shortGloves.forEach(shortGrip);
longGloves.forEach(longGrip);
sash();
scarf();
seaGlass();
