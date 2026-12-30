// Original rest equipment. The sleeve axis and plate dimensions follow
// RestRoadLayout. Each plate can be stacked or mirrored independently.
const { createCanvas } = require('@napi-rs/canvas');
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');

const assets = path.resolve(__dirname, '../../../app/sources/iOS/TrainAssets.xcassets');
const scale = 6;
const check = process.argv.includes('--check');
const ink = '#221b1b';
const steel = ['#403738', '#aaa7a1', '#ffefd2', '#9a999a', '#46454d', '#28252a', '#55443c'];
const bronze = ['#4a2618', '#e3a050', '#ffe4aa', '#c98942', '#82502a', '#4a2918', '#b16b2d'];
const leather = ['#3a2018', '#bf713d', '#d89353', '#945130', '#673320', '#40221a', '#673825'];
const iron = ['#2a2321', '#77706b', '#b7afa1', '#514f50', '#333339', '#201e21', '#3f3734'];
const plates = [
  // Asset suffix, phone and tablet dimensions, enamel colour.
  ['20', [6, 31], [7, 36], '#386ba9'],
  ['10', [5, 23], [6, 28], '#428852'],
  ['5', [4, 17], [5, 20], '#d8c7a5'],
  ['25', [3, 13], [4, 15], '#b93d30'],
  ['125', [3, 10], [3, 12], '#7a716a'],
];

function ramp(c, x0, y0, x1, y1, colours) {
  const g = c.createLinearGradient(x0, y0, x1, y1);
  colours.forEach((colour, i) => g.addColorStop(i / (colours.length - 1), colour));
  return g;
}

function oval(c, x, y, rx, ry, fill, stroke, width = 0.35) {
  c.beginPath();
  c.ellipse(x, y, rx, ry, 0, 0, Math.PI * 2);
  c.fillStyle = fill;
  c.fill();
  if (stroke) {
    c.strokeStyle = stroke;
    c.lineWidth = width;
    c.stroke();
  }
}

function line(c, x, y, toX, toY, colour, width) {
  c.beginPath();
  c.moveTo(x, y);
  c.lineTo(toX, toY);
  c.strokeStyle = colour;
  c.lineWidth = width;
  c.stroke();
}

// The ground contact is darkest just below the iron, then fades outwards.
function shade(c, x, y, rx, ry, opacity) {
  c.save();
  c.translate(x, y);
  c.scale(rx, ry);
  const fade = c.createRadialGradient(0, 0, 0, 0, 0, 1);
  fade.addColorStop(0, 'rgba(24,13,5,' + opacity + ')');
  fade.addColorStop(0.52, 'rgba(33,16,8,' + opacity * 0.63 + ')');
  fade.addColorStop(1, 'rgba(33,16,8,0)');
  oval(c, 0, 0, 1, 1, fade);
  c.restore();
}

function shaft(c, x, y, width, height, palette, grip = false) {
  const top = y - height / 2;
  c.save();
  c.beginPath();
  c.roundRect(x, top, width, height, Math.min(0.42, width / 3));
  c.fillStyle = ramp(c, x, top, x, top + height, palette);
  c.fill();
  c.strokeStyle = ink;
  c.lineWidth = 0.28;
  c.stroke();
  c.clip();
  if (grip) {
    const wrap = palette === leather;
    for (let a = x - 2; a < x + width + 2; a += wrap ? 2.25 : 0.83) {
      line(c, a, top, a + 1.8, top + height, '#25150eae', wrap ? 0.29 : 0.12);
      line(c, a + 0.24, top, a + 2.04, top + height, '#ffe7b668', 0.14);
      if (!wrap) line(c, a + 1.8, top, a, top + height, '#221b1b8a', 0.13);
    }
  }
  c.restore();
}

