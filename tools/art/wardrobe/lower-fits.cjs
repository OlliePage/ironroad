// Ironroad · bespoke articulated lower garments, cut to the original pivots.
// Run node tools/art/wardrobe/lower-fits.cjs <fresh output directory> with
// the wardrobe renderer dependencies. The result is the source for wardrobe.py.
const { createCanvas, Path2D } = require('@napi-rs/canvas');
const { setup, sprites } = require('./rig.cjs');
const fs = require('node:fs');
const path = require('node:path');
const source = path.resolve(__dirname, '../../../design/concepts/train/wardrobe');
const ink = '#241916',
  seam = '#2a1714ba',
  light = '#fff2c774';
const leather = ['#361e18', '#995534', '#de9960', '#915131', '#582e20', '#301914'];
const brass = ['#62371d', '#e7983b', '#fff0b5', '#c38039', '#7e411d', '#e6a654'];
const steel = ['#413b39', '#949290', '#fff1dd', '#716f71', '#443e40', '#252022'];
const forged = ['#19191f', '#464857', '#a7a7ac', '#373947', '#21202a', '#15131a'];
const mail = ['#242024', '#756e65', '#c2b4a3', '#776e67', '#494247', '#211d20'];
const linen = ['#57463b', '#b6a086', '#ede0c4', '#b49b80', '#826d59', '#48372c'];
const plum = ['#361f31', '#743950', '#b4748b', '#743952', '#512540', '#291a2a'];
const heather = ['#302030', '#653954', '#a26a80', '#6d385b', '#482741', '#251927'];
const midnight = ['#121428', '#364166', '#687caf', '#374774', '#242c49', '#121321'];
const wool = ['#403733', '#857565', '#bda992', '#8e7d6c', '#5a4f48', '#302625'];
const red = ['#521322', '#a43142', '#ec6970', '#aa3546', '#751b2b', '#421420'];
const blue = ['#1b2637', '#485e7a', '#91aec6', '#465c76', '#2a394d', '#17202d'];
const moss = ['#35301f', '#737044', '#b2ab73', '#767448', '#4b4926', '#232114'];
const hemp = ['#654124', '#d49749', '#ffe1a1', '#c08f51', '#936138', '#54311b'];
const legs = {
  chain_leggings: [mail, 'Interlocked iron links, russet welts and forged knee cops'],
  quilted_knee_wraps: [linen, 'Quilted natural linen with crossed red and cream knee straps'],
  blackiron_greaves: [forged, 'Overlapping blued armour with gold rims and bright-edge rivets'],
  mile_eaters_leggings: [red, 'Claret cloth, reflective white piping and riveted knee leather'],
  tidewalker_breeches: [blue, 'Salt-blue cloth, wave stitching and russet leather knee patches'],
  fellrunners_breeches: [moss, 'Moss breeches with plum side gores and turned leather cuffs'],
  abbey_robe_skirt: [wool, 'Split riding skirt of warm stone wool with a knotted rope belt'],
  still_hour_skirt: [midnight, 'Split blue riding skirt with ivory inset, gold borders and sun wheel'],
  heather_kilt: [heather, 'Heather tartan in pleated panels with two leather tabs'],
};
const feet = {
  blackiron_sabatons: 'Gold-edged segments of burnished blue-black steel',
  wayfarer_boots: 'Iron toe, lapped shin guards and a buckled leather instep',
  roadwarden_boots: 'Ochre knitted cuffs, folded leather and heavy lug soles',
  hobnailed_boots: 'High laced russet boots with domed iron nails in the sole',
  rope_sandals: 'Braided rush soles beneath crossed leather straps and bare toes',
  still_hour_slippers: 'Midnight blue slippers, ivory bindings and a golden sun wheel',
  fellrunners_studs: 'Low hide trainers with olive lining, plum laces and studs',
  tidewalker_boots: 'Folded blue sailcloth cuffs, cream edging and brass strap',
};

