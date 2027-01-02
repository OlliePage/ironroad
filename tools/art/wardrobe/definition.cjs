// Registered skin detail for the two linen paintings. The starter owns the
// outline, hands, feet and cloth. Swift grades its shape and the opacity of
// each surface independently. Both masters use 1024 × 1536 coordinates.
const {Path2D} = require('@napi-rs/canvas');

// [starter x, y, trained x, y]. Pin the two nipples and navel first. The
// elbow and calf contours need separate anchors on the inside and outside
// so that light on an edge stays there as the thickness changes.
const pins = {
  one: [
    [403,421,402,417], [594,420,595,412], [496,586,496,581],
    [494,300,494,300], [495,436,495,431], [494,510,494,506],
    [324,312,309,307], [685,312,702,306], [287,386,272,386], [714,387,728,387],
    [355,401,349,397], [640,401,645,397], [263,460,247,460], [736,460,755,460],
    [347,480,347,480], [647,480,652,480], [355,480,350,480], [637,480,644,480],
    [368,545,376,545], [621,545,617,545], [365,595,371,595], [625,595,622,595],
    [241,530,226,523], [320,530,325,530], [675,530,678,530], [759,530,779,524],
    [212,590,202,590], [292,590,300,590], [700,590,701,590], [784,590,799,590],
    [197,660,191,660], [264,660,279,660], [727,660,721,660], [796,660,807,660],
    [344,1080,345,1080], [633,1060,635,1060],
    [262,1180,260,1180], [372,1180,378,1180], [608,1180,606,1180], [722,1180,728,1180],
    [307,1330,307,1330], [683,1330,683,1330],
  ],
  two: [
    [288,427,286,426], [469,407,469,404], [390,582,394,577],
    [372,308,372,308], [370,420,370,416], [380,505,383,500],
    [245,311,226,303], [536,279,551,267], [185,360,163,358], [616,350,632,343],
    [240,411,234,404], [530,390,530,385], [147,440,124,440], [659,410,687,406],
    [229,470,228,470], [252,470,244,470], [273,540,281,540], [272,594,281,594],
    [514,555,515,552], [533,591,535,585],
    [109,510,87,505], [198,510,196,507], [90,550,74,542], [171,550,181,545],
    [103,600,87,598], [180,600,186,596],
    [566,442,559,437], [612,460,613,451], [675,456,681,445], [722,500,731,500],
    [646,548,646,560], [690,546,699,555],
    [211,1080,212,1080], [609,1050,610,1050],
    [116,1180,115,1180], [222,1180,238,1180], [575,1180,565,1180], [693,1180,702,1180],
    [113,1340,114,1340], [166,1340,175,1340], [623,1350,621,1350], [687,1350,693,1350],
  ],
};

// Overlap at muscle joins. Each cut fades inwards, ending before the
// waistband, frayed hem and wrist straps. In guard the raised fist also
// occludes the right pec and abdomen, and the forearm runs across them.
const cuts = {
  one: {
    chest: 'M329 387 Q338 273 501 272 Q668 269 666 402 L640 469 Q495 447 351 475Z',
    core: 'M331 418 Q498 429 661 412 L641 497 L641 595 Q509 640 346 603 L353 495Z',
    shoulders: 'M261 414 L261 278 L428 254 Q360 333 358 425Z M640 423 Q628 328 561 253 L745 266 L745 416Z',
    upper: 'M200 531 L265 379 L380 360 L336 487 L310 559Z M636 364 L733 365 L811 543 L688 558 L651 478Z',
    forearms: 'M186 545 L318 493 L329 524 L257 705 L161 700Z M671 517 L695 492 L811 534 L825 695 L734 701Z',
    legs: 'M236 1049 Q333 1051 403 1032 L400 1366 L224 1366Z M570 1047 Q640 987 704 986 L750 1358 L562 1358Z',
  },
  two: {
    chest: 'M209 382 Q275 248 541 264 L546 390 L504 402 Q467 407 452 450 L260 470Z',
    core: 'M228 429 L450 414 Q437 505 491 536 L539 545 L545 590 Q405 643 248 604 L255 489Z',
    shoulders: 'M139 424 L150 304 L319 252 Q241 331 246 424Z M519 408 Q515 324 437 264 L615 237 L657 379Z',
    upper: 'M67 523 L160 389 L262 350 L232 481 L173 552Z M501 352 L626 323 L725 459 L633 485 Q533 434 501 352Z',
    forearms: 'M61 530 L129 486 L199 529 L181 594 L105 616Z M615 469 Q683 422 742 451 L739 578 L616 551Z',
    legs: 'M125 1041 Q223 1050 296 1026 L270 1110 L190 1343 L77 1343Z M516 1001 Q597 936 653 950 L726 1366 L570 1366Z',
  },
};

