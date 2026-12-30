// Ground contact and swing are specified separately for running and walking.
// The other poses share shoulder, elbow, hip and knee anchors. A rower faces aft.
const { tile, segment } = require('./rig.cjs');
const { sin, cos, hypot, atan2, acos, PI } = Math,
  tau = 2 * PI;
const kinds = {
  Run: ['TrainRunStride', 12],
  Walk: ['TrainWalkStride', 12],
  Row: ['TrainRowStroke', 12],
  Stand: ['TrainRunPaused', 1],
  Win: ['TrainGhostCheer', 2],
  Lose: ['TrainGhostBeaten', 2],
};
const footRow = [0, 313, 625, 920];
function add(p, r, a) {
  return [p[0] + r * cos(a), p[1] + r * sin(a)];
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
function frame(mode, f, l, i, item, g) {
  const row = mode === 'Row',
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
    p = 0.5 - 0.5 * cos(PI * u),
    recovery = f > 0.43 ? sin(PI * u) : 0;
  const hip = row
    ? [382 - 59 * p, 321 - 4 * p]
    : [288, (win ? 72 : 0) + (walk ? 231 - 4 * cos(2 * tau * (f - 0.24)) : run ? 237 - 10 * cos(2 * tau * f) : 230)];
  const turn = row
    ? 0.32 - 0.61 * p + 0.1 * recovery
    : run
      ? 0.145 + 0.03 * cos(2 * tau * f)
      : walk
        ? 0.047 + 0.02 * cos(2 * tau * f)
        : lost
          ? 0.34
          : 0;
  const shoulder = add(hip, 80, turn - PI / 2),
    head = add(hip, 130, turn - PI / 2);
  const lock = [406, 302],
    grip = [525 - 167 * p, 247 + 26 * recovery - 5 * p];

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
    tile(g, 'vessel', [10, 40, 1220, 236], [612, 128], lock, 0.535, 0.712);
    for (let j = 0; j < 15; j++) {
      g.fillStyle = j % 3 ? '#bbdae1b3' : '#fdf9e5cd';
      g.beginPath();
      g.ellipse(150 + 37 * j, 397 + 7 * sin(j * 18 + f * tau), 13 + (j % 4) * 4, 1.7, 0, 0, tau);
      g.fill();
    }
    return;
  }
  if (l == 'oar') {
    let tip = [406 + (406 - grip[0]) * 1.84, 302 + (302 - grip[1]) * 1.84];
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
  if (l.endsWith('arm')) {
    const s = [shoulder[0] + (far ? 7 : -5), shoulder[1] + (far ? -4 : 0)];
    let elbow, hand;
    if (row) {
      hand = [grip[0] + (far ? 9 : -2), grip[1] - (far ? 5 : 0)];
      elbow = joint(s, hand, 62, 70, 1);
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
    let y = skin ? 562 : 0;
    segment(g, 'arms', [20, 166 + y, 570, 340], [162, 308 + y], [498, 365 + y], s, elbow, skin ? 1.18 : 1, far);
    segment(
      g,
      'arms',
      [615, 156 + y, 623, 345],
      [708, 344 + y],
      [1131, 343 + y],
      elbow,
      hand,
      skin ? 1.28 : 1.15,
      far,
    );
    return;
  }
  if (l === 'torso' || l === 'chestpiece') {
    const kind = l === 'torso' ? skin : kit,
      x = (kind % 2) * 575,
      y = kind >= 2 ? 605 : 0;
    tile(g, 'upright', [x + 159, y, 322, 601], [x + 321, y + 559], hip, 0.307 * (skin ? 1.1 : 0.94), 0.304, turn);
    return;
  }
  if (l === 'headgear') {
    let pos = kit === 2 ? [1018, 761] : [1034, 1052];
    tile(
      g,
      'upper',
      [880, footRow[kit], 284, kit == 2 ? 289 : 309],
      pos,
      [head[0] - 3, head[1] - 3],
      0.409,
      0.403,
      turn - 0.02,
    );
    return;
  }
  if (l === 'belt') {
    tile(g, 'extras', [638, 785, 604, 307], [921, 943], [hip[0], hip[1] - 6], 0.104, 0.099, turn);
    return;
  }
  if (l === 'linen') {
    tile(g, 'extras', [20, 708, 520, 500], [280, 778], [hip[0], hip[1] - 10], 0.152, 0.143, turn);
    return;
  }
  const t = phase;
  let ankle, angle;
  if (row) {
    ankle = [475 + 15 * (1 - p) + side * 4, 353];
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
    ankle = [288 + side * 26, (win ? 72 : 0) + 382];
    angle = 0;
  }
  const h = [hip[0] + side * 3, hip[1]],
    knee = joint(h, ankle, row ? 82 : 81, row ? 84 : 82);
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
      far,
    );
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
      far,
    );
  }
  if (l.endsWith('foot') || l.endsWith('shoe')) {
    const pivot = [[957, 191], [], [964, 824], [960, 1136]][foot];
    tile(g, 'parts', [860, footRow[foot] + 85, 321, 220], pivot, ankle, 0.278, 0.252, angle, far);
  }
}

const phases = [0, 0.073333, 0.146667, 0.22, 0.273333, 0.326667, 0.38, 0.453333, 0.526667, 0.6, 0.733333, 0.866667];
const modes = Object.fromEntries(Object.entries(kinds).map(([key, [name, count]]) => [name, { key, count }]));
module.exports = { frame, modes, phases };
