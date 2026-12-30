// A single skin over the two bones. Coordinates are in the 864 × 456 drawing,
// facing right. The boat renderer mirrors the completed layer. The two surfaces
// meet before shading so there is no contour drawn through the elbow.
const { createCanvas } = require('@napi-rs/canvas');
const { tile, sprites } = require('./rig.cjs');
const { min, max, hypot, sqrt, exp, round, floor } = Math;
const clamp = (t) => max(0, min(1, t));
const bell = (x) => exp(-x * x);
function blend(a, b, width) {
  const h = max(0, width - Math.abs(a - b));
  return max(a, b) + (h * h) / (4 * width);
}
function bone(a, b) {
  const len = hypot(b[0] - a[0], b[1] - a[1]);
  return { x: a[0], y: a[1], u: (b[0] - a[0]) / len, v: (b[1] - a[1]) / len, len };
}
function surface(b, x, y, strong, upper) {
  const along = (x - b.x) * b.u + (y - b.y) * b.v;
  const side = (y - b.y) * b.u - (x - b.x) * b.v;
  const t = clamp(along / b.len);
  const end = along - t * b.len;
  const size = strong ? 1 : 0;
  // The upper arm tapers at the elbow. The widest part of the lower
  // arm is below the joint, followed by the long taper into the cuff.
  const r = upper
    ? 9.3 + 9.2 * bell(t / 0.33) + (4.8 + 2.9 * size) * bell((t - 0.55) / 0.245) + size * 1.4 * (1 - t)
    : 9.3 - 3.3 * t + (3.9 + 1.8 * size) * bell((t - 0.32) / 0.23);
  const square = r * r - side * side - end * end;
  if (square <= 0) return square / (2 * r);
  const z = sqrt(square);
  const fibre = upper
    ? 1.8 * bell((t - 0.46) / 0.26) * bell((side + 4) / 7) -
      1.3 * bell((side - 3 + 5 * t) / 2.7) * bell((t - 0.53) / 0.35)
    : 1.1 * bell((t - 0.35) / 0.32) * bell((side + 3) / 4) -
      0.9 * bell((side - 5 + 8 * t) / 2) * bell((t - 0.4) / 0.37);
  return z + (fibre * z) / r;
}
// Sample the painted muscle fibres inside the atlas, never its perimeter.
// Texture coordinates run along a bone and across its local thickness.
const atlas = new WeakMap();
function paint(strong) {
  if (!atlas.has(sprites.arms)) {
    const raw = sprites.arms.getContext('2d').getImageData(0, 0, 1254, 1254).data;
    const spans = [0, 562].map((offset) =>
      Array.from({ length: 1000 }, (_, x) => {
        let top = offset + 168,
          base = offset + 493;
        while (top < base && !raw[(top * 1254 + x) * 4 + 3]) top++;
        while (base > top && !raw[(base * 1254 + x) * 4 + 3]) base--;
        return [top, base];
      }),
    );
    atlas.set(sprites.arms, { raw, spans });
  }
  const { raw, spans } = atlas.get(sprites.arms);
  return (bone, x, y, upper) => {
    const t = ((x - bone.x) * bone.u + (y - bone.y) * bone.v) / bone.len;
    const d = (y - bone.y) * bone.u - (x - bone.x) * bone.v;
    const u = round(upper ? 162 + 336 * t : 708 + 423 * t);
    if (upper ? u < 81 || u > 495 : u < 721 || u > 998) return 0;
    const [top, base] = spans[strong ? 1 : 0][u];
    const width = upper ? 18 - 7 * t + (strong ? 2 : 0) : 11 - 3 * t + (strong ? 1 : 0);
    const v = round(top + (base - top) * (0.5 + (0.39 * d) / width));
    if (v < top + 10 || v > base - 10) return 0;
    const shade = raw[(v * 1254 + u) * 4 + 1];
    const weight = upper
      ? min(clamp((u - 81) / 43), clamp((495 - u) / 53))
      : min(clamp((u - 721) / 46), clamp((998 - u) / 36));
    return weight * (shade - 123);
  };
}
const ramp = [
  [60, 26, 15],
  [120, 58, 30],
  [176, 91, 44],
  [210, 126, 71],
  [237, 158, 96],
  [255, 198, 137],
  [255, 222, 170],
];
function rowingArm(g, shoulder, elbow, hand, strong, far) {
  const upper = bone(shoulder, elbow),
    lower = bone(elbow, hand);
  const texture = paint(strong);
  const margin = 25;
  const x0 = floor(min(shoulder[0], elbow[0], hand[0])) - margin;
  const y0 = floor(min(shoulder[1], elbow[1], hand[1])) - margin;
  const w = Math.ceil(max(shoulder[0], elbow[0], hand[0]) - x0) + margin;
  const h = Math.ceil(max(shoulder[1], elbow[1], hand[1]) - y0) + margin;
  const canvas = createCanvas(w, h),
    ctx = canvas.getContext('2d');
  const im = ctx.createImageData(w, h),
    pixels = im.data,
    depth = new Float32Array(w * h);
  for (let j = 0; j < h; j++)
    for (let i = 0; i < w; i++) {
      const x = x0 + i + 0.5,
        y = y0 + j + 0.5;
      const a = surface(upper, x, y, strong, true),
        b = surface(lower, x, y, strong, false);
      const d = hypot(x - elbow[0], y - elbow[1]);
      depth[j * w + i] = blend(a, b, 8 * bell(d / 23) + 0.001);
    }
  for (let j = 1; j < h - 1; j++)
    for (let i = 1; i < w - 1; i++) {
      const k = j * w + i,
        z = depth[k];
      if (z <= -1.3) continue;
      // Broaden the transition on the inside of a bent arm. A one-pixel
      // normal there makes the two skin surfaces read as a cut.
      const dx = (depth[k + 2] - depth[k - 2]) / 4,
        dy = (depth[k + 2 * w] - depth[k - 2 * w]) / 4;
      const light = (0.45 - 0.34 * dx + 0.76 * dy) / hypot(1, dx, dy);
      const x = x0 + i + 0.5,
        y = y0 + j + 0.5;
      const delta = surface(upper, x, y, strong, true) - surface(lower, x, y, strong, false);
      const mix = clamp(0.5 + delta / 10);
      const fibre = mix * texture(upper, x, y, true) + (1 - mix) * texture(lower, x, y, false);
      const value = clamp(0.255 + 0.41 * light + 0.11 * clamp(z / 15) + fibre * 0.003) * (ramp.length - 1.01);
      const p = floor(value),
        frac = value - p;
      const inside = clamp((z + 0.15) / 3.8);
      for (let c = 0; c < 3; c++) {
        const tone = ramp[p][c] + (ramp[p + 1][c] - ramp[p][c]) * frac;
        pixels[4 * k + c] = round((ramp[0][c] * (1 - inside) + tone * inside) * (far ? 0.78 : 1));
      }
      pixels[4 * k + 3] = round(255 * clamp(z + 1.3));
    }
  ctx.putImageData(im, 0, 0);
  g.drawImage(canvas, x0, y0);
  // The cuff hides the end of the wrist. All glove variants rotate about
  // this same point, which is also the end of the oar handle.
  tile(g, 'arms', [998, 245, 233, 204], [1131, 343], hand, 0.151, 0.151, Math.atan2(lower.v, lower.u), far);
}
module.exports = { rowingArm };