function bar(c, w, h, wide) {
  const y = wide ? 18.5 : 15.5;
  const end = wide ? 33 : 28;
  // The piece is centred on the same mirror line as the loaded plates.
  const half = (w - 1) / 2;
  shade(c, half, h - 4.5, half, 4.5, 0.55);
  shaft(c, 2, y, 2 * half - 4, 2.55, steel);
  shaft(c, half - 5, y, 10, 2.55, steel, true);
  for (const mirrored of [false, true]) {
    c.save();
    if (mirrored) { c.translate(2 * half, 0); c.scale(-1, 1); }
    shade(c, end - 4, h - 5.1, 13, 2.1, 0.68);
    shaft(c, 1, y, end - 1, 3.35, steel);
    shaft(c, 0.4, y, 1.3, 3.85, iron);
    shaft(c, 1.7, y, 0.78, 3.4, bronze);
    for (let x = 3; x < end; x += 1.4) line(c, x, y - 1.22, x, y + 1.22, '#2319166c', 0.14);
    shaft(c, end, y, 1.4, 5.35, bronze);
    shaft(c, end + 1.4, y, 1, 3.86, iron);
    shaft(c, end + 9, y, 18, 2.7, steel, true);
    shaft(c, end + 9, y, 0.9, 2.77, bronze);
    shaft(c, end + 26, y, 0.9, 2.77, bronze);
    c.restore();
  }
}

// A chamfered edge, two narrow lips and a recessed painted stripe. Keep
// the familiar weight colours readable even when the bar is loaded tightly.
function plate(c, width, height, enamel) {
  c.save();
  c.scale(width / 6, height / 31);
  c.beginPath();
  c.roundRect(0.22, 0.2, 5.56, 30.6, 1.35);
  c.fillStyle = ramp(c, 0, 0, 0, 31, ['#f1c589', '#898589', '#4d4846', '#343239', '#19191c', '#392b21']);
  c.fill();
  c.strokeStyle = ink;
  c.lineWidth = 0.35;
  c.stroke();
  c.clip();
  c.fillStyle = ramp(c, 0, 0, 6, 0, ['#16111cc0', '#f6e2bd8f', '#282131b3', '#100d11', '#d2bda662', '#130c09c2']);
  c.fillRect(0, 0, 6, 31);
  c.fillStyle = ramp(c, 0, 0, 0, 28, ['#f1cca0', enamel, enamel, '#171517']);
  c.fillRect(1.68, 0.2, 2.7, 30.6);
  c.fillStyle = ramp(c, 1.68, 0, 4.38, 0, ['#21150ec4', '#e4dac622', '#30262529', '#110e11ab']);
  c.fillRect(1.68, 0.2, 2.7, 30.6);
  for (let i = 1; i < 94; i++) {
    const left = 0.45 + (i * 77.34) % 4.5;
    const top = 0.7 + (i * i * 0.371) % 29.25;
    line(c, left, top, left + 0.16 + i % 5 * 0.11, top - 0.16, i % 2 ? '#ffeecc40' : '#41281560', 0.16);
  }
  line(c, 0.64, 2.5, 0.64, 9.2, '#fde7bd93', 0.23);
  line(c, 1.72, 0.96, 3.76, 0.96, '#ffe6aaac', 0.36);
  line(c, 1.85, 4.8, 3.25, 4.32, '#fff7d08f', 0.22);
  line(c, 3.33, 17.3, 4.47, 16.69, '#2722228c', 0.27);
  line(c, 3.3, 17.6, 4.39, 17.02, '#f1c89c6e', 0.2);
  c.restore();
}

