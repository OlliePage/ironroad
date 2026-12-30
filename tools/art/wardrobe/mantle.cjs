// Offline cloth pass. The painted folds, emblems and edging are texture
// coordinates on one sheet. Pin the brooch, propagate the shoulder pulse
// towards the hem, then integrate the length of each strip of cloth in 3D.
// Sample by phase so rendering a single corrected frame needs no warm-up.
const { createCanvas } = require('@napi-rs/canvas');
const { PI, sin, cos, sqrt, min, max } = Math;
const tau = 2 * PI;
const width = 828,
  height = 646,
  pinX = 767,
  pinY = 121;
const profiles = {
  // Free edge travel (atlas px), wind lift, waves along the train, shoulder bounce.
  Ride: [134, 49, 1.1, 9],
  Run: [126, 18, 0.93, 48],
  Walk: [68, 4, 0.75, 22],
  Row: [88, 27, 0.86, 0],
};
const weight = {
  cape_of_the_iron_bar: 1.35,
  belted_plaid: 1.26,
  cape_of_the_still_hour: 1.08,
  cape_of_the_long_road: 1,
  chalked_cape: 0.84,
  tattered_cape: 0.91,
};

function cloth(mode, phase, mass, sx, sy) {
  const [travel, lift, waves, bounce] = profiles[mode];
  const t = phase * tau;
  const row = mode === 'Row';
  // A rowing drive takes 43% of a cycle, with a longer and softer recovery.
  const drive = row ? 0.5 - 0.5 * cos(PI * (phase < 0.43 ? phase / 0.43 : (1 - phase) / 0.57)) : 0;
  const swish = row ? 0.61 + 0.46 * drive : 1;
  const rows = [];
  const across = 44,
    down = 35;
  for (let j = 0; j <= down; j++) {
    const v = (height * j) / down;
    const band = (v - pinY) / height;
    const points = [];
    let lastX = pinX,
      lastZ = 0,
      lastY = v;
    for (let i = 0; i <= across; i++) {
      // Texture samples ordered away from the fastener.
      const u = i === 0 ? width : pinX * (1 - (i - 1) / (across - 1));
      const reach = max(0, (pinX - u - 34) / (pinX - 34));
      const slack = reach * reach * (2 - reach);
      const lag = reach * tau * waves * sqrt(mass);
      const pulse = t - lag + 1.14 * band;
      const eddy = 2 * t - 1.57 * lag - 4.3 * band;
      const breeze = ((travel * swish) / mass) * slack;
      // Separate rising and trailing folds, with wind loading the upper edge
      // more than the weighted selvage. The loose edge follows the torso late.
      const ripple = breeze * (0.88 * sin(pulse) + 0.22 * sin(eddy));
      const gravity = (mass - 1) * 55 - lift * (1.19 - 0.47 * band) - 65 * drive;
      const y = v + ripple + gravity * slack + bounce * reach * (cos(2 * t) - 0.68 * cos(2 * t - 0.53 * lag));
      const z = breeze * (0.42 * cos(pulse) + 0.35 * sin(eddy + 6 * band));
      // Foreshortening under bending. Keep each strip's rest length in
      // physical units, including the non-square scale of the atlas.
      const length = pinX / (across - 1);
      const dz = ((z - lastZ) * sy) / sx,
        dy = ((y - lastY) * sy) / sx;
      const dx = sqrt(max(length * length * 0.58, length * length - dy * dy - dz * dz));
      const x = i < 2 ? u : lastX - dx;
      const light = 1 + (0.28 * dz) / length + (0.11 * dy) / length + 0.055 * slack * cos(eddy);
      points.push({ x, y, u, v, light });
      lastX = x;
      lastY = y;
      lastZ = z;
    }
    rows.push(points);
  }
  return rows;
}

// Rasterise adjacent triangles onto a single surface. Independent canvas clip
// paths would leave antialiased seams between the strips at Watch scale.
const margin = 232;
function triangle(dst, src, a, b, c) {
  const ux = b.x - a.x,
    uy = b.y - a.y;
  const vx = c.x - a.x,
    vy = c.y - a.y;
  const area = ux * vy - uy * vx;
  if (area === 0) return;
  const x0 = max(0, Math.floor(min(a.x, b.x, c.x)));
  const x1 = min(width, Math.ceil(max(a.x, b.x, c.x)));
  const y0 = max(-margin, Math.floor(min(a.y, b.y, c.y)));
  const y1 = min(height + margin, Math.ceil(max(a.y, b.y, c.y)));
  for (let y = y0; y < y1; y++) {
    for (let x = x0; x < x1; x++) {
      const px = x + 0.5 - a.x,
        py = y + 0.5 - a.y;
      const s = (px * vy - py * vx) / area,
        t = (py * ux - px * uy) / area;
      if (s < -1e-7 || t < -1e-7 || s + t > 1.0000001) continue;
      const r = 1 - s - t;
      const u = Math.floor(a.u * r + b.u * s + c.u * t);
      const v = Math.floor(a.v * r + b.v * s + c.v * t);
      const from = 4 * (width * v + u);
      if (!src[from + 3]) continue;
      const to = 4 * (width * (y + margin) + x);
      const value = a.light * r + b.light * s + c.light * t;
      dst[to] = src[from] * value;
      dst[to + 1] = src[from + 1] * value;
      dst[to + 2] = src[from + 2] * value;
      dst[to + 3] = src[from + 3];
    }
  }
}

function mantle(g, atlasCanvas, anchor, sx, sy, angle, mode, f, itemID) {
  g.save();
  g.translate(...anchor);
  // Gravity pulls the pleats down from the shoulder. Turning the whole
  // sheet about the clasp would swing its inner edge across the chest.
  if (angle < 0) g.transform(cos(angle), sin(angle), -0.42 * sin(angle), 0.94, 0, 0);
  else g.rotate(angle);
  g.scale(sx, sy);
  g.translate(-pinX, -pinY);
  if (profiles[mode]) {
    const points = cloth(mode, f, weight[itemID] || 1, sx, sy);
    const src = atlasCanvas.getContext('2d').getImageData(0, 0, width, height).data;
    const target = createCanvas(width, height + margin * 2);
    const ctx = target.getContext('2d');
    const frame = ctx.createImageData(target.width, target.height);
    for (let j = 1; j < points.length; j++) {
      const upper = points[j - 1],
        lower = points[j];
      for (let i = 1; i < upper.length; i++) {
        triangle(frame.data, src, upper[i - 1], upper[i], lower[i]);
        triangle(frame.data, src, upper[i - 1], lower[i], lower[i - 1]);
      }
    }
    ctx.putImageData(frame, 0, 0);
    g.drawImage(target, 0, -margin);
  } else {
    g.drawImage(atlasCanvas, 0, 0, width, height, 0, 0, width, height);
  }
  g.restore();
}

module.exports = { mantle };
