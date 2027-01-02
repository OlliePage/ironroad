const {painting} = require('./armour.cjs');

// Painted boot, then the extra width and inward displacement of each
// cuff for Rook's trouser legs, in the standing and guard stances.
const boots = {
  wayfarer_boots:      {art: 'leather',   one: [.28, 17], two: [.23,  6]},
  wooden_heeled_boots: {art: 'ironbound', one: [.28, 28], two: [.18,  5]},
  plate_sabatons:      {art: 'plate',     one: [.09, 10], two: [.05,  1]},
  blackiron_sabatons:  {art: 'blackiron', one: [.07,  8], two: [.05,  0]},
};

// Front boot in each drawing. Cut away the farther boot and the
// invisible rear edge of the opening. Pin the cuffs to the calves.
const pairs = {
  roadwarden_boots: [174, 49, 230, 92, 'M62 195Q73 185 96 181L115 175L128 165L139 144L142 127L137 100L133 77L126 73V44Q167 57 211 40L224 31L236 127V236H49Z'],
  tidewalker_boots: [173, 75, 206, 73, 'M99 195L113 169Q136 162 138 151L151 109L135 98L138 85L141 80L138 65Q176 87 209 62L221 61V209H97Z'],
  hobnailed_boots: [171, 61, 212, 55, 'M80 190L96 173L116 162L131 148L138 138L139 112L139 82L139 55Q169 69 201 52L216 43V221H77Z'],
};

async function pair({id, pose, drawing, paint, key, inventory}) {
  const {loadImage, Path2D} = require('@napi-rs/canvas');
  const [axis, top, sole, width, path] = pairs[id];
  const art = await loadImage(inventory);
  const g = drawing();
  const shoe = drawing(480, 480);
  shoe.scale(2, 2);
  shoe.clip(new Path2D(path));
  shoe.drawImage(art, 0, 0, 240, 240);
  const two = pose === 'two';
  for (const side of [-1, 1]) {
    const centre = two ? 400 + side * 229 : 498 + side * 162;
    const y = two && side < 0 ? 1485 : 1521;
    g.save();
    g.translate(centre, 1225);
    g.scale(-side, 1);
    // Let the ankle narrow below the cloth. The toe has its own
    // foreshortening so a wider calf never lengthens the foot.
    const ankle = id === 'hobnailed_boots' ? 1.79 : id === 'roadwarden_boots' ? 1.35 : 1.85;
    for (let v = -36; v <= y - 1225; v++) {
      const t = Math.min(1, Math.max(0, v / 142));
      const scale = (1 - t) * 157 / width + t * ankle;
      const sy = 2 * (top + v * (sole - top) / (y - 1225));
      g.drawImage(shoe.canvas, 0, sy, 480, 1.3, -axis * scale - 12 * t, v, 240 * scale, 1);
    }
    g.restore();
  }
  return {layer: paint(key + '-Rook', g, .67), cuff: 1250};
}

module.exports = async function (args) {
  const {id, pose, drawing, paint, key} = args;
  if (Object.hasOwn(pairs, id)) return pair(args);
  if (!Object.hasOwn(boots, id)) {
    const shoe = await require('./rook-shoes.cjs')(args);
    if (!shoe) throw Error('Missing Rook shoes for ' + id);
    return shoe;
  }
  const fit = boots[id];
  const art = await painting(pose, fit.art);
  const layer = drawing();
  const data = layer.createImageData(1024, 1536);
  const pixels = new Uint32Array(data.data.buffer);
  // The same two-row overlap as the whole outfits. The app cuts off
  // Rook's own soles at 1420, including behind a short metal sabaton.
  for (let i = 1090 * 1024; i < pixels.length; i++) {
    if (art.boots[i] || i >= 1418 * 1024) pixels[i] = art.pixels[i];
  }
  layer.putImageData(data, 0, 0);

  // Keep toes, heels and contact with the ground registered. Taper
  // the shaft into the unmodified foot below each ankle buckle.
  const out = drawing();
  const [extra, shift] = fit[pose];
  const split = pose === 'two' ? 395 : 498;
  for (const side of [-1, 1]) {
    const pivot = split + side * (pose === 'two' ? 245 : 173);
    const src = side < 0 ? 0 : split;
    const w = side < 0 ? split : 1024 - split;
    for (let y = 1090; y < 1536; y++) {
      const t = Math.min(1, Math.max(0, (1460 - y) / 125));
      const zoom = 1 + t * extra;
      const x = pivot + (src - pivot) * zoom - side * shift * t;
      out.drawImage(layer.canvas, src, y, w, 1, x, y, w * zoom, 1);
    }
  }
  const cuff = id === 'wayfarer_boots' ? 1218 : id === 'wooden_heeled_boots' ? 1244 : 1420;
  return {layer: paint(key + '-Rook', out), cuff};
};
