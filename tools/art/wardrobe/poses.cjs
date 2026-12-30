// Ground contact and swing are specified separately for running and walking.
// The other poses share shoulder, elbow, hip and knee anchors. A rower faces aft.
const { tile, segment, sprites } = require('./rig.cjs');
const { mantle } = require('./mantle.cjs');
const { rowingArm } = require('./rowing-arm.cjs');
const { stroke, socket } = require('./stroke.cjs');
const { linen } = require('./linen.cjs');
const { joinElbow } = require('./skin-light.cjs');
const { sin, cos, hypot, atan2, acos, PI } = Math,
  tau = 2 * PI;
const kinds = {
  Run: ['TrainRunStride', 12],
  Walk: ['TrainWalkStride', 12],
  Row: ['TrainRowStroke', 12],
  Stand: ['TrainRunPaused', 1],
  Win: ['TrainGhostCheer', 2],
  Lose: ['TrainGhostBeaten', 2],
  Sit: ['RestRoadTallSitting', 1],
  SitWide: ['RestRoadWideSitting', 1],
  Stretch: ['RestRoadTallStanding', 1],
  StretchWide: ['RestRoadWideStanding', 1],
};
const footRow = [0, 313, 625, 920];
function add(p, r, a) {
  return [p[0] + r * cos(a), p[1] + r * sin(a)];
}

