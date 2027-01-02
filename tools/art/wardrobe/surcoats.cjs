// The original paintings have a back lining and empty cuffs. Turn those
// edges behind the figure, keep the lip of each opening, and shape the
// material around the shoulder, underarm and waist of each sitting.
const {loadImage, Path2D} = require('@napi-rs/canvas');

// Each row marks a height on the wearer, the corresponding height in the
// painting, then the five horizontal landmarks there. The centre runs
// through the fasteners. The side seams and outer sleeves move separately.
const vest = {
  cuts: `M260 20H550L478 160Q480 201 449 230L441 298L432 295
    L405 227Q324 200 304 131L297 98Z
    M90 142L187 184Q217 196 228 266Q238 340 213 371L213 391L218 435L76 428Z`,
  rightShoulder: 31,
  rows: [
    [205, 47, 69, 210, 392, 580, 710],
    [272, 144, 73, 204, 401, 558, 691],
    [337, 221, 84, 204, 425, 605, 721],
    [440, 379, 89, 203, 436, 628, 737],
    [549, 521, 129, 230, 439, 585, 692],
    [634, 609, 102, 226, 440, 596, 720],
    [705, 693, 99, 225, 438, 599, 719],
  ],
};

const patterns = {
  knurled_tabard: vest,
  fellrunners_vest: vest,
  linen_vest: {
    cuts: `M163 13H327L303 76Q293 101 258 124Q220 144 201 196
      Q192 151 187 133Q176 89 201 65Z
      M408 65L352 100Q320 116 317 165Q315 197 327 211L335 269L411 267Z`,
    rows: [
      [202, 29, 43, 127, 240, 352, 420],
      [260, 74, 43, 142, 234, 333, 420],
      [326, 121, 56, 116, 224, 340, 399],
      [447, 219, 58, 123, 211, 352, 425],
      [496, 255, 58, 142, 201, 347, 425],
      [546, 292, 60, 131, 193, 351, 429],
      [677, 408, 29, 125, 196, 345, 429],
      [709, 438, 29, 125, 196, 345, 429],
    ],
  },
  chain_hauberk: {
    cuts: `M154 36H318L286 76Q273 109 213 116L207 129L205 116
      Q172 112 178 86L189 61Z
      M326 263Q333 238 375 223Q406 210 418 224L420 278H324Z`,
    rows: [
      [211, 27, 58, 145, 239, 337, 411],
      [275, 89, 65, 143, 233, 318, 410],
      [346, 142, 77, 138, 218, 315, 400],
      [424, 210, 78, 137, 217, 318, 404],
      [462, 242, 83, 147, 219, 311, 395],
      [547, 302, 68, 130, 219, 323, 396],
      [669, 410, 46, 125, 222, 329, 415],
      [705, 438, 46, 125, 222, 329, 415],
    ],
  },
  abbey_robe: {
    sleeve: 61,
    gusset: ['#2c1f1a', 266, 511,
      'M268 319L309 329L303 416Q275 426 253 453Z',
      'M474 329L506 326L535 455Q522 431 491 415Z'],
    cuts: `M285 24H474L441 104Q450 161 417 184Q351 166 323 116L319 94Z
      M109 378Q134 318 207 401Q240 436 245 460L237 491H107Z
      M535 467Q533 443 587 392Q640 342 655 381V477Z`,
    rows: [
      [211, 46, 116, 221, 377, 529, 651],
      [264, 126, 148, 264, 385, 500, 614],
      [315, 209, 169, 270, 389, 498, 591],
      [376, 291, 158, 277, 392, 500, 613],
      [435, 353, 141, 288, 393, 493, 624],
      [482, 414, 144, 284, 393, 496, 622],
      [561, 497, 130, 258, 390, 532, 646],
      [640, 594, 118, 235, 388, 550, 651],
      [705, 691, 118, 249, 388, 536, 651],
    ],
  },
  still_hour_robe: {
    rightShoulder: 16,
    sleeve: 70,
    gusset: ['#121126', 267, 498,
      'M267 264L302 289L295 396Q265 403 247 434Z',
      'M462 298L497 314L535 462Q502 423 470 416Z'],
    badge: [435,273],
    cuts: `M282 43H478L433 108Q425 126 373 171Q339 136 335 102Z
      M101 398L130 389Q149 361 211 419Q247 456 232 492L233 506H102Z
      M535 483Q548 423 622 403L667 418V523H536Z`,
    rows: [
      [211, 42, 120, 221, 381, 532, 654],
      [260, 116, 141, 257, 381, 502, 613],
      [314, 186, 177, 285, 382, 479, 585],
      [378, 274, 159, 282, 382, 479, 602],
      [432, 338, 141, 291, 382, 470, 619],
      [491, 413, 123, 272, 378, 485, 651],
      [553, 489, 114, 243, 378, 516, 651],
      [638, 595, 87, 218, 378, 538, 674],
      [707, 690, 87, 229, 378, 527, 674],
    ],
  },
  tidewalker_coat: {
    sleeve: 80,
    gusset: ['#151822', 236, 545,
      'M237 331L271 337L285 436Q252 441 234 469Z',
      'M511 344L549 329L570 471Q545 443 518 440Z'],
    cuts: `M256 26H513L469 162Q470 194 436 229Q391 212 341 180L314 147L304 106Z
      M62 416Q96 388 144 439L159 451L226 475L224 503H62Z
      M571 479L642 435Q665 405 689 422V510H573Z`,
    rows: [
      [214, 64, 100, 206, 385, 542, 646],
      [271, 165, 125, 231, 392, 521, 626],
      [334, 235, 114, 243, 397, 539, 632],
      [388, 305, 119, 246, 400, 542, 626],
      [445, 377, 107, 255, 403, 532, 645],
      [512, 451, 87, 260, 405, 538, 670],
      [560, 514, 92, 239, 405, 565, 684],
      [641, 603, 98, 243, 404, 565, 687],
      [718, 680, 98, 243, 404, 565, 687],
    ],
  },
  silver_stag_cuirass: {
    cuts: `M252 3H548L502 87L479 117Q451 160 389 178
      Q325 196 292 145L291 95L306 54Z
      M706 91L608 139Q564 167 564 247Q559 305 581 334L583 366L586 445L722 446Z`,
    rows: [
      [216, 16, 48, 182, 387, 565, 713],
      [273, 115, 65, 205, 373, 553, 708],
      [330, 205, 65, 149, 351, 570, 701],
      [395, 294, 54, 121, 348, 587, 731],
      [445, 367, 45, 143, 345, 605, 760],
      [554, 510, 58, 184, 345, 610, 756],
      [632, 608, 47, 170, 344, 606, 747],
      [724, 750, 47, 170, 344, 606, 747],
    ],
  },
  golden_stag_cuirass: {
    cuts: `M253 17H503L477 69Q454 89 440 110Q431 148 337 164
      Q283 145 281 89L292 54Z`,
    rows: [
      [186, 6, 34, 158, 371, 552, 699],
      [251, 89, 41, 172, 365, 550, 703],
      [324, 195, 90, 173, 328, 553, 657],
      [413, 323, 58, 166, 325, 572, 695],
      [457, 390, 55, 175, 325, 558, 669],
      [547, 515, 53, 172, 327, 562, 675],
      [634, 613, 41, 158, 328, 574, 700],
      [736, 754, 41, 158, 328, 574, 700],
    ],
  },
};

