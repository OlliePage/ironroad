// The band closes around the trunk, the side panel rides over the near
// quadriceps, and the short loose end trails behind the hip. Draw the
// folds at each knee angle so the shaded seam stays continuous.
const { Path2D, createCanvas } = require('@napi-rs/canvas');
const { sin, cos, atan2, max, min, PI } = Math;
const ink = '#2d190f',
  shade = '#603a24',
  cream = '#ffebc5';
const flax = ['#51321f', '#a57751', '#f0cea1', '#fff0d2', '#e8c191', '#ac7b51', '#674125'];

function linen(g, hip, knee, mode, f, stage, turn) {
  const ride = mode === 'Ride',
    seated = mode.startsWith('Sit') || mode === 'Row';
  const run = mode === 'Run',
    walk = mode === 'Walk';
  const t = 2 * PI * f;
  const angle = atan2(knee[1] - hip[1], knee[0] - hip[0]) - turn;
  const lift = max(0, min(1, 1 - sin(angle)));
  const reach = cos(angle);
  // Only the free end can blow back. The saddle limits its downward travel.
  const air = ride ? 4 : run ? 10 : walk ? 3 : 0;
  const trail = air * (1 + 0.55 * sin(2 * t - 1.3) + 0.35 * cos(t - 0.45));
  const size = ride ? 1.55 : 1;
  const waist = ride ? -35 : -20;
  const pitch = (ride ? 0.25 : 0.07) - 0.038 * lift;
  const tension = lift * (ride ? 8 : 12);
  const front = 19 + 10 * reach + tension * 0.32;
  const drop = (ride || seated ? 19 : 36) - tension * 1.55;
  const hem = (ride ? 17 : seated ? 20 : 35) - trail * 0.55 + 2 * reach;
  const rear = -26 - trail * 0.8;
  g.save();
  g.translate(...hip);
  g.rotate(turn);
  g.scale(ride ? size * (0.92 + 0.074 * stage) : seated ? 1 : 1.08, size);
  g.lineJoin = 'round';
  g.lineCap = 'round';
  function paint(d, colour, line = ink, width = 1.3) {
    const p = new Path2D(d);
    if (colour) {
      g.fillStyle = colour;
      g.fill(p);
    }
    if (line) {
      g.strokeStyle = line;
      g.lineWidth = width;
      g.stroke(p);
    }
    return p;
  }
  function ramp(x0, y0, x1, y1, colours = flax) {
    const grad = g.createLinearGradient(x0, y0, x1, y1);
    colours.forEach((colour, i) => grad.addColorStop(i / (colours.length - 1), colour));
    return grad;
  }
  const rearY = waist - 23 * pitch + 7;
  const knot = waist + 10;
  const face = waist + 23 * pitch + 6;
  const tuck = ride ? 24 : 27;
  const toe = 1 + reach * 11;
  const end = drop - 5;
  // A lower return around the leg sits in the shadow of the front panel.
  const panel =
    'M-23 ' +
    rearY +
    ' Q-30 -4 ' +
    rear +
    ' ' +
    hem +
    ' Q' +
    (rear + 5) +
    ' ' +
    (hem + 5) +
    ' ' +
    (rear + 13) +
    ' ' +
    (hem + 3) +
    ' Q-5 ' +
    (drop + 5) +
    ' ' +
    toe +
    ' ' +
    drop +
    ' Q' +
    (front - 5) +
    ' ' +
    (end - 3) +
    ' ' +
    front +
    ' ' +
    (end - 6) +
    ' Q' +
    (front - 3) +
    ' ' +
    (face + 2) +
    ' ' +
    tuck +
    ' ' +
    face +
    ' Z';
  g.save();
  g.translate(0, 2.1);
  paint(panel, '#31150aa6', null);
  g.restore();
  const base = paint(panel, ramp(-30, 5, 24, -4));
  g.save();
  g.clip(base);
  // Curved, radiating creases. Each ridge broadens as the cloth
  // unfolds and catches the light, then flattens on the rising thigh.
  for (let j = 0; j < 6; j++) {
    const u = j / 5;
    const x = rear + (front - rear) * u + (j === 0 ? -6 : 0);
    const y = hem * (1 - u) + drop * u + 8;
    const ax = -7 + j * 5.2;
    const mid = (ax + x) / 2 - 7 + u * (9 + tension);
    const ridge = 'M' + ax + ' ' + (knot - 6) + ' Q' + mid + ' ' + (knot + 20 - tension) + ' ' + x + ' ' + y;
    const spread = (front - rear) / 5;
    const band =
      ridge +
      ' l' +
      spread +
      ' 0 Q' +
      (mid + spread * 0.74) +
      ' ' +
      (knot + 21 - tension) +
      ' ' +
      (ax + 3) +
      ' ' +
      (knot - 6) +
      'Z';
    paint(
      band,
      ramp(mid - 2, 0, mid + spread, (ax - x) * 0.21, ['#73472b99', '#e5bd91aa', '#fff1cbaf', '#89523982']),
      null,
    );
    paint(ridge, null, '#45241480', 2.4);
    paint(ridge, null, shade, 0.72);
    g.save();
    g.translate(1.8, 0);
    paint(ridge, null, '#fff6de90', 1.35);
    g.restore();
  }
  const seam =
    'M' + (toe - 13) + ' ' + (drop + 1) + ' Q' + (front - 6) + ' ' + (end - 4) + ' ' + front + ' ' + (end - 8);
  paint(seam, null, '#6e442d95', 1.2);
  g.setLineDash([1.4, 1]);
  paint(seam, null, '#ffedc6', 0.66);
  g.setLineDash([]);
  g.restore();
  // Bias-cut outer fold. The corner slides over the return as the knee rises.
  const corner = rear + 9 + reach * 8;
  const fold =
    'M-23 ' +
    rearY +
    ' L18 ' +
    knot +
    ' Q' +
    (3 + tension) +
    ' ' +
    (drop - 9) +
    ' ' +
    corner +
    ' ' +
    (hem + 5) +
    ' L' +
    (corner - 4) +
    ' ' +
    (hem + 2) +
    ' L' +
    rear +
    ' ' +
    (hem + 1) +
    ' Q-29 -6 -23 ' +
    rearY +
    'Z';
  paint(fold, ramp(-31, -7, 5, 14), shade, 0.95);
  g.save();
  g.clip(new Path2D(fold));
  for (let j = 0; j < 4; j++) {
    const x = rear + 3 + j * 6;
    const y = hem - 24 + j * 9;
    const d =
      'M' +
      (j * 6 - 6) +
      ' ' +
      (knot - 4) +
      ' Q' +
      (-12 + j * 7 + lift * 8) +
      ' ' +
      (y - 12) +
      ' ' +
      x +
      ' ' +
      y +
      ' l-13 4';
    paint(d, null, '#57311b75', 3.2);
    paint(d, null, '#57311ba0', 1.1);
    g.save();
    g.translate(0, 2);
    paint(d, null, '#fff6daaa', 1.65);
    g.restore();
  }
  g.restore();
  // Overlapping binding and knot, above the panel so no moving seam
  // breaks the silhouette at the waist.
  g.save();
  g.translate(ride ? -1 : 2, waist);
  g.scale(ride ? 1.035 : 1.08, 1);
  g.rotate(pitch);
  paint('M-25 -4 Q-5 -1 21 -5 Q26 -4 25 2 L25 10 Q5 16 -25 9 Q-28 3 -25 -4Z', ramp(-27, 0, 26, 1), ink, 1.45);
  paint('M-25 0 Q-5 5 24 -3 M-25 6 Q-10 10 24 2', null, '#80512f', 1.3);
  paint('M-23 -2 Q-5 2 17 -3 M-24 3 Q-11 7 21 0', null, cream, 1.1);
  // Turn the loose tail back through the knot, over the gathered folds.
  paint('M12 6 Q17 3 24 3 L25 9 Q21 14 13 12Z', ramp(13, 4, 22, 13), shade, 1);
  g.save();
  g.translate(15, 7);
  g.rotate(0.32 * lift + 0.023 * trail);
  g.translate(-15, -7);
  paint('M13 6 Q9 16 0 22 L5 23 L5 26 Q15 20 18 8Z', ramp(6, 13, 14, 18), shade, 0.93);
  g.restore();
  paint('M11 6 Q15 1 19 3 L17 11 Q14 12 12 10Z', ramp(11, 3, 18, 6), shade, 0.96);
  paint('M13 6 L16 4 M15 10 L16 7 M18 7 L22 6', null, cream, 0.93);
  g.restore();
  // Follow the surface with a fixed fine weave. Clip it within the wrap
  // to avoid changing the outline, including the seam over the saddle.
  g.globalCompositeOperation = 'source-atop';
  g.fillStyle = g.createPattern(weave(), 'repeat');
  g.fillRect(-58, -50, 110, 104);
  g.restore();
}

let cloth;
function weave() {
  if (cloth) return cloth;
  cloth = createCanvas(64, 64);
  const ctx = cloth.getContext('2d');
  const pixels = ctx.createImageData(64, 64);
  for (let y = 0; y < 64; y++) {
    for (let x = 0; x < 64; x++) {
      const at = 4 * (y * 64 + x);
      const s = sin(x * 53.1 + y * 138.9) * 2759;
      const tone = 0.46 * sin(PI * (x * 0.5 + y * 0.125)) + s - Math.floor(s) - 0.5;
      pixels.data.set(tone < 0 ? [78, 39, 18, -tone * 76] : [255, 239, 210, tone * 108], at);
    }
  }
  ctx.putImageData(pixels, 0, 0);
  return cloth;
}
module.exports = { linen };
