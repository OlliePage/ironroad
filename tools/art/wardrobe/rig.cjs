// Source rectangles and pivots use the original paintings' pixel coordinates.
// Body parts turn about two joints. Single-point attachments follow one pivot.
// The numeric fit is 2 for leather and 3 for plate. New item names have no effect.
const { createCanvas, loadImage } = require('@napi-rs/canvas');
const path = require('node:path');
const { mantle } = require('./mantle.cjs');
const { linen } = require('./linen.cjs');
const tau = 2 * Math.PI,
  atan = Math.atan2,
  cos = Math.cos,
  sin = Math.sin,
  dist = Math.hypot;
const sprites = {};
async function setup(dir) {
  for (let f of ['cycle', 'upper', 'parts', 'extras', 'busts', 'arms', 'vessel', 'upright', 'seat', 'rowers']) {
    let im = await loadImage(path.join(dir, f + '.png'));
    let c = createCanvas(im.width, im.height),
      g = c.getContext('2d');
    g.drawImage(im, 0, 0);
    let px = g.getImageData(0, 0, c.width, c.height);
    for (let k = 3; k < px.data.length; k += 4) {
      let a = px.data[k];
      px.data[k] = a < (f == 'cycle' ? 186 : 128) ? 0 : 255;
    }
    g.putImageData(px, 0, 0);
    sprites[f] = c;
  }
}
function segment(c, src, box, origin, end, a, b, width = 1, darken = false) {
  const [x, y, w, h] = box;
  let [ox, oy] = origin,
    dx = end[0] - ox,
    dy = end[1] - oy,
    ux = b[0] - a[0],
    uy = b[1] - a[1];
  let scale = dist(ux, uy) / dist(dx, dy);
  c.save();
  c.translate(...a);
  c.rotate(atan(uy, ux));
  c.scale(scale, scale * width);
  c.rotate(-atan(dy, dx));
  c.translate(-ox, -oy);
  if (darken) c.filter = 'brightness(0.68)';
  c.drawImage(sprites[src], x, y, w, h, x, y, w, h);
  c.restore();
}
function tile(c, src, box, point, place, sx, sy = sx, rot = 0, dark = false) {
  c.save();
  c.translate(...place);
  c.rotate(rot);
  c.scale(sx, sy);
  c.translate(-point[0], -point[1]);
  if (dark) c.filter = 'brightness(0.68)';
  c.drawImage(sprites[src], ...box, ...box);
  c.restore();
}
function bust(c, type, i, head) {
  const x = (type % 2) * 627,
    y = type >= 2 ? 627 : 0;
  let breadth = type < 2 ? 0.96 + 0.036 * (i % 3) : 0.93 + 0.031 * i;
  tile(c, 'busts', [x, y, 627, 627], [x + 415, y + 163], [head[0] - 15, head[1] - 8], 0.552 * breadth, 0.56, 0.041);
}
function draw(c, name, i, item, f, worn) {
  let far = name.startsWith('far-'),
    t = f * tau + Math.PI * (far ? 1 : 0),
    cosT = cos(t),
    sinT = sin(t);
  let hip = [218, 341],
    crank = [293, 530],
    pedal = [293 + 50 * cosT, 530 + 50 * sinT],
    toe = 0.115 - 0.14 * cosT - 0.07 * sinT;
  let ankle = [pedal[0] - 29 * cos(toe) + 31 * sin(toe), pedal[1] - 31 * cos(toe) - 29 * sin(toe)];
  let dx = ankle[0] - hip[0],
    dy = ankle[1] - hip[1],
    l = dist(dx, dy),
    femur = 117,
    tibia = 122;
  let ang = atan(dy, dx) - Math.acos(Math.min(1, (l * l + femur * femur - tibia * tibia) / (2 * l * femur)));
  let knee = [hip[0] + femur * cos(ang), hip[1] + femur * sin(ang)];
  let shoulder = [295 + 2 * sin(2 * t), 173 + 3 * cos(2 * t)],
    hand = [436, 347],
    head = [366 + 2 * sin(2 * t), 109 + 3 * cos(2 * t)];
  let skin = i < 3 ? 0 : 1,
    kit = item;
  let leg = name.includes('breeches') ? kit : skin;
  let row = [0, 313, 625, 920];
  if (name.endsWith('thigh') || name.endsWith('breeches')) {
    let thigh = [
      [
        [130, 154],
        [371, 201],
      ],
      [
        [137, 438],
        [362, 505],
      ],
      [
        [131, 745],
        [364, 797],
      ],
      [
        [124, 1045],
        [361, 1109],
      ],
    ][leg];
    segment(
      c,
      'parts',
      [35, row[leg], 399, 303],
      ...thigh,
      hip,
      knee,
      leg >= 2 ? 0.79 + 0.086 * i : leg === 0 ? 0.82 + 0.12 * i : 0.88 + (i - 3) * 0.12,
      far && leg >= 2,
    );
  }
  if (name.endsWith('calf') || name.endsWith('shin')) {
    let type = name.endsWith('calf') ? skin : kit;
    let joints = [
      [
        [670, 51],
        [656, 265],
      ],
      [
        [674, 363],
        [646, 561],
      ],
      [
        [663, 689],
        [653, 872],
      ],
      [
        [669, 986],
        [644, 1194],
      ],
    ][type];
    if (type < 2) {
      c.save();
      c.beginPath();
      c.arc(knee[0], knee[1], type === 0 ? 18 + i : 22 + i, 0, tau);
      c.moveTo(knee[0] - 85, knee[1] + 1);
      c.rect(knee[0] - 85, knee[1] + 1, 180, 200);
      c.clip();
    }
    segment(
      c,
      'parts',
      [540, row[type], 221, type === 3 ? 329 : 307],
      ...joints,
      knee,
      ankle,
      type >= 2 ? 0.79 + 0.066 * i : type == 0 ? 0.78 + 0.1 * i : 0.81 + (i - 3) * 0.115,
      far && type >= 2,
    );
    if (type < 2) c.restore();
  }
  if (name.endsWith('foot') || name.endsWith('shoe')) {
    let type = name.endsWith('shoe') ? kit : 0;
    let pivot = [[957, 191], [], [964, 824], [960, 1136]][type];
    if (type == 0) {
      c.save();
      c.beginPath();
      c.arc(...ankle, 15, 0, tau);
      c.rect(ankle[0] - 60, ankle[1] - 2, 160, 100);
      c.clip();
    }
    tile(
      c,
      'parts',
      [860, row[type] + 85, 321, 220],
      pivot,
      ankle,
      type == 3 ? 0.48 : 0.47,
      type == 3 ? 0.394 : 0.454,
      toe,
      far && type >= 2,
    );
    if (type == 0) c.restore();
    tile(c, 'cycle', [1046, 782, 160, 90], [1120, 798], pedal, 0.35, 0.27, toe);
  }
  if (name == 'bicycle') {
    for (let x of [174, 464]) {
      tile(c, 'cycle', [278, 594, 414, 425], [484, 805], [x, 530], 0.415, 0.409, t * 2.125);
    }
    tile(c, 'cycle', [345, 0, 838, 590], [394, 500], [174, 530], 0.392, 0.407);
    for (let sign of [1, -1])
      segment(
        c,
        'cycle',
        [832, 740, 212, 102],
        [884, 795],
        [1118, 795],
        crank,
        [293 + sign * 50 * cosT, 530 + sign * 50 * sinT],
        1.34,
      );
  }
  if (name == 'sash') tile(c, 'extras', [0, 0, 828, 646], [414, 323], [222, 308], 0.18, 0.165, 0.16);
  if (name == 'mantle')
    mantle(c, sprites.extras, [shoulder[0] + 10, shoulder[1] - 38], 0.492, 0.356, 0.14, 'Ride', f, worn);
  if (name == 'torso' || name == 'chestpiece') {
    c.save();
    c.beginPath();
    c.moveTo(120, 0);
    c.lineTo(460, 0);
    c.lineTo(460, 286);
    c.lineTo(268, 310);
    c.lineTo(195, 310);
    c.lineTo(185, 288);
    c.lineTo(120, 278);
    c.closePath();
    c.clip();
    let type = name == 'torso' ? skin : kit;
    bust(c, type, i, head);
    c.restore();
  }
  if (name == 'headgear') {
    let type = kit;
    let pos = type == 2 ? [1018, 761] : [1034, 1052];
    tile(
      c,
      'upper',
      [880, row[type], 284, type == 2 ? 289 : 309],
      pos,
      [head[0] - 10, head[1] - 13],
      type == 2 ? 0.834 : 0.79,
    );
  }
  if (name == 'arm' || name == 'far-arm') {
    let joints = [
      [
        [608, 100],
        [768, 278],
      ],
      [
        [597, 393],
        [780, 586],
      ],
    ][skin];
    let from = far ? [shoulder[0] + 16, shoulder[1] - 8] : shoulder;
    let to = far ? [450, 339] : hand;
    segment(
      c,
      'upper',
      [480, row[skin], 390, 313],
      ...joints,
      from,
      to,
      (skin == 0 ? 0.68 + 0.13 * i : 0.85 + 0.108 * (i - 3)) * (far ? 0.88 : 1),
    );
  }
  if (name == 'gloves' || name == 'far-gloves') {
    let grip = kit == 3 ? [749, 1176] : [757, 881];
    tile(
      c,
      'upper',
      kit == 3 ? [611, 1076, 201, 152] : [687, 831, 138, 86],
      grip,
      far ? [450, 339] : hand,
      kit == 3 ? 0.68 : 0.76,
      kit == 3 ? 0.68 : 0.76,
      0.13,
      far,
    );
  }
  if (name == 'grip') tile(c, 'upper', [743, 251, 78, 62], [768, 278], hand, 0.81, 0.81, 0.08);
  if (name == 'linen') {
    linen(c, hip, knee, 'Ride', f, i, 0);
  }
  if (name == 'belt') tile(c, 'extras', [638, 785, 604, 307], [921, 943], [222, 308], 0.174 + 0.01 * i, 0.178, 0.16);
  if (name == 'pendant') tile(c, 'extras', [851, 67, 377, 549], [1042, 133], [339, 158], 0.148, 0.213, -0.405);
}

module.exports = { setup, sprites, segment, tile, ride: draw };