let c;
function shade(colours, x, y, u, v) {
  const g = c.createLinearGradient(x, y, u, v);
  colours.forEach((col, i) => g.addColorStop(i / (colours.length - 1), col));
  return g;
}
function draw(d, colour, border = ink, size = 7) {
  const p = typeof d === 'string' ? new Path2D(d) : d;
  if (colour) {
    c.fillStyle = colour;
    c.fill(p);
  }
  if (border) {
    c.strokeStyle = border;
    c.lineWidth = size;
    c.stroke(p);
  }
  return p;
}
const stroke = (d, colour, width) => draw(d, null, colour, width);
function disc(x, y, rx, ry, colour, rim = ink, width = 4) {
  const p = new Path2D();
  p.ellipse(x, y, rx, ry, 0, 0, Math.PI * 2);
  return draw(p, colour, rim, width);
}
function pin(x, y, r = 6, metal = brass) {
  disc(x, y, r, r, shade(metal, x - r / 2, y - r, x + r / 2, y + r), ink, Math.max(1, r / 3));
}
function trim(d, colour, width, stitch = false) {
  stroke(d, ink, width + 5);
  stroke(d, colour, width);
  if (stitch) {
    c.setLineDash([7, 7]);
    stroke(d, '#f5c98e', 2.5);
    c.setLineDash([]);
  }
}
function wheel(x, y, r) {
  disc(x, y, r * 0.8, r * 0.8, null, '#edb555', 3);
  for (let i = 0; i < 4; i++) {
    const u = r * Math.cos((i * Math.PI) / 4),
      v = r * Math.sin((i * Math.PI) / 4);
    stroke('M' + (x - u) + ' ' + (y - v) + 'L' + (x + u) + ' ' + (y + v), '#f1be61', 3);
  }
  pin(x, y, 4);
}
function fold(x, y, width, angle) {
  c.save();
  c.translate(x, y);
  c.rotate(angle);
  c.scale(width / 100, 1);
  draw('M0 0 Q34 -6 100 -1 Q35 0 8 14Z', shade(['#201416b0', '#33161900'], 0, 0, 100, 0), null);
  draw('M1 -3 Q49 -18 100 -3 Q50 -9 1 -3', light, null);
  c.restore();
}
function rings(w, h) {
  for (let y = 0; y < h; y += 13)
    for (let x = y % 26 ? 9 : 0; x < w; x += 18) {
      disc(x, y, 7, 10, null, '#1e1b1dc7', 5);
      stroke('M' + (x - 6) + ' ' + y + 'q0 -10 8 -9', '#fff1d9a8', 3);
    }
}
function fabric(detail) {
  c.save();
  c.clip(detail);
  for (let i = 1; i < 550; i++) {
    const x = (i * 171.378) % 401,
      y = (i * i * 19.24) % 324;
    stroke('M' + x + ' ' + y + 'l4 -2', i % 2 ? '#ffe7be22' : '#14091424', 2.1);
  }
  c.restore();
}