// Let the waistband cover the upper edge of the swinging thigh.
function blendInto(g, centre, radius, opacity) {
  g.save();
  g.translate(...centre);
  const mix = g.createRadialGradient(0, 0, 0, 0, 0, radius);
  mix.addColorStop(0, 'rgba(0,0,0,' + opacity + ')');
  mix.addColorStop(0.55, 'rgba(0,0,0,' + opacity * 0.88 + ')');
  mix.addColorStop(1, 'transparent');
  g.globalCompositeOperation = 'destination-out';
  g.fillStyle = mix;
  g.fillRect(-radius, -radius, 2 * radius, 2 * radius);
  g.restore();
}
function joint(a, b, u, v, sign = -1) {
  const dx = b[0] - a[0],
    dy = b[1] - a[1],
    d = hypot(dx, dy);
  return add(a, u, atan2(dy, dx) + sign * acos(Math.min(1, (u * u - v * v + d * d) / (2 * d * u))));
}
function sample(keys, t) {
  let i = 1;
  while (i < keys.length - 1 && t > keys[i][0]) i++;
  let a = keys[i - 1],
    b = keys[i];
  return a.slice(1).map((x, j) => x + ((b[j + 1] - x) * (t - a[0])) / (b[0] - a[0]));
}
function frame(mode, f, l, i, item, g, worn) {
  const sit = mode.startsWith('Sit'),
    stretch = mode.startsWith('Stretch'),
    wide = mode.endsWith('Wide'),
    row = mode === 'Row',
    walk = mode === 'Walk',
    run = mode === 'Run',
    stride = walk || run,
    win = mode === 'Win',
    lost = mode === 'Lose' && f > 0.01;
  const far = l.startsWith('far-'),
    phase = (f + (far ? 0.5 : 0)) % 1,
    side = far ? 1 : -1;
  const skin = i,
    kit = item,
    foot = l.endsWith('shoe') ? kit : 0;
  const u = f < 0.43 ? f / 0.43 : (1 - f) / 0.57,
    boat = row ? stroke(f) : null,
    recovery = f > 0.43 ? sin(PI * u) : 0;
  const hip = row
    ? boat.hip
    : [288, (win ? 72 : 0) + (walk ? 231 - 4 * cos(2 * tau * (f - 0.24)) : run ? 237 - 10 * cos(2 * tau * f) : 230)];
  const turn = row
    ? boat.turn
    : run
      ? 0.145 + 0.03 * cos(2 * tau * f)
      : walk
        ? 0.047 + 0.02 * cos(2 * tau * f)
        : lost
          ? 0.34
          : sit ? 0.19 : 0;
  const shoulder = row ? boat.shoulder : add(hip, 80, turn - PI / 2),
    head = row ? boat.head : add(hip, 130, turn - PI / 2);

  // Positions in the original rest layout. The seat and feet share the
  // same anchors at every strength, including in the cropped Watch view.
  if (sit || stretch) {
    const scale = sit ? (wide ? 1.78 : 1.32) : (wide ? 1.97 : 1.45);
    const origin = sit ? (wide ? [48, 59] : [41, 49]) : (wide ? [36, 65] : [30, 51.5]);
    g.translate(6 * origin[0], 6 * origin[1]);
    if (l === 'ground') {
      g.scale(scale, scale);
      const shadow = (x, y, width, height) => {
        const shade = g.createRadialGradient(x, y, 0, x, y, width);
        shade.addColorStop(0, 'rgba(31,18,15,0.78)');
        shade.addColorStop(1, 'rgba(31,18,15,0)');
        g.save();
        g.translate(x, y);
        g.scale(1, height / width);
        g.translate(-x, -y);
        g.fillStyle = shade;
        g.fillRect(x - width, y - width, 2 * width, 2 * width);
        g.restore();
      };
      if (sit) {
        shadow(-25, 109, 102, 12);
        tile(g, 'seat', [0, 0, 1457, 1080], [723, 246], [-4, 16], 0.108, 0.158);
        shadow(-8, 19, 49, 10);
        shadow(-90, 108, 53, 8);
      } else {
        shadow(15, 174, 79, 6);
      }
      return;
    }
    g.scale(sit ? -scale : scale, scale);
    g.translate(-hip[0], -hip[1]);
  }
  if (row) {
    g.translate(864, 0);
    g.scale(-1, 1);
  }
  if (l == 'wake') {
    for (let j = 0; j < 24; j++) {
      const k = (j * 67 + f * 171) % 660,
        alpha = 0.2 + 0.57 * sin(j * 83 + f * tau) ** 2;
      g.fillStyle = 'rgba(191,223,235,' + alpha + ')';
      g.beginPath();
      g.ellipse(136 + k, 398 + sin(11 * j + f * tau) * 13, 8 + (j % 4) * 7, 1.2 + (j % 2), -0.02, 0, tau);
      g.fill();
    }
    return;
  }
  if (l == 'hull') {
    g.save();
    if (worn === 'rook') g.filter = 'saturate(0.23) brightness(0.34)';
    tile(g, 'vessel', [10, 40, 1220, 236], [612, 105], boat.lock, 0.57, 0.61);
    g.restore();
    for (let j = 0; j < 15; j++) {
      g.fillStyle = j % 3 ? '#bbdae1b3' : '#fdf9e5cd';
      g.beginPath();
      g.ellipse(150 + 37 * j, 397 + 7 * sin(j * 18 + f * tau), 13 + (j % 4) * 4, 1.7, 0, 0, tau);
      g.fill();
    }
    return;
  }
  if (l == 'oar') {
    const { lock, grip } = boat;
    const tip = lock.map((value, axis) => value + (value - grip[axis]) * 1.84);
    segment(
      g,
      'vessel',
      [19, 300, 1208, 129],
      [118, 365],
      [1190, 365],
      grip,
      tip,
      318 / hypot(grip[0] - tip[0], grip[1] - tip[1]),
    );
    if (f < 0.43)
      for (let j = 0; j < 13; j++) {
        g.fillStyle = '#d6e6dbd3';
        g.beginPath();
        g.ellipse(
          tip[0] + 23 * sin(j * 24 + 4 * f),
          412 - 14 * sin(j * 27 + 21 * f) ** 2,
          4 + (j % 3),
          1.9,
          j * 0.4,
          0,
          tau,
        );
        g.fill();
      }
    return;
  }
  if (l === 'mantle') {
    // Wind lifts the hem behind the runner. At rest it drops back against
    // the stone, or gathers above the gunwale during the stroke.
    const fall = run ? -0.49 : walk ? -0.72 : row ? -0.25 : sit ? -0.78 : -1.09;
    const length = run ? 0.335 : walk ? 0.306 : row ? 0.195 : sit ? 0.185 : 0.29;
    const span = stride ? 0.217 : row || sit ? 0.147 : 0.185;
    mantle(g, sprites.extras, [shoulder[0] + 1, shoulder[1] - 21],
      length, span, fall, mode, f, worn);
    return;
  }
  if (l === 'pendant') {
    const scarf = row && worn === 'llama_wool_scarf';
    const collar = add(hip, row ? (scarf ? 98 : 106) : 104, turn - PI / 2);
    const swing = stride ? sin(tau * f) * (run ? 0.13 : 0.065) : row ? -0.19 * recovery : 0;
    tile(g, 'extras', [851, 67, 377, 549], [1042, 133], [collar[0] + 9, collar[1]],
      row ? 0.098 : 0.115, row ? 0.102 : 0.121, -0.31 + turn * 0.48 + swing);
    return;
  }
  if (l.endsWith('arm') || l.endsWith('gloves')) {
    const s = row ? (far ? [shoulder[0] + 14, shoulder[1] - 5] : shoulder) : [shoulder[0] + (far ? 7 : -5), shoulder[1] + (far ? -4 : 0)];
    let elbow, hand;
    if (sit) {
      // Both forearms bear against the thighs. The far wrist projects past
      // the knee, and the near hand rests just above the kneecap.
      elbow = [hip[0] + (far ? 51 : 32), hip[1] - (far ? 33 : 27)];
      hand = [hip[0] + (far ? 110 : 88), hip[1] + (far ? -3 : -10)];
    } else if (stretch) {
      elbow = [s[0] + 55, s[1] + (far ? 0 : 1)];
      hand = [hip[0] + (far ? 122 : 110), hip[1] - 105];
    } else if (row) {
      hand = [boat.grip[0] + (far ? 14 : 0), boat.grip[1] - (far ? 8 : 0)];
      elbow = joint(s, hand, 61, 68, 1);
      if (l === 'far-arm') {
        // Far scull disappears behind the rail, not inside the fist.
        const end = [425 + (425 - hand[0]) * 1.84, 400];
        segment(g, 'vessel', [19, 300, 1208, 129], [118, 365], [1190, 365],
          hand, end, 275 / hypot(hand[0] - end[0], hand[1] - end[1]), true);
      }
    } else {
      const drive = cos(tau * (phase - 0.075)),
        swing = run
          ? 1.71 + 0.85 * drive
          : walk
            ? 1.57 + 0.5 * drive
            : win
              ? -1.43 + side * (0.6 + 0.27 * cos(tau * f))
              : lost
                ? 1.47
                : 1.61 + side * 0.14;
      elbow = add(s, 56, swing);
      hand = add(
        elbow,
        60,
        run
          ? swing - 1.63 - 0.1 * drive
          : walk
            ? swing - 0.57
            : win
              ? swing - 0.3
              : lost
                ? swing - 0.17
                : swing - 0.25,
      );
    }
    if (l.endsWith('gloves')) {
      // The fist on the grip painting points down and right. Rotate about
      // its knuckles to follow the actual forearm through the whole stroke.
      const angle = atan2(hand[1] - elbow[1], hand[0] - elbow[0]);
      const long = kit === 3;
      tile(g, 'upper', long ? [611, 1076, 201, 152] : [687, 831, 138, 86],
        long ? [749, 1176] : [757, 881], hand, row ? 0.259 : 0.229, row ? 0.268 : 0.234, angle - 0.55, far);
      return;
    }
    if (row) return rowingArm(g, s, elbow, hand, skin, far);
    let y = skin ? 562 : 0;
    segment(g, 'arms', [20, 166 + y, 570, 340], [162, 308 + y], [498, 365 + y], s, elbow, skin ? 1.18 : 1);
    // The torso already carries the deltoid. Unify the two bands of
    // shadow with reflected light, keeping the arm opaque over a cape.
    if (!far) {
      g.save();
      g.translate(...s);
      g.globalCompositeOperation = 'source-atop';
      const light = g.createRadialGradient(-4, -6, 1, 0, 0, skin ? 29 : 22);
      light.addColorStop(0, '#ffbd80b0');
      light.addColorStop(0.58, '#cd7b478c');
      light.addColorStop(1, '#a34f2500');
      g.fillStyle = light;
      g.fillRect(-30, -30, 60, 60);
      g.restore();
    }
    joinElbow(g, elbow, () => segment(
      g,
      'arms',
      [615, 156 + y, 623, 345],
      [708, 344 + y],
      [1131, 343 + y],
      elbow,
      hand,
      skin ? 1.28 : 1.15,
    ));
    return;
  }
  if (l === 'torso' || l === 'chestpiece') {
    if (row) {
      // A chest piece replaces the torso slot. Paint the same head and neck
      // on both, even for a vest that leaves the chest exposed.
      const rival = worn === 'rook';
      tile(g, 'rowers', [rival ? 768 : 0, 0, 768, 1024],
        [rival ? 1126 : 465, 960], hip, skin ? 0.19 : 0.166, 0.165, turn);
      if (l === 'torso') return;
    }
    const kind = l === 'torso' ? skin : kit,
      x = (kind % 2) * 575,
      y = kind >= 2 ? 605 : 0;
    // End the bare torso inside the binding. Its old painted skirt would
    // otherwise stick out below the moving wrap or an equipped belt.
    const height = l === 'torso' ? 535 : 601;
    if (row) {
      // Dress the torso only. The same face must survive a change of jerkin.
      g.save();
      g.translate(...hip);
      g.rotate(turn);
      // Fit the collar round the neck, keeping the existing skin underneath.
      const top = 207;
      tile(g, 'upright', [x + 159, y + top, 322, height - top],
        [x + 284, y + 308], socket, skin ? 0.365 : 0.332, 0.322);
      g.restore();
      return;
    }
    tile(g, 'upright', [x + 159, y, 322, height], [x + 321, y + 559], hip, 0.307 * (skin ? 1.1 : 0.94), 0.304, turn);
    return;
  }
  if (l === 'headgear') {
    const visor = row && (worn === 'plate_helm' || worn === 'blackiron_helm');
    const pos = kit === 2 ? [1018, 761] : [1034, 1052];
    tile(
      g,
      'upper',
      [880, footRow[kit], 284, kit == 2 ? 289 : 309],
      pos,
      [head[0] - 3, head[1] - (visor ? 7 : 3)],
      row ? 0.31 : 0.409,
      row ? 0.31 : 0.403,
      turn - 0.02,
    );
    return;
  }
  if (l === 'sash') {
    tile(g, 'extras', [0, 0, 828, 646], [414, 323], [hip[0], hip[1] - 6], 0.111, 0.102, turn);
    return;
  }
  if (l === 'belt') {
    tile(g, 'extras', [638, 785, 604, 307], [921, 943], [hip[0], hip[1] - 6], 0.104, 0.099, turn);
    return;
  }
  const t = phase;
  let ankle, angle;
  if (sit) {
    ankle = [hip[0] + 80 + side * 17, hip[1] + (far ? 86 : 92)];
    angle = 0;
  } else if (row) {
    ankle = [491 + side * 4, 353];
    angle = -0.72;
  } else if (stride) {
    let [x, lift, r] = sample(
      run
        ? [
            [0, 72, 15, -0.12],
            [0.08, 65, 0, -0.12],
            [0.15, 40, 0, 0],
            [0.32, -25, 0, 0.02],
            [0.41, -57, 0, 0.36],
            [0.5, -87, 18, 0.83],
            [0.62, -92, 72, 1.16],
            [0.72, -41, 94, 1.1],
            [0.84, 35, 68, 0.5],
            [0.94, 75, 31, -0.06],
            [1, 72, 15, -0.12],
          ]
        : [
            [0, 69, 0, -0.24],
            [0.1, 46, 0, 0],
            [0.43, -35, 0, 0],
            [0.57, -62, 0, 0.42],
            [0.68, -64, 16, 0.72],
            [0.77, -15, 25, 0.42],
            [0.91, 49, 16, -0.13],
            [1, 69, 0, -0.24],
          ],
      t,
    );
    angle = r;
    ankle = [288 + x, 403 - lift - 17 * cos(r) - (r > 0 ? 39 : -11) * sin(r)];
  } else {
    ankle = [288 + side * 26, (win ? 72 : 0) + (stretch ? 390 : 382)];
    angle = 0;
  }
  const h = [hip[0] + side * 3, hip[1]],
    knee = joint(h, ankle, row ? 82 : 81, row ? 84 : 82);
  if (l === 'linen') {
    linen(g, hip, knee, mode, f, i, turn);
    return;
  }
  if (l.endsWith('thigh') || l.endsWith('breeches')) {
    const type = l.endsWith('thigh') ? skin : kit;
    const joints = [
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
    ][type];
    segment(
      g,
      'parts',
      [35, footRow[type], 399, 303],
      ...joints,
      h,
      knee,
      type < 2 ? (skin ? 0.82 : 0.97) : 0.91 + 0.16 * skin,
      far && type >= 2,
    );
    if (type < 2) {
      // Keep the top of the thigh under the wrap as the leg swings.
      blendInto(g, [h[0], h[1] - 24], 27, 0.98);
      // Only the centre of the shin is shared by both calf sizes. Blend
      // the underside of the kneecap into that strip, retaining its sides.
      g.save();
      g.translate(...knee);
      g.rotate(atan2(ankle[1] - knee[1], ankle[0] - knee[0]));
      const shade = g.createRadialGradient(13, 0, 2, 13, 0, 16);
      shade.addColorStop(0, 'rgba(0,0,0,0.96)');
      shade.addColorStop(0.48, 'rgba(0,0,0,0.78)');
      shade.addColorStop(1, 'transparent');
      g.globalCompositeOperation = 'destination-out';
      g.fillStyle = shade;
      g.fillRect(-3, -16, 32, 32);
      g.restore();
    }
  }
  if (l.endsWith('shin') || l.endsWith('bootleg')) {
    const type = l.endsWith('shin') ? skin : kit;
    const joints = [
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
    segment(
      g,
      'parts',
      [540, footRow[type], 221, type === 3 ? 329 : type === 2 ? 283 : 300],
      ...joints,
      knee,
      ankle,
      type < 2 ? (skin ? 0.83 : 1) : 0.83 + 0.16 * skin,
      far && type >= 2,
    );
  }
  if (l.endsWith('foot') || l.endsWith('shoe')) {
    const pivot = [[957, 191], [], [964, 824], [960, 1136]][foot];
    tile(g, 'parts', [860, footRow[foot] + 85, 321, 220], pivot, ankle, 0.278, 0.252, angle, far && foot >= 2);
    if (!foot) {
      // The cut across the top of the source foot is horizontal in the
      // foot's own space. Roll its opacity off *before* that cut, even
      // when the toe points down and the calf is almost horizontal.
      g.save();
      g.translate(...ankle);
      g.rotate(angle);
      const seam = g.createLinearGradient(0, -5, 0, 7);
      seam.addColorStop(0, 'black');
      seam.addColorStop(1, 'transparent');
      g.globalCompositeOperation = 'destination-out';
      g.fillStyle = seam;
      g.fillRect(-35, -35, 105, 42);
      g.restore();
    }
  }
}

const phases = [0, 0.073333, 0.146667, 0.22, 0.273333, 0.326667, 0.38, 0.453333, 0.526667, 0.6, 0.733333, 0.866667];
const modes = Object.fromEntries(Object.entries(kinds).map(([key, [name, count]]) => [name, { key, count }]));
module.exports = { frame, modes, phases };
