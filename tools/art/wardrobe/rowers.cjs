// The two emergency/stock drawings share the articulated rig with equipped
// players. Draw the rival directly, with his own torso and a black skiff.
const { createCanvas } = require('@napi-rs/canvas');
const { setup, sprites } = require('./rig.cjs');
const { frame, phases } = require('./poses.cjs');
const fs = require('node:fs'), path = require('node:path');
const catalogue = 'app/sources/Shared/TrainRunAssets.xcassets';

function save(name, picture) {
  const dir = path.join(catalogue, name + '.imageset');
  fs.mkdirSync(dir, { recursive: true });
  const filename = name + '.png';
  fs.writeFileSync(path.join(dir, filename), picture.toBuffer('image/png'));
  fs.writeFileSync(path.join(dir, 'Contents.json'), JSON.stringify({
    images: [{ filename, idiom: 'universal', scale: '1x' }],
    info: { author: 'xcode', version: 1 },
  }, null, 2) + '\n');
}

function crew(rival, review) {
  const full = createCanvas(864, 456);
  const one = full.getContext('2d');
  const sheet = createCanvas(432 * phases.length, 228);
  const out = sheet.getContext('2d');
  const layers = ['wake', 'far-shin', 'far-thigh', 'far-foot', 'far-arm', 'torso',
    'near-shin', 'near-thigh', 'near-foot', 'linen', 'hull', 'oar', 'arm'];
  if (rival) layers.push('gloves');
  for (let i = 0; i < phases.length; i++) {
    one.clearRect(0, 0, 864, 456);
    for (const layer of layers) {
      // Join shadows are defined only within a single slot.
      const piece = createCanvas(864, 456);
      const g = piece.getContext('2d');
      if (rival && ['linen', 'near-thigh', 'far-thigh', 'near-shin','far-shin'].includes(layer))
        g.filter = 'saturate(0.25) brightness(0.26)';
      frame('Row', phases[i], layer, 0, 2, g, rival ? 'rook' : null);
      one.drawImage(piece, 0, 0);
    }
    out.drawImage(full, 432 * i, 0, 432, 228);
    if (review) review.drawImage(full, 133, 99, 608, 318, (i%3)*608, (rival ? 4 : 0)*318 + Math.floor(i/3)*318,608,318);
  }
  save(rival ? 'TrainRookStroke' : 'TrainTravellerStroke', sheet);
}
async function run() {
  await setup('design/concepts/train/wardrobe');
  const review = process.argv[2] && createCanvas(1824, 2544);
  const context = review && review.getContext('2d');
  crew(false, context);
  crew(true, context);
  if (review) fs.writeFileSync(process.argv[2], review.toBuffer('image/png'));
  const icon = createCanvas(192, 192);
  const g = icon.getContext('2d');
  g.translate(192, 0);
  g.scale(-1, 1);
  g.drawImage(sprites.rowers, 866, 0, 453, 453, 0, 0, 192, 192);
  save('TrainRook', icon);
}
run().catch(error => { console.error(error); process.exitCode = 1; });
