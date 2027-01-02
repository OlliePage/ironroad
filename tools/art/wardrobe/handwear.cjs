// The weapon-side grasp lives in handles.cjs. Here the backs of both
// resting fists, and both sides of the bar, use the registered sittings.
const {ImageData, Path2D, loadImage} = require('@napi-rs/canvas');
const {painting} = require('./armour.cjs');
const rig = require('./rig-config.json');

// Two contours on each 1254 px grip study, from the piping at the arm
// to the seam on the hand. Stop clear of the thumb, wood and fingertips.
const studies = {
  stoker_gauntlets: {
    pattern: 'closed',
    rim: [520,199, 602,147, 723,154, 845,198, 920,279],
    seam: [471,515, 542,545, 643,562, 737,566, 799,600],
  },
  tidewalker_gloves: {
    pattern: 'closed',
    rim: [522,229, 603,173, 719,179, 839,226, 913,310],
    seam: [475,520, 559,544, 632,581, 722,605, 787,648],
  },
  twinbell_bracers: {
    pattern: 'bracer',
    rim: [524,296, 593,257, 696,264, 822,297, 887,352],
    seam: [469,528, 555,549, 655,575, 762,586, 850,595],
  },
  fellrunners_gloves: {
    pattern: 'open',
    rim: [537,279, 606,246, 711,253, 829,291, 891,336],
    seam: [472,511, 547,505, 631,482, 756,513, 863,563],
  },
  still_hour_handwraps: {
    pattern: 'wrapped',
    rim: [546,260, 649,230, 734,242, 808,266, 884,326],
    seam: [504,384, 613,400, 710,432, 791,459, 867,508],
  },
  linen_wrist_wraps: {
    pattern: 'linen',
    rim: [537,261, 616,250, 711,264, 804,289, 868,318],
    seam: [481,504, 557,467, 644,454, 751,478, 841,543],
  },
};

// Each cuff has its own span and depth. In the raised stance the low
// wrist turns in towards the hip and the high one crosses the ribs.
// Bracers end before the ring finger at (789,839) or (485,470).
const cuffs = {
  one: {
    closed: [
      [[176,721, 211,710, 247,720], [165,816, 202,802, 246,798]],
      [[748,719, 783,708, 818,718], [746,796, 790,802, 828,815]],
    ],
    open: [
      [[178,728, 211,709, 249,716], [174,798, 207,777, 240,779]],
      [[743,716, 780,708, 818,725], [751,778, 785,777, 819,797]],
    ],
    wrapped: [
      [[176,722, 211,710, 249,716], [171,760, 207,748, 249,750]],
      [[744,715, 780,708, 819,720], [744,749, 786,747, 820,760]],
    ],
    bracer: [
      [[181,738, 210,730, 239,737], [179,820, 206,810, 258,795]],
      [[753,736, 783,728, 812,735], [736,795, 786,809, 817,819]],
    ],
    linen: [
      [[183,736, 210,729, 238,735], [181,788, 209,780, 237,769]],
      [[754,733, 783,727, 810,732], [757,769, 787,779, 814,786]],
    ],
  },
  two: {
    closed: [
      [[102,642, 129,597, 173,586], [161,710, 190,665, 232,637]],
      [[610,460, 628,505, 601,552], [538,432, 528,481, 493,516]],
    ],
    open: [
      [[112,655, 134,613, 176,602], [155,697, 179,654, 213,638]],
      [[604,465, 616,500, 591,546], [548,450, 540,486, 514,521]],
    ],
    wrapped: [
      [[124,664, 146,619, 183,604], [154,694, 175,655, 210,636]],
      [[600,465, 617,503, 585,551], [564,453, 570,497, 541,538]],
    ],
    bracer: [
      [[121,641, 142,616, 174,602], [169,708, 190,669, 223,644]],
      [[611,475, 612,513, 592,546], [549,440, 532,481, 502,516]],
    ],
    linen: [
      [[124,646, 148,620, 178,607], [150,683, 176,657, 202,642]],
      [[607,475, 605,510, 590,546], [563,466, 558,499, 542,532]],
    ],
  },
};

// Quadratic through the measured edge, including its midpoint. The
// pinned edges keep a trim line round even at an oblique wrist angle.
function edge(points, t) {
  const n = (points.length - 2) / 4;
  const i = Math.min(n - 1, Math.floor(t * n)), f = t * n - i;
  return [4*i, 4*i+1].map(j => points[j] * (1-f) * (1-2*f) +
    points[j+2] * 4*f*(1-f) + points[j+4] * f*(2*f-1));
}