const rails = [245,345,500,655,755];
function blend(a, b, t) { return a + (b - a) * t; }
function ramp(t) {
  t = Math.max(0, Math.min(1, t));
  return t*t*(3-2*t);
}

module.exports = async function ({pose, paint, drawing, source}) {
  const two = pose === 'two';
  async function garment(id, {cuts, rows, sleeve, gusset, rightShoulder, badge}) {
    const image = await loadImage('app/sources/Shared/SkillAssets.xcassets/Items/Item_' +
      id + '.imageset/Item_' + id + '@3x.png');
    const g = drawing(image.width, image.height);
    g.drawImage(image, 0, 0);
    g.globalCompositeOperation = 'destination-out';
    g.fill(new Path2D(cuts));
    if (gusset) {
      // Underarm fold behind the front panel. The display painting
      // drapes from empty sleeves and leaves this seam open to the light.
      const [ink, left, right, far, near] = gusset;
      for (const [axis, direction, path] of [[left,1,far],[right,-1,near]]) {
        g.save();
        g.clip(new Path2D(path));
        const fold = g.createLinearGradient(axis-8*direction, 387, axis+31*direction, 392);
        for (const [position, opacity] of [[0,.82],[.45,.38],[.92,.92]]) {
          fold.addColorStop(position, ink + Math.round(255*opacity).toString(16));
        }
        g.globalCompositeOperation = 'destination-over';
        g.fillStyle = fold;
        g.fillRect(0, 0, image.width, image.height);
        g.translate(2*axis, 60);
        g.scale(-1, 1);
        g.drawImage(image, 0, 0);
        g.restore();
      }
    }
    const {width, height, data} = g.getImageData(0, 0, image.width, image.height);
    const cloth = drawing();
    const panel = cloth.createImageData(1024, 800);
    const out = panel.data;
    for (let y = 140; y < 780; y++) {
      for (let x = 0; x < 880; x++) {
        // The gripping pose turns the chest, raises the left shoulder
        // and squares up at the hip. The high sleeve ends above the elbow.
        const offset = x + 125 - (y - 235) * .077 - 500;
        const turn = Math.min(1, Math.max(0, (615 - y) / 190));
        const u = two ? 500 + offset - Math.sign(offset) * Math.max(0, Math.abs(offset) - 90) * .16 * turn : x;
        let v = two ? y + offset * .132 * turn : y;
        if (rightShoulder) v += rightShoulder * ramp((u-514)/110) * ramp((465-v)/130);
        if (two && sleeve) {
          // Fold the near sleeve up the biceps before the forearm crosses it.
          v += sleeve * ramp((offset-114)/78) * ramp((v-273)/148) * ramp((589-v)/170);
        }
        if (v < rows[0][0] || v >= rows[rows.length-1][0]) continue;
        let row = 1;
        while (v > rows[row][0]) row++;
        const a = rows[row-1], b = rows[row];
        const t = (v-a[0])/(b[0]-a[0]);
        const rail = u < 345 ? 0 : u < 500 ? 1 : u < 655 ? 2 : 3;
        const lo = blend(a[rail+2], b[rail+2], t);
        const hi = blend(a[rail+3], b[rail+3], t);
        let sx = blend(lo, hi, (u-rails[rail])/(rails[rail+1]-rails[rail]));
        let sy = blend(a[1], b[1], t);
        if (badge) {
          // Keep the metal wheel rigid where cloth widens over the chest.
          const dx = sx-badge[0], dy = sy-badge[1];
          const around = ramp((82-Math.abs(dy))/35) * ramp((66-Math.abs(dx))/38);
          sx += Math.max(-19, Math.min(19, dx*.68)) * around;
          sy -= dy * .075 * around;
        }
        if (sx < 0 || sx >= width-1 || sy < 0 || sy >= height-1) continue;
        const ix = Math.floor(sx), iy = Math.floor(sy);
        const i = (y*1024+x)*4, j = (iy*width+ix)*4, k = j+width*4;
        if (data[j+3] < 64 && data[j+7] < 64 && data[k+3] < 64 && data[k+7] < 64) continue;
        for (let c = 0; c < 4; c++) {
          const top = blend(data[j+c], data[j+4+c], sx-ix);
          const bottom = blend(data[k+c], data[k+4+c], sx-ix);
          out[i+c] = blend(top, bottom, sy-iy);
        }
      }
    }
    cloth.putImageData(panel, 0, 0);
    const shade = drawing();
    shade.filter = 'blur(4px)';
    shade.drawImage(cloth.canvas, 3, 7);
    shade.filter = 'none';
    shade.globalCompositeOperation = 'source-in';
    shade.fillStyle = 'rgba(44,17,5,.64)';
    shade.fillRect(0, 0, 1024, 800);
    shade.globalCompositeOperation = 'destination-in';
    shade.drawImage(source, 0, 0);
    shade.globalCompositeOperation = 'source-over';
    shade.drawImage(cloth.canvas, 0, 0);
    return {layer: paint('kit/' + pose + '-' + id, shade)};
  }
  const result = {};
  for (const [id, pattern] of Object.entries(patterns)) result[id] = await garment(id, pattern);
  return result;
};