// At rest the skirt divides along a riding slit. Each thigh carries its
// own hanging panel, so the moving leg can clear the saddle and the boat.
function skirt(palette) {
  const kilt = palette === heather,
    blueSilk = palette === midnight;
  const hem = kilt ? 245 : 281;
  const cloth = draw(
    'M-39 -65 Q-22 -79 30 -73 L' + hem + ' -88 q23 80 -3 174 L-36 65 Q-97 3 -39 -65Z',
    shade(palette, 0, -78, 0, 83),
  );
  c.save();
  c.clip(cloth);
  if (kilt) {
    for (let x = -55; x < 246; x += 55) {
      c.fillStyle = '#20173780';
      c.fillRect(x, -90, 17, 180);
      c.fillStyle = '#d8975fa8';
      c.fillRect(x + 24, -90, 4, 180);
    }
    for (let y = -82; y < 94; y += 43) {
      c.fillStyle = '#2e1a3c96';
      c.fillRect(-95, y, 385, 11);
      c.fillStyle = '#fec36c87';
      c.fillRect(-95, y + 22, 385, 4);
    }
  }
  for (let i = -2; i <= 2; i++) {
    const y = i * 34;
    c.save();
    c.translate(-25, y * 0.6);
    c.rotate(y * 0.002);
    draw('M0 0 Q130 5 325 -12 L325 15 Q131 1 0 0', shade(['#160d11ce', '#271c1b00'], 0, -4, 0, 18), null);
    draw('M13 -3 Q178 -19 325 -21 L325 -16Z', '#fff0d143', null);
    c.restore();
  }
  if (blueSilk) {
    draw('M12 -58 L298 -80 L298 -38Z', shade(linen, 0, -88, 0, -42), '#bd8035', 5);
    wheel(210, 15, 24);
    trim('M249 -90 Q270 0 245 89', shade(brass, 0, -85, 0, 85), 7);
    stroke('M260 -82 Q280 0 255 83', '#efc471', 3);
  } else if (kilt) {
    for (const x of [24, 75]) {
      trim('M' + x + ' -64l16 57', shade(leather, x, -68, x + 12, -7), 23, true);
      stroke('M' + (x - 6) + ' -48l28 -8 5 21 -27 8Z', shade(steel, x, -55, x, -26), 6);
    }
  } else {
    stroke('M258 -90 Q281 -23 256 89', seam, 7);
    stroke('M264 -90 Q287 -23 262 89', light, 3);
  }
  c.restore();
}
function thigh(palette) {
  const short = palette === heather || palette === moss;
  c.translate(short ? 96 : 89, short ? 120 : 125);
  c.rotate(short ? 0.22 : 0.265);
  if ([heather, wool, midnight].includes(palette)) return skirt(palette);
  const panel = draw(
    'M-66 -5 Q-58 -82 10 -67 Q83 -76 163 -55 Q210 -49 232 -48 C308 -59 310 49 245 49 Q205 46 169 60 Q80 85 -23 60 Q-69 43 -66 -5Z',
    shade(palette, 0, -71, 0, 69),
  );
  c.save();
  c.clip(panel);
  if (palette === mail) {
    c.translate(-75, -88);
    rings(395, 188);
    c.translate(75, 88);
  } else if (palette === forged) {
    for (const x of [115, 28]) {
      c.save();
      c.translate(x, 0);
      draw('M-65 -71 L59 -63 Q81 -13 65 55 L-57 79Z', shade(forged, 20, -63, 14, 63), ink, 10);
      stroke('M59 -63 Q81 -13 65 55', shade(brass, 0, -64, 0, 66), 8);
      for (const y of [-45, 39]) pin(51, y);
      c.restore();
    }
  } else {
    fold(-4, -45, 125, 0.26);
    fold(-37, 39, 110, -0.39);
    fold(181, 58, 89, -2.28);
    fold(207, -35, 87, 2.35);
    fold(150, 76, 132, -2.5);
    if (palette === moss) {
      draw('M-25 -42 Q70 -39 165 -4 Q55 5 -52 10Z', shade(plum, 0, -42, 0, 3), ink, 4);
      trim('M-33 -42 Q90 -33 168 -3 L205 18', shade(leather, 0, -54, 0, 9), 9, true);
      trim('M223 -56 Q199 -18 230 60', shade(leather, 0, -55, 0, 67), 30, true);
    } else if (palette === red || palette === blue) {
      stroke('M-48 -30 Q31 -50 196 -28', seam, 10);
      stroke('M-48 -30 Q31 -50 196 -28', '#e5dec9', 5);
      stroke('M38 -33 L77 4 L124 7', light, 4);
    }
  }
  c.restore();
  fabric(panel);
  if (short) return;
  if ([mail, forged, blue, red].includes(palette)) {
    const metal = palette === mail || palette === forged;
    trim('M206 -46 Q190 5 211 50', shade(leather, 190, -44, 210, 51), 14);
    const colour = metal ? (palette === mail ? steel : forged) : leather;
    const d = 'M201 -33 Q240 -67 277 -34 Q301 0 270 39 Q241 56 205 36 Q183 10 201 -33Z';
    draw(d, shade(colour, 218, -44, 256, 47), ink, 10);
    stroke(d, palette === forged ? '#df9540' : light, 4);
    for (let y of [-23, 24]) pin(212, y, 5);
    stroke('M218 -36 Q258 -51 273 -19', light, 5);
    if (!metal) {
      c.setLineDash([6, 6]);
      stroke('M233 -34 Q265 -35 272 3 Q262 35 232 33', '#f5c88c', 3);
      c.setLineDash([]);
      if (palette === blue) {
        stroke('M220 10 Q252 -16 248 -3 Q242 14 267 -10', light, 5);
        stroke('M203 8 L172 -8 L164 31', '#ead7ae', 4);
      } else {
        stroke('M230 17L246 -10L243 3L258 -12', seam, 6);
      }
    }
  } else {
    const knee = disc(238, 0, 51, 48, shade(linen, 211, -47, 248, 44), ink, 8);
    c.save();
    c.clip(knee);
    for (let i = -60; i <= 70; i += 25)
      for (let sign of [1, -1]) stroke('M' + (238 + i - 50 * sign) + ' -50l' + 100 * sign + ' 100', seam, 3);
    trim('M185 35L283 -30', shade(red, 195, 21, 277, -31), 17);
    trim('M191 -37L285 29', shade(linen, 204, -38, 274, 34), 18);
    c.restore();
  }
}

