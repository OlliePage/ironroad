// Cut the fronts from the approved full-resolution paintings. The sleeves
// stay with the arms in each stance. The shoulder, elbow folds and lit
// edges come from the same master as the hand in front of the clothing.
const {loadImage, Path2D} = require('@napi-rs/canvas');

// Coordinates in the inventory painting, normalised to 280 by 280. Each
// neckline follows the nearer fold. The back of the collar stays hidden.
const vest = 'M67 68Q93 58 114 42Q110 69 148 81L161 111L164 81Q182 63 172 41L214 63Q223 109 216 140L244 263H40L72 143C90 128 87 72 67 68Z';
const fronts = {
  leather_jerkin: [145, 2.23, 2.00, vest],
  fellrunners_vest: [145, 2.23, 2.00, vest],
  knurled_tabard: [145, 2.23, 2.00, vest],
  linen_vest: [138, 2.23, 2.00, 'M74 74L117 40Q93 62 117 119C124 79 176 75 179 39L207 59C177 62 170 140 209 132L231 259H41L77 139Z'],
  strongmans_harness: [140, 2.03, 2.15, 'M43 65Q67 47 86 46L99 90Q140 98 173 87L190 43Q218 50 252 61V265H28Z'],
  abbey_robe: [142, 2.74, 2.24, 'M110 42Q137 73 157 68Q165 64 163 36L201 55L178 133L215 251H64L107 131L72 64Z', [122, 113, 104]],
  still_hour_robe: [141, 2.77, 2.22, 'M115 34Q127 65 139 73L163 34L195 55L173 127L215 250H60L106 129L80 59Z', [33, 49, 90]],
  chain_hauberk: [137, 2.67, 2.31, 'M102 47Q98 62 127 68Q168 62 172 45L202 53L181 130L215 248H59L84 128L68 55Z', [87, 87, 84]],
  tidewalker_coat: [139, 2.52, 2.29, 'M114 36Q110 62 157 85L168 91L162 80Q181 57 168 36L245 62L221 115L194 112L183 161L221 248H64L102 161L84 114L30 110L72 42Z', [57, 72, 92]],
};

const cuffs = {
  one: 'M150 235H430Q424 300 470 302L509 375L557 295Q586 291 574 235H839V553Q812 579 792 540Q749 532 713 580L690 598L657 637L345 652L330 570L296 588Q270 540 228 540Q207 538 202 560Z',
  two: 'M67 236H314Q299 294 349 302L390 369L427 296Q466 281 460 221H781V474L701 449Q660 444 628 467L575 460L506 400L452 433L442 513L534 540L556 638L232 646L211 573L181 565Q171 489 105 512Q90 513 77 543H40Z',
};

function sleeves(rook, pose, colour, clipped) {
  const g = clipped(rook, cuffs[pose]);
  const image = g.getImageData(0, 0, 1024, 660);
  const data = image.data;
  for (let p = 0; p < data.length; p += 4) {
    if (!data[p + 3]) continue;
    const light = (data[p] * .33 + data[p + 1] * .56 + data[p + 2] * .11) / 66;
    const warm = Math.max(0, light - 1.23);
    for (let channel = 0; channel < 3; channel++) {
      data[p + channel] = colour[channel] * Math.min(1.37, light) + warm * [100, 69, 34][channel];
    }
  }
  g.putImageData(image, 0, 0);
  return g;
}

module.exports = async function ({id, pose, rook, inventory, paint, key, clipped, drawing}) {
  if (!fronts[id]) return null;
  const two = pose === 'two';
  const [mid, sx, sy, cut, colour] = fronts[id];
  const art = await loadImage(inventory);
  const front = drawing();
  const x = two ? 391 : 505;
  front.translate(x, (two ? 243 : 249) + (id === 'strongmans_harness' ? 21 : 0));
  if (two) front.transform(1, -.052, .033, 1, 0, 0);
  front.scale(sx, sy);
  front.translate(-mid, -40);
  front.clip(new Path2D(cut));
  front.drawImage(art, 0, 0, 280, 280);
  const result = drawing();
  if (colour) {
    result.drawImage(sleeves(rook, pose, colour, clipped).canvas, 0, 0);
    // A fold casts onto the garment beneath, never beyond the silhouette.
    result.save();
    result.globalCompositeOperation = 'source-atop';
    result.shadowColor = 'rgba(23,12,7,.66)';
    result.shadowBlur = 8;
    result.shadowOffsetY = 5;
    result.shadowOffsetX = 3;
    result.drawImage(front.canvas, 0, 0);
    result.restore();
  }
  result.drawImage(front.canvas, 0, 0);
  return {layer: paint(key + '-Rook', result, .72)};
};
