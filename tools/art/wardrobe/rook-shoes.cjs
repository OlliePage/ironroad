// Each stance keeps its original planted toes and ankle centres. The rolled
// cuffs are cut above Rook's boot tops. The calf belongs to the bare stance.
const {loadImage, Path2D} = require('@napi-rs/canvas');

// Trace the foreground shoe on the 280-unit catalogue canvas. Its inner
// lining sits behind the ankle and the opening follows the front rim.
const shoes = {
  fellrunners_studs: 'M81 208L113 181L132 162Q136 138 151 119L168 117Q168 89 200 106Q233 127 219 96L240 74L267 173L187 237H78Z',
  still_hour_slippers: 'M66 205L116 160L144 136L164 126Q206 139 222 92L254 80L266 200L130 238Z',
  rope_sandals: 'M126 149Q143 124 202 108Q215 110 207 126Q196 130 207 157L211 174L202 192L189 195Q204 186 179 135Q146 143 128 165Z',
};
const hems = {
  one: 'M246 1228H400V1264Q386 1288 258 1272Z M567 1228H745V1265Q711 1287 561 1271Z',
  two: 'M81 1228H261V1242Q184 1269 85 1244Z M532 1228H750V1246Q657 1264 535 1252Z',
};

module.exports = async function ({id, pose, rook, source, inventory, paint, key, clipped, drawing}) {
  if (!Object.hasOwn(shoes, id)) return null;
  const two = pose === 'two';
  const art = await loadImage(inventory);
  const layer = drawing();
  const sandals = id === 'rope_sandals';
  for (const side of [-1, 1]) {
    const left = side === -1;
    const split = two ? 395 : 498;
    const sx = left ? 0 : split;
    const dx = two ? (left ? 7 : -12) : (left ? 9 : -8);
    const foot = two ? (left ? 149 : 658) : (left ? 307 : 677);
    const y = two && left ? 1487 : 1521;
    const end = sandals ? 1536 : y - 62;
    const leg = drawing();
    leg.drawImage(source, sx, 1228, split, end - 1228, sx + dx, 1228, split, end - 1228);
    if (two && left && !sandals) {
      leg.clearRect(0, y - 92, 116, 100);
    }
    const shade = leg.createLinearGradient(0, 1240, 0, 1320);
    shade.addColorStop(0, 'rgba(34,14,8,.73)');
    shade.addColorStop(1, 'transparent');
    leg.globalCompositeOperation = 'source-atop';
    leg.fillStyle = shade;
    leg.fillRect(0, 1228, 1024, 128);
    if (sandals) {
      // A narrow woven sole follows the heel and the ball of the foot.
      const sole = drawing();
      sole.translate(foot, y);
      sole.scale(-side * 1.33, .84);
      sole.translate(two ? -189 : (left ? -179 : -184), two && left ? -230 : -228);
      sole.clip(new Path2D('M92 213Q110 165 145 138L186 126L214 159L201 217L134 248Z'));
      sole.drawImage(art, 0, 0, 280, 280);
      layer.drawImage(sole.canvas, 0, 0);
    }
    layer.drawImage(leg.canvas, 0, 0);
    layer.save();
    layer.translate(foot, y);
    layer.scale(-side, 1);
    if (sandals) {
      layer.scale(two ? 1.54 : 1.42, two && left ? .93 : 1.04);
      layer.translate(-186, two && left ? -217 : -204);
    } else {
      layer.scale(1.06, .99);
      layer.translate(-196, -218);
    }
    layer.clip(new Path2D(shoes[id]));
    layer.drawImage(art, 0, 0, 280, 280);
    layer.restore();
  }
  // A long robe or pair of trousers replaces the rolled cuff.
  // Behind a robe only the outside of the calf is exposed. Taper the
  // inner edge under the greave so no sliver projects into the stance.
  const shin = two
    ? 'M0 1228H173L186 1304L395 1360L620 1304L624 1228H1024V1536H0Z'
    : 'M0 1228H351L351 1280L498 1350L651 1280L651 1228H1024V1536H0Z';
  const ankle = paint(key + '-Rook-ankle', clipped(layer.canvas, shin), .8);
  layer.drawImage(clipped(rook, hems[pose]).canvas, 0, 0);
  return {layer: paint(key + '-Rook', layer, .8), ankle};
};