function shin(palette) {
  const short = palette === moss || palette === heather;
  if (short) {
    // The bike already supplies the calf below these two knee-length garments.
    // In upright modes this layer replaces the bare leg, on its own pivots.
    c.drawImage(sprites.parts, 540, 0, 221, 301, 0, 17, 221, 258);
    const colour = palette === heather ? plum : leather;
    trim('M93 199 Q117 212 137 203', shade(colour, 91, 203, 135, 200), 24, true);
    return;
  }
  const skirtPanel = palette === wool || palette === midnight;
  const leg = draw(
    'M84 48 Q100 9 151 31 Q185 50 164 98 L144 144 Q135 188 138 226 L134 243 Q149 299 95 298 Q59 295 69 247 Q66 201 45 150 Q36 125 58 100Z',
    shade(palette, 40, 135, 159, 158),
  );
  c.save();
  c.clip(leg);
  if (palette === mail) rings(200, 311);
  if (palette === forged) {
    draw('M33 118 L93 91 L151 140 L130 243 L74 265Z', shade(forged, 38, 160, 138, 177), ink, 10);
    stroke('M32 119 L94 94 L154 142 M67 260 L130 239', shade(brass, 51, 125, 136, 218), 6);
    stroke('M94 97 Q75 159 96 247', '#ffe8c595', 5);
    trim('M64 74 Q124 74 154 107', shade(brass, 69, 69, 149, 116), 9);
    pin(60, 133);
    pin(132, 145);
  }
  if (!skirtPanel && palette !== mail && palette !== forged) {
    fold(58, 113, 89, 0.54);
    fold(144, 150, 76, -2.52);
    fold(73, 176, 63, -0.35);
    fold(65, 210, 68, -0.2);
    fold(145, 213, 79, 2.68);
    fold(124, 240, 57, -2.87);
  }
  if (palette === blue || palette === red) {
    stroke('M105 69 Q65 127 92 226', seam, 9);
    stroke('M105 69 Q65 127 92 226', '#ebdcc0', 4);
    trim('M57 212 Q92 225 152 213', shade(palette, 62, 211, 153, 208), 15);
    stroke('M61 207 Q116 221 150 208', '#f6edcf', 3);
  } else if (palette === linen || palette === mail) {
    trim('M47 231 Q90 218 153 228', shade(leather, 63, 232, 142, 226), 17, true);
    trim('M64 76 Q119 70 171 106', shade(leather, 63, 76, 169, 88), 20);
    if (palette === linen) trim('M49 95 Q117 126 166 98', shade(red, 49, 81, 166, 106), 14);
  }
  c.restore();
  if (skirtPanel) {
    // A flared lower panel underlaps the thigh at the knee.
    const d = 'M53 87 Q80 4 145 27 Q186 45 159 122 Q148 164 169 225 Q82 268 19 226 Q47 158 53 87Z';
    draw(d, shade(palette, 16, 141, 163, 174));
    c.save();
    c.clip(new Path2D(d));
    for (let x = 26; x <= 144; x += 30) {
      const start = 77 + x * 0.4;
      draw(
        'M' + start + ' 23 Q' + (start - 10) + ' 114 ' + (x - 19) + ' 252 L' + (x + 12) + ' 262Z',
        shade(['#120f17cf', '#ffe9cf3e', '#291a1300'], x - 14, 214, x + 19, 217),
        null,
      );
    }
    if (palette === midnight) {
      draw('M140 70 Q111 175 107 262 L197 251Z', shade(linen, 102, 180, 159, 172), '#cf8f31', 6);
      trim('M10 206 Q82 236 176 201', shade(brass, 26, 211, 151, 239), 9);
      stroke('M20 190 Q78 219 175 187', '#f0b750', 4);
      wheel(73, 157, 26);
    } else {
      stroke('M9 200 Q105 245 174 199', seam, 5);
      stroke('M6 208 Q99 250 174 205', light, 4);
    }
    c.restore();
  }
}
function belt(palette) {
  if ([blue, red, wool, midnight].includes(palette)) {
    const cord = shade(hemp, 130, 95, 158, 224);
    draw('M35 93 Q258 12 571 84 L552 178 Q283 252 49 188Z', shade(palette, 152, 56, 119, 199), ink, 10);
    trim('M43 130 Q288 210 557 119', cord, 43);
    for (let x = 50; x < 550; x += 26) {
      const y = 125 + 42 * Math.sin(((x - 47) / 508) * Math.PI);
      stroke('M' + x + ' ' + (y - 17) + 'q-19 17 4 40', seam, 7);
      stroke('M' + (x + 6) + ' ' + (y - 17) + 'q-19 17 4 40', '#fff2c29e', 4);
    }
    for (let i of [-1, 1]) {
      const x = 405 + 43 * i;
      trim('M414 160 Q' + (422 + 33 * i) + ' 192 ' + x + ' 257', shade(hemp, x - 19, 201, x + 20, 202), 24);
      pin(x, 258, 19);
    }
    disc(413, 143, 46, 38, shade(hemp, 375, 106, 423, 175), ink, 7);
    stroke('M404 115 Q438 128 406 174', seam, 9);
    return;
  }
  c.drawImage(sprites.extras, 638, 785, 604, 307, 0, 0, 604, 307);
  const metal = palette === forged || palette === moss ? brass : steel;
  if (palette === forged || palette === moss || palette === heather) {
    stroke(
      'M332 136 L251 136 Q230 136 231 162 L231 224 Q231 246 255 245 L335 245',
      shade(metal, 240, 124, 270, 248),
      18,
    );
    for (let x of [162, 372, 488]) pin(x, x === 488 ? 181 : 192, 14, metal);
  }
  if (palette === moss) trim('M380 167L409 270', shade(plum, 373, 177, 422, 167), 27);
  if (palette === heather) trim('M75 136L69 208', shade(heather, 61, 136, 107, 136), 31);
}
function buckle(x, y, angle, material) {
  c.save();
  c.translate(x, y);
  c.rotate(angle);
  const d = 'M-17 -19L19 -19L19 18L-17 18Z';
  trim(d, shade(material, -15, -19, 11, 17), 6);
  stroke('M-21 0H6', ink, 10);
  stroke('M-20 0H6', shade(material, -4, -4, 0, 4), 5);
  c.restore();
}
function sandals() {
  c.drawImage(sprites.parts, 860, 85, 321, 220, 7, -1, 321, 220);
  c.save();
  c.clip(
    draw(
      'M56 152 Q117 160 141 157 Q218 166 256 152 L249 175 Q230 187 145 177 L59 175Z',
      shade(hemp, 144, 153, 142, 178),
      ink,
      5,
    ),
  );
  for (let i = 0; i < 16; i++) {
    const x = 57 + i * 12,
      y = 157 + 6 * Math.sin((Math.PI * i) / 15);
    stroke('M' + x + ' ' + y + 'q1 10 13 17', '#53331f', 5);
    stroke('M' + (x + 5) + ' ' + y + 'q1 11 13 18', '#ffd483', 4);
  }
  c.restore();
  trim('M115 100 Q145 108 179 157', shade(leather, 121, 122, 172, 92), 25, true);
  trim('M124 152 Q152 111 182 116', shade(leather, 123, 145, 151, 94), 25, true);
  pin(150, 128, 7);
}
function shoe(id) {
  if (id === 'rope_sandals') return sandals();
  if (id === 'blackiron_sabatons') {
    // Plate articulation stays identical to the greave template. Select a
    // cold steel ramp by luma to preserve the hand-painted segment bevels.
    c.drawImage(sprites.parts, 860, 1005, 321, 220, 0, 0, 321, 220);
    const pixels = c.getImageData(0, 0, 321, 220),
      p = pixels.data;
    for (let i = 0; i < p.length; i += 4) {
      const t = (p[i] * 0.3 + p[i + 1] * 0.6 + p[i + 2] * 0.1) / 255;
      const specular = 255 * t ** 1.7;
      p[i] = specular * 0.93;
      p[i + 1] = specular;
      p[i + 2] = specular + 19 * t;
    }
    c.putImageData(pixels, 0, 0);
    const gold = shade(brass, 63, 108, 157, 138);
    draw('M62 62 Q102 75 144 58 L148 116 Q107 134 69 119Z', shade(forged, 53, 84, 150, 84));
    stroke('M63 64 Q102 76 144 60', gold, 5);
    trim('M69 111 Q97 124 145 98', gold, 7);
    stroke('M68 182 Q121 189 150 189 L244 190', gold, 6);
    stroke('M135 188 Q145 140 185 133', gold, 5);
    pin(87, 126, 7);
    pin(173, 158, 6);
    return;
  }
  const low = id === 'still_hour_slippers' || id === 'fellrunners_studs';
  const slim = id === 'still_hour_slippers';
  // Use the existing traveller's ankle above the low-cut opening.
  if (low) c.drawImage(sprites.parts, 860, 85, 321, 137, 7, 5, 321, 137);
  const studs = id === 'hobnailed_boots' || id === 'fellrunners_studs';
  const colour = slim ? midnight : leather;
  const base =
    'M62 128 Q42 103 76 70 Q85 90 109 91 Q126 85 130 70 Q154 73 178 98 Q196 111 233 116 Q263 123 253 150 Q205 169 61 149Z';
  if (!low) {
    draw(
      'M61 17 Q109 3 149 20 Q137 40 151 62 L146 87 L187 123 L61 139 Q50 99 67 77 Q57 47 61 17Z',
      shade(leather, 51, 34, 150, 46),
    );
    fold(66, 52, 62, 0.19);
    fold(142, 61, 69, 2.87);
    fold(67, 69, 73, 0.29);
    fold(136, 86, 64, 3.29);
  }
  const edge = draw(base, shade(colour, 162, 74, 152, 163));
  c.save();
  c.clip(edge);
  draw('M65 88 Q134 93 128 153 L42 157Z', shade(colour, 43, 124, 99, 145), seam, 4);
  fold(110, 147, 78, -0.69);
  fold(175, 104, 46, 2.35);
  const toe = 'M179 160 Q188 112 227 114 C276 117 268 166 252 166Z';
  draw(toe, shade(id === 'wayfarer_boots' ? steel : colour, 237, 108, 225, 161), seam, 5);
  stroke('M193 133 Q211 115 232 121', light, 4);
  c.restore();
  fabric(edge);
  draw(
    'M57 143 Q101 146 130 146 Q207 160 255 143 Q266 169 241 173 L167 173 L120 162 L113 171 L61 170Z',
    shade(['#543023', '#91634a', '#341e18', '#211c18'], 108, 144, 108, 173),
    ink,
    6,
  );
  stroke('M62 149 Q129 147 156 158 H239', '#dea66e', 3);
  if (studs || id === 'roadwarden_boots') {
    for (let x of [69, 89, 105, 166, 184, 204, 224, 240]) {
      if (studs) pin(x, x < 115 ? 171 : 174, 6, steel);
      else draw('M' + x + ' 165v11h12v-11', shade(leather, x, 165, x, 180), ink, 3);
    }
  }
  if (slim) {
    trim('M64 93 Q109 121 137 76', shade(brass, 76, 104, 119, 110), 6);
    trim('M127 90L181 151', shade(linen, 166, 103, 127, 133), 27);
    trim('M123 149L175 96', shade(linen, 131, 111, 159, 144), 25);
    stroke('M118 144L167 97', '#faefd6', 3);
    wheel(95, 123, 17);
  } else if (studs || id === 'roadwarden_boots') {
    const lace = id === 'fellrunners_studs' ? plum : hemp;
    if (low) trim('M66 84 Q99 118 139 75', shade(moss, 78, 79, 90, 107), 14);
    const path = low
      ? [
          [123, 96],
          [135, 104],
          [148, 112],
          [161, 119],
        ]
      : [
          [93, 36],
          [94, 51],
          [95, 65],
          [99, 79],
          [105, 94],
          [118, 106],
          [137, 115],
          [153, 125],
        ];
    for (const [x, y] of path) {
      pin(x, y, 6, steel);
      trim('M' + x + ' ' + y + 'q13 -13 32 -12', shade(lace, x, y - 12, x, y + 3), 6);
    }
    if (id === 'roadwarden_boots') {
      draw('M48 16 Q101 0 159 16 L157 46 Q94 32 51 47Z', shade(hemp, 44, 44, 154, 19), ink, 5);
      for (let i = 57; i < 154; i += 9) stroke('M' + i + ' 16v21', seam, 3);
    }
  } else {
    if (id === 'wayfarer_boots') {
      for (let y of [46, 17]) {
        c.save();
        c.translate(0, y);
        draw('M63 0L138 6L150 38L67 31Z', shade(steel, 77, 5, 138, 18), ink, 6);
        pin(82, 18, 5);
        c.restore();
      }
    } else {
      draw('M46 14 Q97 30 153 9 L160 54 L100 41 L55 65Z', shade(blue, 49, 44, 154, 9));
      stroke('M56 55L99 34L152 48', '#e8d5ab', 4);
      fold(82, 21, 39, 0.35);
    }
    trim('M72 129Q102 96 155 89', shade(leather, 76, 94, 124, 142), 30, true);
    buckle(120, 99, -0.39, id === 'wayfarer_boots' ? steel : brass);
  }
}

