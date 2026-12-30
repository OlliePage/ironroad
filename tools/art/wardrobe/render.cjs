// Stateless batch worker for wardrobe.py. One invocation owns one set of paintings.
// Source art never goes into the app. Only the finished strips are packaged.
const { createCanvas, loadImage } = require('@napi-rs/canvas');
const fs = require('node:fs'),
  path = require('node:path');
const { setup, sprites, ride } = require('./rig.cjs');
const { lightSkin } = require('./skin-light.cjs');
const { frame, modes, phases } = require('./poses.cjs');
const assert = require('node:assert/strict');
const read = JSON.parse(fs.readFileSync(0, 'utf8'));

async function png(file, w, h) {
  const bytes = fs.readFileSync(file);
  assert(
    bytes.subarray(0, 8).equals(Buffer.from('89504e470d0a1a0a', 'hex')) &&
      bytes.readUInt32BE(16) === w &&
      bytes.readUInt32BE(20) === h,
    file + ' needs a ' + w + ' × ' + h + ' PNG',
  );
  return loadImage(bytes);
}

// Replacing a piece keeps both of its original attachment points, even when
// it is used for the opposite side of the body or faces aft in the boat.
async function dress(parts, inputs, guide) {
  for (const [name, [atlas, x, y, w, h]] of Object.entries(parts)) {
    const source = sprites[atlas],
      file = path.join(inputs, name + '.png');
    assert(x >= 0 && y >= 0 && x + w <= source.width && y + h <= source.height, name + ' is outside ' + atlas);
    const piece = createCanvas(w, h),
      ctx = piece.getContext('2d');
    if (guide) {
      ctx.drawImage(source, -x, -y);
      fs.writeFileSync(file, piece.toBuffer('image/png'), { flag: 'wx' });
    } else {
      ctx.drawImage(await png(file, w, h), 0, 0);
      const px = ctx.getImageData(0, 0, w, h);
      let solid = 0;
      for (let i = 3; i < px.data.length; i += 4) {
        px.data[i] = px.data[i] >= 128 ? 255 : 0;
        if (px.data[i]) solid++;
      }
      assert(solid > 0 && solid < w * h, file + ' needs artwork on a transparent background');
      source.getContext('2d').putImageData(px, x, y);
    }
  }
}
async function strip(job) {
  const { picture, layer, index, fit, count, width: w, height: h, file, fixes } = job;
  const cycling = picture === 'TrainRideTurn',
    mode = modes[picture];
  assert.equal(count, cycling ? 8 : mode?.count, picture + ' pose count has changed');
  const image = createCanvas(w * count, h),
    g = image.getContext('2d');
  for (let i = 0; i < count; i++) {
    g.save();
    if (layer === 'whole') {
      // Each study has three columns and two rows. Register the waist
      // centre and the weight-bearing sole, with uniform scale throughout.
      const paused = picture === 'TrainRunPaused';
      const atlas = paused ? 'pause' : 'stretch';
      const lower = index >= 3;
      const centre = (paused ? [232, 690, 1200] : [231, 687, 1150])[index % 3];
      const sole = lower ? 1018 : 500;
      const scale = (paused ? 334 : picture === 'RestRoadTallStanding' ? 492 : 668) / (lower ? 501 : 492);
      const feet = paused ? 398 : picture === 'RestRoadTallStanding' ? 564 : 740;
      g.translate(paused ? 288 : picture === 'RestRoadTallStanding' ? 180 : 216, feet);
      g.scale(scale, scale);
      g.translate(-centre, -sole);
      const left = index % 3 * 512, top = lower ? 512 : 0;
      g.drawImage(sprites[atlas], left, top, 512, 512, left, top, 512, 512);
    } else if (cycling) {
      g.beginPath();
      g.rect(i * w, 0, w, h);
      g.clip();
      g.translate(i * w + 300, 409);
      g.scale(0.6, 0.6);
      g.translate(-320, -607);
      ride(g, layer, index, fit, i / count, job.worn);
    } else {
      g.translate(w * i, 0);
      g.beginPath();
      g.rect(0, 0, w, h);
      g.clip();
      frame(mode.key, mode.key === 'Row' ? phases[i] : i / count, layer, index, fit, g, job.worn);
    }
    g.restore();
    lightSkin(g, job, i);
    if (fixes[i]) {
      g.clearRect(w * i, 0, w, h);
      g.drawImage(await png(fixes[i], w, h), w * i, 0);
    }
  }
  // Drop near-transparent matte noise on the painted sheets without
  // quantising their antialiased silhouettes. The bike uses a hard edge.
  if (cycling || layer === 'whole') {
    const data = g.getImageData(0, 0, w * count, h);
    for (let k = 3; k < data.data.length; k += 4) {
      if (cycling) data.data[k] = data.data[k] >= 128 ? 255 : 0;
      else if (data.data[k] < 48) data.data[k] = 0;
    }
    g.putImageData(data, 0, 0);
  }
  const out = path.join(read.out, picture, file);
  fs.mkdirSync(path.dirname(out), { recursive: true });
  fs.writeFileSync(out, image.toBuffer('image/png'), { flag: 'wx' });
}
async function preview() {
  for (const p of read.pictures) {
    const image = createCanvas(p.width * p.count, p.height),
      g = image.getContext('2d');
    for (const look of p.looks) {
      g.clearRect(0, 0, image.width, image.height);
      for (const src of look.layers) g.drawImage(await png(src, image.width, image.height), 0, 0);
      delete look.layers;
      look.src = image.toDataURL('image/png');
    }
  }
  const html = fs.readFileSync(path.join(__dirname, 'review.html'), 'utf8');
  const data = JSON.stringify({
    item: read.item,
    title: read.title,
    like: read.like,
    slot: read.slot,
    pictures: read.pictures,
  }).replaceAll('<', '\\u003c');
  assert.equal(html.split('__REVIEW_DATA__').length, 2);
  fs.writeFileSync(
    path.join(read.out, 'review.html'),
    html.replace('__REVIEW_DATA__', () => data),
    { flag: 'wx' },
  );
}
async function main() {
  if (read.action === 'review') return preview();
  await setup(read.source);
  if (read.jobs?.some(job => job.layer === 'whole')) {
    for (const name of ['pause', 'stretch']) {
      sprites[name] = await png(path.join(read.source, name + '.png'), 1536, 1024);
    }
  }
  if (read.parts) await dress(read.parts, read.inputs, read.action === 'guide');
  for (const job of read.jobs || []) await strip(job);
}
main().catch((e) => {
  console.error(e.message);
  process.exitCode = 1;
});
