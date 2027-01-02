// A lone pair of trousers is worn under Rook's own belt. Follow the lower
// edge of the buckle and the turn of the hips, leaving the belt's shadow.
// The rear lip of the inventory drawing is inside the shirt.
module.exports = function ({id, pose, rook, g, box, paint, key, clipped, drawing}) {
  const two = pose === 'two';
  const belt = two
    ? 'M230 606H569V658Q518 676 468 679L455 686H395L390 682Q299 679 230 658Z'
    : 'M335 605H666V664Q587 682 553 683L541 692H490L483 686Q392 681 335 669Z';
  const layer = drawing();
  const skirt = id.endsWith('_skirt');
  const short = /leather|fellrunners|kilt/.test(id);
  const narrow = /mile_eaters|tidewalker/.test(id);
  const chain = id === 'chain_leggings';
  const centre = two ? 406 : 504;
  const waist = narrow ? 1.29 : chain ? .68 : short ? .86 : skirt ? .8 : .9;
  const wrap = id === 'quilted_knee_wraps';
  const start = wrap ? 757 : chain ? 735 :
    id === 'heather_kilt' ? 670 : narrow ? 714 : 675;
  const end = box[1] + box[3];
  const hem = short ? 1142 : end;
  const top = two ? 658 : 665;
  for (let y = top; y < hem; y++) {
    const v = (y - top) / (hem - top);
    // Bring the inner seam down to the turn of the thigh on the wrap.
    const rise = wrap ? Math.min(1, v / .2, (1 - v) / .74) * 65 : 0;
    const sy = (start + v * (end - start) - rise - box[1]) / 2;
    const t = Math.min(1, (y - top) / (narrow ? 460 : 205));
    // Follow the inward turn of the calves at the tall boot cuffs.
    const cuff = (chain || wrap) ? Math.max(0, 1 - Math.abs(y - 1220) / 146) : 0;
    const inset = short && id !== 'heather_kilt' ? .115 * v * v : 0;
    const width = box[2] * (waist + (1 - waist) * t - inset - cuff * (two ? .092 : .05));
    const mid = centre * (1 - t) + (box[0] + box[2] / 2) * t;
    if (two && wrap && cuff > 0) {
      for (const i of [0, 1]) {
        const shift = i ? 1 : -1;
        const side = width / 2;
        const centre = mid + shift * side * .69;
        const scale = 1 - cuff * .15;
        const x = centre + (mid + (i - 1) * side - centre) * scale;
        layer.drawImage(g.canvas, g.canvas.width * i / 2, sy, g.canvas.width / 2, 1, x, y, side * scale, 1);
      }
    } else {
      layer.drawImage(g.canvas, 0, sy, g.canvas.width, 1, mid - width / 2, y, width, 1);
    }
  }
  if (!skirt && id !== 'heather_kilt') {
    // The wide stance opens a gap where the two pattern halves meet.
    // Carry the adjacent fabric inward, darkening the centre fold.
    const join = layer.getImageData(two ? 222 : 321, 690, 352, 245);
    const d = join.data;
    for (let y = 0; y < join.height; y++) {
      const row = y * join.width;
      // Use the inside of each thigh. Avoid copying ties, the outer edge
      // of the cloth or the transparent centre line of an inventory pair.
      for (let x = 104; x < 248; x++) {
        const dest = (row + x) * 4;
        const empty = 1 - d[dest + 3] / 255;
        if (empty === 0) continue;
        const u = Math.abs(x - 175.5);
        const opacity = Math.min(1, Math.max(0, (140 - y + u * 1.45) * .45));
        if (opacity === 0) continue;
        const side = x < 176 ? -1 : 1;
        const sample = 176 + side * Math.round(78 + u * .4);
        const src = (row + sample) * 4;
        const shade = Math.min(.84, .44 + u * .009);
        for (let c = 0; c < 3; c++) {
          d[dest + c] = d[dest + c] * (1 - empty) + d[src + c] * shade * empty;
        }
        d[dest + 3] += 255 * empty * opacity;
      }
    }
    layer.putImageData(join, two ? 222 : 321, 690);
  }
  layer.drawImage(clipped(rook, belt).canvas, 0, 0);
  return {layer: paint(key + '-Rook', layer)};
};