// Break up the large polished planes in irregular patches. Work on the
// original geometry once, rather than introducing flicker in individual frames.
function patina(canvas, seed, iron) {
  const { width: w, height: h } = canvas;
  const image = c.getImageData(0, 0, w, h),
    p = image.data;
  function noise(x, y) {
    let v = Math.imul(x, 374761393) + Math.imul(y, 668265263) + seed;
    v = Math.imul(v ^ (v >>> 13), 1274126177);
    return ((v ^ (v >>> 16)) & 255) / 255 - 0.5;
  }
  for (let y = 0; y < h; y++)
    for (let x = 0; x < w; x++) {
      const i = (y * w + x) * 4;
      if (!p[i + 3] || p[i] + p[i + 1] + p[i + 2] < 108) continue;
      const jitter =
        noise(x, y) * 0.33 +
        noise(x >> 1, y >> 1) * 0.54 +
        noise(x >> 2, (y + (x >> 2)) >> 2) * 0.45 +
        noise(x >> 3, (y + (x >> 1)) >> 3) * 0.28;
      const delta = (iron ? 17 : 26) * jitter;
      for (let k = 0; k < 3; k++) p[i + k] += delta;
    }
  c.putImageData(image, 0, 0);
}

async function main() {
  const output = path.resolve(process.argv[2]);
  fs.mkdirSync(output);
  await setup(source);
  for (const id of [...Object.keys(legs), ...Object.keys(feet)]) {
    const [colour, description] = legs[id] || [null, feet[id]];
    const short = colour === heather || colour === moss;
    const like = colour
      ? short
        ? 'leather_leggings'
        : 'plate_greaves'
      : id === 'blackiron_sabatons'
        ? 'plate_sabatons'
        : 'wooden_heeled_boots';
    const paintings = colour
      ? [
          ['belt', 604, 307, belt],
          ['thigh', 399, 303, thigh],
          ['shin', 221, short ? 283 : 329, shin],
        ]
      : [['shoe', 321, 220, () => shoe(id)]];
    const folder = path.join(output, id);
    const inputs = path.join(folder, 'paint');
    fs.mkdirSync(inputs, { recursive: true });
    const credit =
      'Ironroad original jointed fittings drawn in tools/art/wardrobe/lower-fits.cjs with the painted traveller guides.';
    const reference =
      id === 'roadwarden_boots'
        ? 'app/sources/iOS/RoadwardenAssets.xcassets/RoadwardenBoots.imageset/RoadwardenBoots.png'
        : 'app/sources/Shared/SkillAssets.xcassets/Items/Item_' + id + '.imageset/Item_' + id + '@3x.png';
    for (const [part, w, h, paint] of paintings) {
      const canvas = createCanvas(w, h);
      c = canvas.getContext('2d');
      c.lineCap = 'round';
      c.lineJoin = 'round';
      paint(colour);
      patina(canvas, id.length * 1171, colour === forged || colour === mail || id === 'blackiron_sabatons');
      const filename = path.join(inputs, part);
      fs.writeFileSync(filename + '.png', canvas.toBuffer('image/png'));
      const details = [
        'origin: generated',
        'status: proposed',
        'date: 2026-12-30',
        'subject: ' + id + ' ' + part,
        'tool: tools/art/wardrobe/lower-fits.cjs',
        'reference 1: ' + reference,
        'reference 2: design/concepts/train/wardrobe/' + (part === 'belt' ? 'extras' : 'parts') + '.png',
        'prompt: ' +
          description +
          '. Cut the ' +
          part +
          ' for the ' +
          like +
          ' pivots. Use warm upper-left light and warm contour. Preserve the transparent joint margins.',
      ];
      fs.writeFileSync(filename + '.prompt.txt', details.join('\n') + '\n');
    }
    fs.writeFileSync(path.join(folder, 'fit.json'), JSON.stringify({ item: id, like, credit }, null, 2) + '\n');
  }
}
main().catch((e) => {
  console.error(e);
  process.exitCode = 1;
});