module.exports = function definition({source, trained, pose, drawing, paint}) {
  const w = 1024, h = 1536;
  function pixels(image, blur = 0) {
    const g = drawing();
    if (blur) g.filter = 'blur(' + blur + 'px)';
    g.drawImage(image, 0, 0);
    return g.getImageData(0, 0, w, h).data;
  }
  const starter = pixels(source), strong = pixels(trained);
  const light = pixels(source, 28), shadow = pixels(trained, 28);
  const outline = pixels(source, 5), contour = pixels(trained, 5);
  const anchors = pins[pose];

  function ease(value) {
    const t = Math.max(0, Math.min(1, value));
    return t*t*(3-2*t);
  }

  function sample(out, i, x, y) {
    // Inverse distance registration in the same direction as armour.cjs.
    let dx = 0, dy = 0, sum = 0;
    for (const [a,b,u,v] of anchors) {
      const d = (x-a)**2 + (y-b)**2 + 1;
      const weight = 1 / (d * Math.sqrt(d));
      dx += weight * (u-a);
      dy += weight * (v-b);
      sum += weight;
    }
    const sx = x + dx/sum, sy = y + dy/sum;
    const j = (Math.floor(sy)*w + Math.floor(sx))*4;
    const k = j + w*4;
    const fx = sx-Math.floor(sx), fy = sy-Math.floor(sy);
    if (Math.min(strong[j+3], strong[j+7], strong[k+3], strong[k+7]) < 235) return 0;
    for (let c = 0; c < 3; c++) {
      const top = strong[j+c]*(1-fx) + strong[j+4+c]*fx;
      const bottom = strong[k+c]*(1-fx) + strong[k+4+c]*fx;
      // The two paintings have different exposures. Retain broad skin
      // tones from the starter and the trained painting's local contrast.
      const correction = Math.max(-30, Math.min(44, (light[i+c] - shadow[j+c]) * .84));
      out[i+c] = top*(1-fy) + bottom*fy + correction;
    }
    // Retain the starter's edge light. A hard inset leaves a second
    // contour on the calves after the figure broadens.
    return ease((Math.min(outline[i+3], contour[j+3]) - 176) / 72);
  }

  function surface(name, path) {
    const g = drawing();
    g.fill(new Path2D(path));
    const layer = g.getImageData(0, 0, w, h);
    const out = layer.data, soft = pixels(g.canvas, 11);
    for (let i = 0; i < out.length; i += 4) {
      const coverage = out[i+3];
      out[i+3] = 0;
      if (!coverage || starter[i+3] < 244 || soft[i+3] <= 128) continue;
      const y = Math.floor(i/(4*w)), x = i/4 - y*w;
      const edge = sample(out, i, x, y);
      // Both wrist straps in the trained sitting end well before the
      // knuckles. Fade the arm towards the unadorned wrist in grip space.
      let wrist = 1;
      if (name === 'forearms') {
        const reach = pose === 'one' ? 700-y : (x < 400 ? 604-y : x-615);
        wrist = ease(reach / 52);
      }
      out[i+3] = coverage * edge * wrist * ease((soft[i+3]-128)/127);
    }
    g.putImageData(layer, 0, 0);
    return paint('pose/' + pose + '-definition-' + name, g);
  }
  return Object.fromEntries(Object.entries(cuts[pose]).map(([name, path]) => [name, surface(name, path)]));
};
