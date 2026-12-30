// Tailor the upper body to the original armholes, face, neck and attachment points.
// Run with a new destination, then check the resulting items through wardrobe.py.
const { createCanvas, loadImage, Path2D } = require('@napi-rs/canvas');
const fs = require('node:fs'),
  path = require('node:path'),
  assert = require('node:assert/strict');
const source = 'design/concepts/train/wardrobe',
  generator = 'tools/art/wardrobe/upper-fits.cjs';
const body = {
  abbey_robe: 'Warm stone folds with a heavy turned cowl, bronze clasp and knotted hemp cord',
  blackiron_cuirass: 'Blackened metal plates, ochre trim and domed bronze pauldrons',
  chain_hauberk: 'Overlapping rows of riveted steel links, tanned leather collar and belt',
  fellrunners_vest: 'Olive and plum jerkin from the fitted example',
  knurled_tabard: 'Midnight blue linen with a red band and small steel bars',
  linen_vest: 'Oatmeal linen with copper buttons, a repaired seam and brown piping',
  still_hour_robe: 'Dark indigo wrap with cream lapel, gold edging and a sun wheel',
  strongmans_harness: 'Crossing oxhide straps on a bare torso with broad riveted iron catches',
  tidewalker_coat: 'Weathered blue with a diagonal brown baldric, oiled shoulder cape and pale seam',
};
const heads = {
  abbey_cowl: 'Stone wool with a wrapped border and knotted drawstring',
  blackiron_helm: 'Blackened iron visor with old gold edges and bronze rivets',
  chain_coif: 'Riveted mail hood with tan leather seam binding',
  fellrunners_cap: 'Low olive crown with a plum band, bronze stud and curved peak',
  gilded_laurel: 'Chased gold laurel leaves on a burgundy tie',
  ironbound_headguard: 'Segmented oxhide skullcap with ear flap and an iron brow guard',
  night_divers_goggles: 'Sea green glass in a bronze rim with leather strap',
  still_hour_cowl: 'Blue hood with cream collar, gold sun clasp and gilded trim',
  summit_hood: 'Frost pale storm hood with leather edging and white top seam',
  tidewalker_hood: 'Navy storm hood with leather edging and white top seam',
  willow_wreath: 'Twisted willow branches with olive lancet leaves',
};
const palettes = {
  blue: ['#070e19', '#243650', '#466184', '#90adca', '#e1f2ff'],
  indigo: ['#060c1d', '#17213f', '#273e71', '#5976b2', '#b3cff2'],
  gold: ['#3c1d0b', '#89501b', '#c98539', '#f6c96f', '#fff5cc'],
  metal: ['#141019', '#413f46', '#7b7b81', '#bcbdc1', '#fff8e8'],
  dark: ['#08060d', '#1c2531', '#364055', '#657186', '#dee2e6'],
  cream: ['#2b1a12', '#7a5743', '#cda67d', '#f5e1c1', '#fffaf0'],
  wool: ['#211716', '#4c3e35', '#837469', '#b8a796', '#f3e8d6'],
  leather: ['#1e0d07', '#562914', '#994e24', '#ca8249', '#f5cd98'],
  olive: ['#141205', '#353215', '#636531', '#a9ac58', '#dbd994'],
  ice: ['#102032', '#374a65', '#7f96af', '#ccdae8', '#fafbfc'],
};
const ink = '#24150e';
function gradient(g, colors, x, y, u, v) {
  const d = g.createLinearGradient(x, y, u, v);
  colors.forEach((c, i) => d.addColorStop(i / (colors.length - 1), c));
  return d;
}
function shape(g, path, fill, stroke = ink, width = 3) {
  const p = new Path2D(path);
  if (fill) {
    g.fillStyle = fill;
    g.fill(p);
  }
  if (stroke) {
    g.strokeStyle = stroke;
    g.lineWidth = width;
    g.stroke(p);
  }
}
function band(g, d, w, material = 'leather') {
  const p = palettes[material];
  g.save();
  g.translate(1, w / 7);
  shape(g, d, null, '#170b0866', w * 1.14);
  g.restore();
  [ink, p[1], p[2], p[3]].forEach((c, i) => {
    g.save();
    g.translate(0, -i * w * 0.085);
    const colour = i === 2 ? gradient(g, [p[2], p[3], p[2], p[1], p[2]], 80, 75, 270, 330) : c;
    shape(g, d, null, colour, w * [1.13, 1, 0.65, 0.104][i]);
    g.restore();
  });
}
function stitch(g, d, width = 1.6) {
  g.save();
  g.setLineDash([4, 4]);
  shape(g, d, null, '#3b1d0b', width * 1.9);
  g.translate(0, -0.7);
  shape(g, d, null, '#f8d6a1', width);
  g.restore();
}
function rivet(g, x, y, r = 8, material = 'gold') {
  const colors = palettes[material];
  g.beginPath();
  g.arc(x, y, r, 0, Math.PI * 2);
  g.fillStyle = gradient(g, colors.slice().reverse(), x - r / 3, y - r, x + r / 3, y + r);
  g.fill();
  g.lineWidth = Math.max(1.8, r / 5);
  g.strokeStyle = ink;
  g.stroke();
}
function sun(g, x, y, r = 21) {
  g.save();
  g.translate(x, y);
  rivet(g, 0, 0, r);
  rivet(g, 0, 0, r * 0.76, 'indigo');
  for (let j = 0; j < 8; j++) {
    g.rotate(Math.PI / 4);
    shape(g, 'M-3 0 L0 -' + (r - 2) + ' L3 0 Z', '#ffd17d', null);
  }
  rivet(g, 0, 0, 4);
  g.restore();
}
// The loops alternate on neighbouring rows. Their lighting follows the curved panel.
function mail(g, step) {
  g.save();
  g.globalAlpha = 0.73;
  for (let j = 0; j < (g.canvas.height / step) * 1.4; j++)
    for (let i = 0; i < g.canvas.width / step + 1; i++) {
      const x = (i + 0.5 * (j % 2)) * step,
        y = j * step * 0.74 + Math.sin(i * 0.34 + j * 0.05) * 4;
      g.beginPath();
      g.ellipse(x, y, step * 0.41, step * 0.49, j % 2 ? -0.48 : 0.48, 0, Math.PI * 2);
      g.strokeStyle = '#161318';
      g.lineWidth = step * 0.35;
      g.stroke();
      g.strokeStyle = '#88848b';
      g.lineWidth = step * 0.19;
      g.stroke();
      g.beginPath();
      g.ellipse(x, y, step * 0.41, step * 0.49, j % 2 ? -0.48 : 0.48, 3.35, 5);
      g.strokeStyle = i % 3 === 1 ? '#c4bba9' : '#f4ebdb';
      g.lineWidth = step * 0.13;
      g.stroke();
    }
  g.restore();
}
// Dye follows the painted folds. The pattern is confined to fabric and metal.
function fabric(g, outline, dye, white, width = 1) {
  const c = createCanvas(g.canvas.width, g.canvas.height),
    q = c.getContext('2d');
  q.drawImage(g.canvas, 0, 0);
  const im = q.getImageData(0, 0, c.width, c.height),
    p = im.data;
  const colors = palettes[dye].map((h) => [1, 3, 5].map((j) => parseInt(h.slice(j, j + 2), 16)));
  for (let i = 0; i < p.length; i += 4) {
    const lum = p[i] * 0.35 + p[i + 1] * 0.55 + p[i + 2] * 0.1,
      v = Math.min(3.999, (4 * lum) / white),
      j = Math.floor(v);
    for (let k = 0; k < 3; k++) p[i + k] = colors[j][k] + (colors[j + 1][k] - colors[j][k]) * (v - j);
  }
  q.putImageData(im, 0, 0);
  g.save();
  g.clip(new Path2D(outline), 'evenodd');
  g.drawImage(c, 0, 0);
  if (width > 1) {
    g.globalCompositeOperation = 'source-atop';
    mail(g, width);
  }
  g.restore();
}
function wreath(g, golden) {
  g.translate(26, -2);
  g.scale(0.8, 0.84);
  const p = palettes[golden ? 'gold' : 'olive'];
  band(g, 'M68 134 Q127 106 229 116', golden ? 9 : 14);
  if (golden) band(g, 'M76 130 Q56 145 66 175 L64 196', 9, 'leather');
  for (let i = 0; i < 9; i++) {
    for (let sign of [-1, 1]) {
      g.save();
      g.translate(66 + 18 * i, 135 - 4.5 * i + 0.25 * i * i);
      g.rotate(sign * (0.71 - 0.012 * i + 0.13 * Math.sin(i)) - 0.28);
      if (!golden) g.scale(0.88, 0.72);
      shape(
        g,
        'M0 0 Q11 -17 42 -4 Q20 15 0 0',
        gradient(g, [p[2], p[4], p[2], p[1]], 0, -10, 0, 9),
        ink,
        1.8,
      );
      shape(g, 'M1 0 Q21 0 36 -4', null, p[1], 1.5);
      g.restore();
    }
  }
  if (golden) {
    rivet(g, 73, 136, 11);
    rivet(g, 73, 136, 6, 'leather');
  }
}
function cap(g, guard) {
  g.translate(16, 7);
  g.scale(0.84, 0.88);
  const p = palettes[guard ? 'leather' : 'olive'];
  shape(
    g,
    'M55 121 Q37 59 98 39 Q184 4 224 63 Q240 80 237 109 Q138 104 55 147 Z',
    gradient(g, [p[1], p[3], p[2], p[1]], 64, 42, 86, 118),
    ink,
    5,
  );
  for (const seam of ['M141 29 Q85 49 92 120', 'M141 29 Q181 51 184 111'])
    band(g, seam, guard ? 10 : 4, guard ? 'leather' : 'olive');
  stitch(g, 'M136 34 Q87 54 86 119 M149 32 Q186 48 190 107');
  if (guard) {
    shape(g, 'M54 118 Q63 194 99 205 L135 191 L146 111Z', gradient(g, p, 95, 204, 80, 100), ink, 5);
    band(g, 'M121 125 L130 185 Q109 205 91 201', 9, 'metal');
    stitch(g, 'M67 130 Q69 171 100 196');
    band(g, 'M55 123 Q116 95 239 100', 25, 'metal');
    for (const x of [70, 121, 180, 222]) rivet(g, x, 101 + 0.00099 * (205 - x) ** 2, 6, 'metal');
    rivet(g, 107, 170, 7, 'metal');
  } else {
    shape(
      g,
      'M54 120 Q152 90 236 98 L239 117 Q155 116 56 148Z',
      gradient(g, ['#4e2b30', '#92566b', '#4e2431'], 124, 95, 129, 132),
    );
    shape(g, 'M151 117 Q200 92 269 112 L235 127 Q213 120 151 117', gradient(g, p, 213, 129, 213, 97));
    stitch(g, 'M58 143 Q154 112 230 113');
    band(g, 'M158 116 Q207 99 268 112', 5);
    rivet(g, 94, 123, 9, 'metal');
  }
}
function hood(g, id) {
  if (id === 'willow_wreath' || id === 'gilded_laurel') return wreath(g, id === 'gilded_laurel');
  if (id === 'fellrunners_cap' || id === 'ironbound_headguard') return cap(g, id === 'ironbound_headguard');
  if (id === 'night_divers_goggles') {
    band(g, 'M86 118 Q131 107 188 120', 14, 'olive');
    band(g, 'M139 108 L139 122', 7, 'gold');
    g.save();
    g.translate(188, 120);
    g.scale(0.62, 0.74);
    rivet(g, 0, 0, 40);
    rivet(g, -2, -2, 34);
    g.beginPath();
    g.arc(0, 0, 27, 0, Math.PI * 2);
    g.fillStyle = gradient(g, ['#9ebda0', '#10473b', '#09231b', '#307968'], 0, -30, 10, 29);
    g.fill();
    g.strokeStyle = ink;
    g.stroke();
    shape(g, 'M-19 -5 Q-16 -19 -3 -20', null, '#ecffd8', 5);
    g.restore();
    return;
  }
  if (id === 'blackiron_helm') {
    fabric(g, 'M0 0H284V309H0Z', 'dark', 202);
    band(g, 'M75 139 Q140 138 253 130', 7, 'gold');
    band(g, 'M148 27 Q210 31 229 103', 10, 'gold');
    band(g, 'M60 190 L151 224 M162 216 L227 246 L250 166', 7, 'gold');
    for (const x of [86, 117, 155, 192]) rivet(g, x, 124, 8);
    return;
  }
  const chain = id === 'chain_coif',
    abbey = id === 'abbey_cowl',
    hour = id === 'still_hour_cowl';
  const wool = 'M0 0H284V74 L247 87 C205 62 152 122 154 168 L166 221 L284 230 V289 H0 Z';
  fabric(
    g,
    wool,
    abbey ? 'wool' : hour ? 'indigo' : chain ? 'metal' : id === 'summit_hood' ? 'ice' : 'blue',
    chain ? 221 : 177,
    chain ? 12 : 1,
  );
  band(
    g,
    'M160 216 Q132 150 195 100 Q222 75 244 87',
    hour ? 9 : 12,
    hour ? 'gold' : abbey ? 'wool' : 'leather',
  );
  if (chain) {
    band(g, 'M92 68 Q132 24 218 73', 9);
    band(g, 'M42 198 Q101 202 147 248', 7);
    rivet(g, 152, 232, 13, 'metal');
  } else if (abbey || hour) {
    band(g, 'M42 184 Q98 195 153 229', 25, abbey ? 'wool' : 'cream');
    if (hour) sun(g, 154, 229, 20);
    else {
      band(g, 'M148 228 L138 274 M156 226 L164 263', 9, 'cream');
      rivet(g, 151, 228, 15);
    }
  } else {
    shape(g, 'M92 65 Q141 2 226 73', null, '#e6dcc5', 4);
    stitch(g, 'M147 191 Q133 155 185 94 Q217 68 240 80');
    rivet(g, 153, 231, 12);
    rivet(g, 153, 231, 6, 'leather');
  }
}
// Paths are in painted layer coordinates. Pairs are ride, upright. The holes
// leave the bare deltoid and collar line in the original illumination.
const coat = [
  'M0 0 L298 170 Q398 215 397 290 L500 453 L372 504 L0 428 Z M207 310 C220 222 359 219 344 305 C343 355 209 390 207 310 Z',
  'M0 150 L112 205 Q185 209 232 262 L322 304 V504 H0Z M77 335 C72 257 201 234 207 315 C211 392 78 403 77 335 Z',
];
const vests = [
  'M0 0 L308 177 Q395 250 413 301 L458 614 H0 Z',
  'M0 180 L102 189 Q203 205 232 275 L322 313 V602 H0 Z',
];
const collar = ['M305 196 Q370 217 380 304', 'M113 212 Q202 221 225 274'];
const slash = ['M168 359 Q244 419 319 411', 'M69 367 Q151 431 252 375'];
const baldric = ['M151 424 Q303 417 367 276', 'M84 450 Q236 388 198 249'];
const belt = ['M129 479 L270 513', 'M85 540 L245 543'];
function harness(g, j) {
  const red = 'M120 490 L248 516',
    blue = 'M108 520 L233 547';
  for (const d of j
    ? [
        'M115 224 Q191 206 211 270 Q238 393 190 510',
        'M119 236 Q52 312 129 515',
        'M81 509 L231 518',
        'M82 546 L229 555',
      ]
    : ['M234 232 Q287 176 343 231 Q380 275 323 369 L213 498', 'M226 245 Q189 310 158 469', red, blue])
    band(g, d, 36);
  band(g, j ? 'M114 228 Q172 222 207 270' : 'M234 233 Q274 202 322 222', 19, 'metal');
  band(g, j ? 'M190 474 L207 389' : 'M242 460 L291 408', 8, 'metal');
  for (const [x, y] of j
    ? [
        [213, 375],
        [195, 466],
        [124, 480],
        [109, 425],
        [123, 511],
        [119, 547],
      ]
    : [
        [301, 394],
        [233, 471],
        [171, 429],
        [181, 374],
        [147, 495],
        [137, 525],
      ])
    rivet(g, x, y, 7, 'metal');
  stitch(
    g,
    j ? 'M119 232 Q189 217 218 273 Q238 397 199 509' : 'M237 224 Q305 157 351 240 Q380 275 323 373 L211 504',
  );
  const [x, y] = j ? [187, 534] : [199, 520];
  g.save();
  g.translate(x, y);
  g.rotate(j ? 0 : 0.19);
  shape(g, 'M-27 -27 H27 V27 H-27 Z', gradient(g, palettes.metal, -22, 20, 27, -24), ink, 6);
  shape(g, 'M-15 -11 H15 V11 H-15Z', '#563021');
  g.restore();
}
function shoulder(g, j, metal) {
  const edge = j
    ? 'M65 308 Q102 171 203 238 Q237 262 225 330 Q155 290 65 308 Z'
    : 'M183 289 Q249 171 327 224 Q365 244 353 293 Q266 246 183 289 Z';
  const [x, y] = j ? [150, 219] : [265, 204];
  const p = palettes[metal ? 'dark' : 'leather'];
  shape(g, edge, gradient(g, [p[2], p[4], p[2], p[1], p[2]], x - 55, y + 15, x - 3, y + 83), ink, 8);
  band(g, edge, 7, metal ? 'gold' : 'leather');
  for (const [x, y] of j
    ? [
        [87, 286],
        [162, 286],
        [210, 303],
      ]
    : [
        [218, 259],
        [282, 252],
        [338, 271],
      ])
    rivet(g, x, y);
}
function tunic(g, id, j) {
  const pair = (a, b) => (j ? b : a);
  const at = (...args) => pair(args.slice(0, 2), args.slice(2, 4));
  switch (id) {
    case 'strongmans_harness':
      return harness(g, j);
    case 'blackiron_cuirass':
      fabric(g, coat[j], 'dark', 213);
      for (const d of [
        collar[j],
        pair('M150 411 Q254 434 262 454 L293 443', 'M84 447 Q141 472 180 457 Q214 470 243 490'),
        pair('M317 335 L239 459', 'M171 375 L181 507'),
      ])
        band(g, d, 9, 'gold');
      shoulder(g, j, true);
      return;
    case 'chain_hauberk':
      fabric(g, coat[j], 'metal', 164, 15);
      band(g, collar[j], 18);
      band(g, pair('M211 356 Q305 406 347 315', 'M72 350 Q145 447 223 351'), 11);
      return;
    case 'linen_vest':
      fabric(g, vests[j], 'cream', 166);
      band(g, collar[j], 9);
      band(g, pair('M371 294 Q361 367 298 411 L238 538', 'M226 270 Q278 377 232 458 L234 576'), 8);
      for (const [x, y] of pair(
        [
          [347, 322],
          [314, 378],
          [267, 429],
        ],
        [
          [240, 333],
          [234, 397],
          [222, 458],
        ],
      ))
        rivet(g, x, y, 9, 'metal');
      g.save();
      g.translate(...at(162, 411, 100, 444));
      g.rotate(-0.4);
      shape(g, 'M-13 0 H23', null, ink, 2);
      for (let x = -10; x <= 20; x += 7) shape(g, 'M' + x + ' -7 l4 14', null, '#7a3420', 3);
      g.restore();
      return;
    case 'tidewalker_coat':
      fabric(g, coat[j], 'blue', 171);
      g.save();
      g.globalCompositeOperation = 'source-atop';
      band(g, baldric[j], 34);
      stitch(g, baldric[j]);
      g.restore();
      band(g, pair('M285 344 l24 26', 'M179 394 l25 22'), 11, 'gold');
      shoulder(g, j, false);
      return;
    case 'knurled_tabard':
      fabric(g, vests[j], 'blue', 190);
      band(g, collar[j], 14);
      g.save();
      g.globalCompositeOperation = 'source-atop';
      shape(g, slash[j], null, ink, 42);
      shape(
        g,
        slash[j],
        null,
        gradient(
          g,
          ['#40222c', '#904859', '#572032', '#b05a61'],
          ...pair([162, 398, 340, 420], [62, 399, 249, 399]),
        ),
        36,
      );
      g.translate(0, -12);
      stitch(g, slash[j]);
      g.translate(0, 24);
      stitch(g, slash[j]);
      g.restore();
      g.save();
      g.translate(...at(279, 407, 207, 394));
      g.rotate(j ? -0.35 : 0.16);
      band(g, 'M-34 0 H34', 10, 'metal');
      for (let side of [-1, 1])
        for (let i = 0; i < 2; i++) {
          const h = i ? 16 : 23;
          band(g, 'M' + side * (19 + i * 12) + ' ' + -h + ' v' + 2 * h, 11, 'metal');
        }
      g.restore();
      return;
    case 'still_hour_robe':
      fabric(g, vests[j], 'indigo', 177);
      band(g, collar[j], 28, 'cream');
      band(g, baldric[j], 29, 'indigo');
      band(g, baldric[j], 6, 'gold');
      band(g, belt[j], 19);
      sun(g, ...at(280, 382, 232, 365), 24);
      return;
    case 'abbey_robe':
      fabric(g, vests[j], 'wool', 157);
      for (const d of pair(
        ['M230 240 Q336 307 384 284', 'M247 224 Q334 286 380 275', 'M276 204 Q329 269 378 263'],
        ['M85 241 Q128 310 237 302', 'M96 220 Q153 302 227 279', 'M118 208 Q171 265 216 259'],
      ))
        band(g, d, 32, 'wool');
      rivet(g, ...at(357, 286, 222, 284), 18);
      rivet(g, ...at(357, 286, 222, 284), 11, 'wool');
      band(g, belt[j], 18, 'cream');
      g.save();
      g.translate(...at(134, 480, 88, 541));
      g.rotate(j ? 0 : 0.238);
      for (let i = 0; i < 15; i++) band(g, 'M' + i * 10 + ' 7 l5 -15', 5, 'cream');
      g.restore();
      return;
    default:
      throw new Error(id);
  }
}
async function main() {
  const output = process.argv[2];
  assert(output, 'Supply a new scratch output directory');
  fs.mkdirSync(output);
  const sheets = {};
  for (const key of ['busts', 'upright', 'upper'])
    sheets[key] = await loadImage(path.join(source, key + '.png'));
  for (const [id, note] of Object.entries({ ...body, ...heads })) {
    const dir = path.join(output, id);
    if (id === 'fellrunners_vest') {
      fs.cpSync(path.join(source, 'examples', id), dir, { recursive: true });
      continue;
    }
    const head = !!heads[id],
      plate = id.startsWith('blackiron'),
      harness = id === 'strongmans_harness';
    const template = head
      ? plate
        ? 'plate_helm'
        : 'leather_hood'
      : plate
        ? 'plate_cuirass'
        : 'leather_jerkin';
    const parts = head
      ? [['head', 'upper', 880, plate ? 920 : 625, 284, plate ? 309 : 289]]
      : [
          ['ride', 'busts', plate ? 627 : 0, harness ? 0 : 627, 627, 627],
          ['upright', 'upright', plate ? 734 : 159, harness ? 0 : 605, 322, 601],
        ];
    const paint = path.join(dir, 'paint');
    fs.mkdirSync(paint, { recursive: true });
    const fit = {
      item: id,
      like: template,
      credit: 'Ironroad wardrobe, procedural tailoring on original OpenAI ImageGen paintings',
    };
    fs.writeFileSync(path.join(dir, 'fit.json'), JSON.stringify(fit, null, 2) + '\n');
    const item =
      'app/sources/Shared/SkillAssets.xcassets/Items/Item_' + id + '.imageset/Item_' + id + '@3x.png';
    assert(fs.existsSync(item), item);
    for (const [key, sheet, x, y, w, h] of parts) {
      const canvas = createCanvas(w, h),
        g = canvas.getContext('2d');
      g.lineCap = 'round';
      g.lineJoin = 'round';
      const accessory = [
        'willow_wreath',
        'gilded_laurel',
        'ironbound_headguard',
        'fellrunners_cap',
        'night_divers_goggles',
      ].includes(id);
      if (!accessory) g.drawImage(sheets[sheet], x, y, w, h, 0, 0, w, h);
      if (head) hood(g, id);
      else tunic(g, id, Number(key === 'upright'));
      // Fine surface tooth on new seams. Keep untouched source pixels identical.
      const original = createCanvas(w, h),
        q = original.getContext('2d');
      if (!accessory) q.drawImage(sheets[sheet], x, y, w, h, 0, 0, w, h);
      const im = g.getImageData(0, 0, w, h),
        p = im.data,
        t = q.getImageData(0, 0, w, h).data;
      let seed = 17;
      for (let i = 0; i < p.length; i += 4) {
        if (!p[i + 3] || (p[i] === t[i] && p[i + 1] === t[i + 1] && p[i + 2] === t[i + 2])) continue;
        seed = (Math.imul(seed, 1664525) + 1013904223) | 0;
        const tooth = (seed / 2147483648) * 0.08;
        for (let j = 0; j < 3; j++) p[i + j] *= 1 + tooth;
      }
      g.putImageData(im, 0, 0);
      fs.writeFileSync(path.join(paint, key + '.png'), canvas.toBuffer('image/png'));
      fs.writeFileSync(
        path.join(paint, key + '.prompt.txt'),
        [
          'origin: generated',
          'date: 2026-12-30',
          'tool: ' + generator,
          'subject: ' + id + ' ' + key,
          'reference 1: ' + item,
          'reference 2: ' + source + '/' + sheet + '.png',
          'prompt: ' + note + '. Registered to ' + template + ' at ' + [x, y, w, h].join(', ') + '.',
        ].join('\n') + '\n',
      );
    }
  }
}
main().catch((e) => {
  console.error(e);
  process.exitCode = 1;
});