// A slight turn shows the outer forged face on one end and the inner
// bearing on the other. The near weight sits lower than its partner.
function dumbbell(c, x, y, turn) {
  c.save();
  c.translate(x, y);
  shade(c, 0, 10.85, 25, 3.3, 0.58);
  for (const side of [-1, 1]) shade(c, side * 16, 10.5 + side * 16 * turn, 8.3, 1.8, 0.86);
  c.rotate(turn);
  // Keep wear fixed from one light to the next.
  let seed = turn < 0 ? 811 : 1669;
  const random = () => ((seed = (seed * 16807) % 2147483647) / 2147483647);
  for (const side of [-1, 1]) {
    const rim = side * 16;
    shaft(c, rim - 5.45, 0, 10.9, 20, iron);
    shaft(c, rim - 2, 0, 4, 20.6, iron);
    shaft(c, rim - 1.2, 0, 0.86, 20.7, bronze);
    for (let i = 0; i < 140; i++) {
      const left = rim + 9.7 * (random() - 0.5), top = 18.2 * (random() - 0.5);
      const mark = random() < 0.5 ? '#35241266' : '#fbd9a837';
      line(c, left, top, left + random() * 0.6, top - random() * 0.42, mark, 0.12 + random() * 0.15);
    }
    const face = rim + Math.sign(turn) * 5.3;
    oval(c, face, 0, 2.78, 9.94, ramp(c, face - 1, -10, face + 2, 9, steel), ink);
    oval(c, face, 0, 2.39, 8.94, ramp(c, face - 2, -9, face + 1, 9, ['#2c2321', '#555355', '#211f24']), ink);
    oval(c, face, 0, 1.18, 4.2, ramp(c, face, -4, face, 4, bronze), ink);
    oval(c, face, 0, 0.75, 2.91, ramp(c, face, -3, face, 3, steel), ink);
    for (const dy of [-6.4, 6.4]) oval(c, face, dy, 0.33, 0.76, '#a68b67', ink, 0.16);
    line(c, rim - 1.79, -6.87, rim + 1.48, -7.05, '#ffebc191', 0.29);
    line(c, rim + 1.98, 0.54, rim + 4.36, -0.42, '#e7cfab7b', 0.26);
  }
  shaft(c, -10.8, 0, 21.6, 3.4, steel);
  shaft(c, -7.62, 0, 15.24, 3.5, leather, true);
  for (const side of [-1, 1]) {
    shaft(c, side * 10.1 - 1.22, 0, 2.44, 6.7, bronze);
    shaft(c, side * 7.65 - 0.45, 0, 0.9, 3.87, bronze);
  }
  c.restore();
}

function pair(c, width, height) {
  c.scale(width / 115, height / 37);
  dumbbell(c, 25.4, 11.9, -0.069);
  dumbbell(c, 89.6, 22.5, 0.078);
}

function render(name, [w, h], draw) {
  const width = w * scale, height = h * scale;
  const day = createCanvas(width, height);
  const brush = day.getContext('2d');
  brush.scale(scale, scale);
  draw(brush, w, h);
  const pixels = brush.getImageData(0, 0, width, height).data;
  const sheet = createCanvas(width, height * 9);
  const ctx = sheet.getContext('2d');
  // Same per-channel night attenuation as OwnBodyArt, constant alpha.
  for (let light = 0; light < 9; light++) {
    const gains = [0.278, 0.336, 0.497].map(v => v + (1 - v) * light / 8);
    const frame = ctx.createImageData(width, height);
    for (let i = 0; i < pixels.length; i += 4) {
      for (let k = 0; k < 3; k++) frame.data[i + k] = Math.round(pixels[i + k] * gains[k]);
      frame.data[i + 3] = pixels[i + 3];
    }
    ctx.putImageData(frame, 0, height * light);
  }
  const folder = path.join(assets, name + '.imageset');
  const [entry] = JSON.parse(fs.readFileSync(path.join(folder, 'Contents.json'))).images;
  assert.equal(entry.filename, name + '.png');
  const file = path.join(folder, entry.filename);
  const bytes = sheet.toBuffer('image/png');
  if (check) assert(bytes.equals(fs.readFileSync(file)), 'Stale artwork for ' + name);
  else fs.writeFileSync(file, bytes);
}

for (const wide of [false, true]) {
  const prefix = wide ? 'RestRoadWide' : 'RestRoadTall';
  render(prefix + 'Barbell', wide ? [167, 39] : [155, 36], (c, w, h) => bar(c, w, h, wide));
  render(prefix + 'Dumbbells', wide ? [126, 40] : [115, 37], pair);
  for (const [name, phone, tablet, enamel] of plates) {
    render(prefix + 'Plate' + name, wide ? tablet : phone, (c, w, h) => plate(c, w, h, enamel));
  }
}
console.log('14 rest equipment strips at 6×, nine lights each, ' + (check ? 'verified.' : 'written.'));