// Sample the actual cloth and hardware through a curved strip. Rasterise
// into one supersampled surface so adjacent triangles have no alpha seams.
function panel(drawing, target, study, pixels, [rim, seam]) {
  const scale = 3;
  const bounds = [0,1].map(axis => {
    const values = [...rim, ...seam].filter((_, i) => i % 2 === axis);
    return [Math.min(...values)-16, Math.max(...values)+16];
  });
  const [[x0,x1],[y0,y1]] = bounds;
  const w = scale*(x1-x0), h = scale*(y1-y0);
  const g = drawing(w,h);
  const out = new Uint32Array(w*h);
  function vertex(u, v) {
    const a = [...edge(rim,u), ...edge(study.rim,u)];
    const b = [...edge(seam,u), ...edge(study.seam,u)];
    const [x,y,s,t] = a.map((p,i) => p + (b[i]-p)*v);
    return [(x-x0)*scale,(y-y0)*scale,s,t];
  }
  function triangle([ax,ay,as,at], [bx,by,bs,bt], [cx,cy,cs,ct]) {
    const area = (bx-ax)*(cy-ay) - (by-ay)*(cx-ax);
    if (Math.abs(area) < 1e-5) return;
    for (let y=Math.floor(Math.min(ay,by,cy)); y<Math.max(ay,by,cy); y++) {
      for (let x=Math.floor(Math.min(ax,bx,cx)); x<Math.max(ax,bx,cx); x++) {
        const u = ((x+.5-ax)*(cy-ay) - (y+.5-ay)*(cx-ax)) / area;
        const v = ((y+.5-ay)*(bx-ax) - (x+.5-ax)*(by-ay)) / area;
        if (u < -1e-6 || v < -1e-6 || u+v > 1.000001) continue;
        const s = Math.round(as + (bs-as)*u + (cs-as)*v);
        const t = Math.round(at + (bt-at)*u + (ct-at)*v);
        out[y*w+x] = pixels[t*1254+s];
      }
    }
  }
  for (let i=0; i<24; i++) {
    let a = vertex(i/24,0), b = vertex((i+1)/24,0);
    for (let j=1; j<=4; j++) {
      const c = vertex(i/24,j/4), d = vertex((i+1)/24,j/4);
      triangle(a,b,c);
      triangle(b,c,d);
      a=c; b=d;
    }
  }
  g.putImageData(new ImageData(new Uint8ClampedArray(out.buffer),w,h),0,0);
  target.save();
  target.shadowColor = '#200d04b0';
  target.shadowBlur = 2;
  target.shadowOffsetY = 2;
  target.drawImage(g.canvas,x0,y0,x1-x0,y1-y0);
  target.restore();
}

// Only the exposed wraps below the new cuff are needed. On the high
// arm the cut turns back towards the ulna before it can reach the chest.
const wraps = {
  one: 'M147 721H254L284 888H140Z M706 720H830L848 890H706Z',
  two: 'M133 681Q157 627 187 621Q211 662 239 665L262 666Q279 665 279 682Q280 691 269 699Q261 719 247 723Q237 734 226 735Q217 749 196 744L165 738Z M483 423Q499 403 522 414Q545 419 563 444L592 466Q607 509 566 550L531 540Q494 535 471 509Q449 493 458 479Q452 467 463 459Q460 446 470 443Q469 430 483 423Z',
};

module.exports = async function ({pose, drawing, paint, source}) {
  const patterns = {
    closed: await painting(pose,'ironbound'),
    open: await painting(pose,'leather'),
    wrapped: await painting(pose,'abbey'),
  };
  const result = {};
  for (const [id, study] of Object.entries(studies)) {
    const key = 'kit/'+pose+'-'+id;
    const image = await loadImage('design/style/portrait-poses/grips/'+id+'.png');
    const plate = drawing(1254,1254);
    plate.drawImage(image,0,0);
    const pixels = new Uint32Array(plate.getImageData(0,0,1254,1254).data.buffer);
    const art = patterns[study.pattern];
    const layer = drawing(), front = drawing();
    if (art) {
      // Restrict the knuckles to the registered glove itself, never a
      // rectangle through the palm, belt and shirt behind it.
      const mask = art.hands || (() => {
        const g = drawing();
        g.fill(new Path2D(wraps[pose]));
        const alpha = g.getImageData(0,0,1024,1536).data;
        return art.pixels.map((_,i) => alpha[i*4+3]);
      })();
      // Stop the first sitting under the new rim, so a buckle or cord
      // from the original fitting cannot peek out towards the elbow.
      const start = pose === 'one' ? 731*1024 : 0;
      const cloth = art.pixels.map((p,i) => i >= start && mask[i] ? p : 0);
      if (study.pattern === 'closed') {
        // Follow the articulations of the closed sitting. The two
        // stitched leathers have distinct lit ridges and dark creases.
        const black = id === 'stoker_gauntlets';
        const low = black ? [18,13,12] : [37,15,8];
        const mid = black ? [68,54,47] : [131,72,44];
        const high = black ? [217,182,153] : [249,207,163];
        const data = new Uint8ClampedArray(cloth.buffer);
        for (let i=0; i<data.length; i+=4) {
          if (!data[i+3]) continue;
          const l = (.52*data[i]+.37*data[i+1]+.11*data[i+2])/128;
          for (let c=0; c<3; c++) data[i+c] = l<1
            ? low[c]+(mid[c]-low[c])*l : mid[c]+(high[c]-mid[c])*(l-1)**2;
        }
      }
      layer.putImageData(new ImageData(new Uint8ClampedArray(cloth.buffer),1024,1536),0,0);
    }
    for (const cuff of cuffs[pose][study.pattern]) panel(drawing, layer, study, pixels, cuff);

    if (art) {
      const rgba = layer.getImageData(0,0,1024,1536);
      const data = new Uint32Array(rgba.data.buffer);
      for (let i=0; i<data.length; i++) if (!art.fingers[i]) data[i] = 0;
      front.putImageData(rgba,0,0);
    } else {
      // The fingers remain the wearer's own under both kinds of open
      // bracer. Keep their skin over the shaft and under the ring setting.
      front.clip(new Path2D(rig[pose].frontHands.join(' ')));
      front.drawImage(source,0,0);
      front.drawImage(layer.canvas,0,0);
    }
    const fit = {layer:paint(key,layer,.75), over:paint(key+'-fingers',front,.75)};
    if (pose === 'one' && art) {
      const erase = drawing();
      erase.fill(new Path2D('M138 736H281V900H138Z M710 736H873V900H710Z'));
      fit.erase = paint(key+'-cut',erase);
    }
    result[id] = fit;
  }
  return result;
};
