// Patterns for the remaining field clothes. Cut the front material from
// the approved inventory paintings. Register the folded belt, seat, knee
// patch and cuff individually, with a second pattern for the wide stance.
// Measurements here are in the native coordinates of each painting.
const {Path2D, loadImage} = require('@napi-rs/canvas');

const patterns = {
  // [height, source row, outer/inner seams, relaxed seams, guard seams].
  // Up to the fork there is one panel. The legs can then move independently.
  chain: {
    front: 'M130 73L175 74Q185 84 210 85L216 82L249 83L258 87L286 84L306 82Q326 79 331 72H370V431H130Z',
    tucked: [
      // Repeat a return of the weave under the hauberk at the pitch of the
      // real links. Do not pull out one row to the length of the whole belt.
      [611,162,[157,337],[354,638],[254,540]],
      [659,142,[162,338],[342,653],[242,555]],
      [724,169,[157,337],[328,667],[225,570]],
      [781,142,[162,338],[313,679],[204,591]],
    ],
    rows: [
      [589,70,[174,332],[350,643],[251,548]],
      [662,111,[169,335],[341,653],[239,557]],
      [729,139,[162,338],[328,667],[225,570]],
      [842,173,[156,246,246,337],[302,496,496,689],[187,393,393,607]],
      [931,215,[152,229,257,333],[290,439,552,702],[153,309,475,633]],
      [1015,251,[145,221,259,332],[270,425,575,718],[129,287,513,666]],
      [1117,303,[149,217,267,339],[269,400,592,724],[116,251,548,687]],
      [1190,342,[147,204,276,336],[257,380,606,733],[106,224,565,700]],
      [1284,391,[141,200,278,337],[254,361,624,728],[99,198,590,693]],
      [1340,425,[139,200,277,338],[249,354,628,731],[93,190,599,696]],
    ],
  },
  trail: {
    front: `M130 106L246 111Q244 122 262 129L267 124L292 130L292 138
      Q352 157 410 140L431 134L437 132Q463 121 467 110H615V692H130Z`,
    rows: [
      [568,106,[243,469],[350,646],[252,546]],
      [630,166,[229,486],[333,661],[226,568]],
      [731,220,[209,501],[316,678],[207,585]],
      [842,304,[201,356,356,511],[296,495,495,693],[182,394,394,616]],
      [933,358,[187,330,381,522],[285,445,549,706],[149,312,471,641]],
      [1013,422,[189,320,398,535],[271,424,573,712],[125,289,513,668]],
      [1113,501,[215,340,427,554],[273,401,592,723],[118,254,545,683]],
      [1217,574,[239,355,451,570],[253,379,602,732],[104,222,563,701]],
      [1274,610,[245,365,454,581],[256,362,621,725],[95,202,583,695]],
      [1345,680,[253,371,459,589],[242,350,633,737],[84,188,598,699]],
    ],
  },
  fell: {
    front: `M70 101L244 105Q241 142 309 167Q350 181 394 186L402 198L435 194
      L439 190Q506 178 532 135H680V700H70Z`,
    rows: [
      [575,100,[242,537],[353,639],[250,544]],
      [609,193,[206,556],[333,660],[232,559]],
      [720,270,[173,586],[318,670],[216,579]],
      [844,392,[163,384,384,609],[290,495,495,699],[176,390,390,617]],
      [958,521,[131,338,428,627],[268,445,556,714],[128,318,496,651]],
      [1036,608,[130,325,450,641],[262,423,578,724],[116,286,529,677]],
      [1109,681,[112,301,472,658],[251,404,591,735],[105,259,550,690]],
    ],
  },
  kilt: {
    front: 'M37 79H158Q168 100 271 96L294 93Q325 89 336 78H440V430H37Z',
    rows: [
      [578,77,[157,336],[345,647],[246,549]],
      [668,124,[151,346],[334,660],[231,565]],
      [869,236,[99,391],[286,708],[174,620]],
      [1055,354,[48,430],[234,757],[102,689]],
      [1120,416,[24,450],[211,786],[77,727]],
    ],
  },
  abbey: {
    front: 'M75 100H285Q288 139 390 140Q475 139 489 111H694V698H75Z',
    // Continue the uninterrupted pleats beneath a tunic. The cord and
    // tassels only hang free if the waist is visible.
    tucked: [
      [556,405,[195,577],[342,651],[238,552]],
      [679,417,[193,580],[332,660],[229,569]],
      [867,440,[185,585],[284,708],[164,624]],
    ],
    rows: [
      [555,99,[287,489],[348,643],[249,543]],
      [651,170,[277,500],[334,659],[231,566]],
      [866,323,[225,550],[284,707],[165,623]],
      [1083,476,[171,600],[224,771],[80,703]],
      [1275,600,[117,655],[166,830],[18,775]],
      [1380,680,[78,690],[130,866],[-21,814]],
    ],
  },
  midnight: {
    front: 'M73 101H290Q308 123 382 125Q411 125 432 121L447 124Q467 117 475 105H689V700H73Z',
    tucked: [
      [579,343,[221,541],[342,651],[238,552]],
      [678,358,[214,547],[332,660],[229,569]],
      [869,399,[196,564],[284,708],[164,624]],
    ],
    rows: [
      [578,103,[291,476],[349,643],[249,542]],
      [659,162,[280,484],[333,659],[231,565]],
      [868,310,[235,528],[286,707],[166,623]],
      [1097,463,[167,591],[218,776],[85,704]],
      [1271,595,[91,664],[144,849],[2,798]],
      [1382,680,[39,723],[91,903],[-56,866]],
    ],
  },
};

async function material(id, path, drawing) {
  const name = id === 'roadwarden_boots'
    ? 'app/sources/iOS/RoadwardenAssets.xcassets/RoadwardenBoots.imageset/RoadwardenBoots.png'
    : 'app/sources/Shared/SkillAssets.xcassets/Items/Item_' + id + '.imageset/Item_' + id + '@3x.png';
  const art = await loadImage(name);
  const g = drawing(art.width, art.height);
  g.clip(new Path2D(path));
  g.drawImage(art, 0, 0);
  return g.canvas;
}

// Index the cuts by the height of the joint. Follow the original seams on
// both sides of the leg and keep every fold between them. The open back
// of the waistband has already been discarded in material().
function drape(fabric, pattern, two, drawing) {
  const g = drawing();
  const rows = pattern.rows;
  for (let r = 1; r < rows.length; ++r) {
    const a = rows[r-1], b = rows[r];
    // The first row of a forked section has the same centre on both sides.
    const fork = a[2].length === 4;
    for (let y = a[0]; y < b[0]; ++y) {
      const t = (y-a[0])/(b[0]-a[0]);
      const between = (u, v) => u + t * (v-u);
      const sy = between(a[1],b[1]);
      for (let i = 0; i < (fork ? 4 : 1); i += 2) {
        const seam = (j, k) => between(a[j][k], b[j][!fork && k === 1 ? b[j].length-1 : k]);
        const l = seam(2,i), r = seam(2,i+1);
        const x = seam(two ? 4 : 3,i), end = seam(two ? 4 : 3,i+1);
        const ratio = (end-x)/(r-l);
        const inset = fork ? Math.min(12, (seam(2,2)-seam(2,1))*.45) : 0;
        const marginL = i === 0 ? 24 : inset, marginR = fork && i === 0 ? inset : 24;
        const width = r - l + marginL + marginR;
        g.drawImage(fabric,l-marginL,sy,width,1,Math.round(x-marginL*ratio),y,Math.round((end+marginR*ratio))-Math.round(x-marginL*ratio),1);
      }
    }
  }
  return g;
}

// One physical boot in the inventory pair. Keep the fronts of the cuffs
// and the lacing. The back of the shoe goes behind the calf at the welt.
const footwear = {
  roadwarden_boots: {
    front: `M659 253Q674 241 693 231C733 278 1001 261 1129 212H1216V1230H298V1093
      L362 1050Q371 980 503 937Q569 920 611 890L675 805L721 705Q735 679 747 666
      Q728 626 733 606L713 553L733 517L703 477L701 411L665 399L672 288Z`,
    rows: [[1192,207,663,1147,238,386],[1251,420,666,1144,242,375],
      [1325,680,747,1081,256,349],[1418,913,550,1138,224,353],[1528,1222,330,1170,183,358]],
  },
  hobnailed_boots: {
    front: `M279 106Q296 119 331 113L402 101H424V436H163V369
      L180 353Q183 329 213 319L239 302L256 271L272 238L284 219L280 162L273 139L283 126Z`,
    rows: [[1192,101,278,402,244,382],[1262,168,279,397,246,369],
      [1347,244,272,386,250,353],[1424,315,205,400,216,350],[1528,425,168,408,189,351]],
  },
  tidewalker_boots: {
    front: `M440 210Q442 220 485 228L534 237L542 248L549 236L621 216L664 194
      H705V680H303V577L385 546L434 519L467 466L486 407L471 348L423 333L449 263Z`,
    rows: [[1180,190,439,666,240,387],[1257,303,434,670,238,379],
      [1332,422,481,652,254,359],[1421,522,433,664,221,352],[1528,668,339,677,180,357]],
  },
  fellrunners_studs: {
    front: `M429 315Q457 255 533 294L554 318Q568 317 583 354Q628 361 640 302
      L678 329L706 631H224V523L342 466
      L387 406L396 364Q383 349 412 332Z`,
    rows: [[1378,271,440,647,244,342],[1416,368,392,649,240,341],
      [1463,474,334,665,218,350],[1526,600,269,670,187,349]],
  },
  still_hour_slippers: {
    front: `M389 375L422 333L438 317Q439 371 464 368Q588 360 613 256H716V639H204V529
      L263 473L329 431Z`,
    rows: [[1366,255,441,611,258,332],[1415,365,399,658,241,344],
      [1472,491,254,682,197,350],[1525,608,224,689,189,349]],
  },
};

function shoePair(fabric, rows, two, drawing) {
  const g = drawing();
  const tall = rows[0][0] < 1200;
  for (const right of [false, true]) {
    let profile = rows;
    g.save();
    if (right) {
      g.translate(two ? 964 : 986,0);
      g.scale(-1,1);
    } else if (two) {
      // The raised heel in the braced stance shortens the shaft. Keep its
      // opening directly under the calf at the same height as the trouser cut.
      g.translate(-168,tall ? 0 : -40);
      if (tall) profile = rows.map(([y,...coordinates]) => [Math.round(y*.9+112),...coordinates]);
    }
    // The braced calf crosses the boot shaft at a wider angle.
    for (let r=1; r<profile.length; ++r) {
      const a = profile[r-1], b = profile[r];
      for (let y=a[0]; y<b[0]; ++y) {
        const at = j => a[j] + (b[j]-a[j]) * (y-a[0]) / (b[0]-a[0]);
        const sw = at(3)-at(2), w = at(5)-at(4);
        const taper = two ? (right ? 23 : 19)*Math.max(0,(1400-y)/200) : 0;
        // Extend past both sides so no heel, eyelet or lace is cropped.
        g.drawImage(fabric,at(2)-.35*sw,at(1),1.70*sw,1,at(4)+taper-.35*w,y,w*1.70,1);
      }
    }
    g.restore();
  }
  return g;
}

// The woven soles stop below the toes. The two branches of each thong
// run over the instep, casting a short shadow into the ball of the foot.
const sandals = {
  one: [
    ['M202 1502Q258 1533 307 1493Q334 1491 339 1477',
      'M242 1462Q260 1454 271 1486Q309 1455 337 1467'],
    ['M648 1478Q659 1496 687 1494Q736 1534 794 1505',
      'M651 1464Q680 1455 722 1486Q732 1456 756 1462'],
  ],
  two: [
    ['M28 1457Q74 1492 134 1448Q162 1449 178 1435',
      'M72 1419Q98 1416 103 1443Q143 1414 175 1423'],
    ['M622 1478Q632 1497 666 1491Q723 1535 787 1502',
      'M627 1461Q657 1453 695 1486Q706 1452 748 1468'],
  ],
};

function woven(pose, drawing) {
  const g = drawing();
  g.lineJoin = 'round';
  const stroke = (path,dy,w,colour) => {
    g.save();
    g.translate(0,dy);
    g.strokeStyle = colour;
    g.lineWidth = w;
    g.stroke(path);
    g.restore();
  };
  for (const [edge, leather] of sandals[pose]) {
    const path = new Path2D(edge);
    stroke(path,6,18,'#482714');
    stroke(path,5,13,'#ad7137');
    stroke(path,1,4,'#f2c878');
    g.setLineDash([5,5]);
    stroke(path,5,12,'#794324');
    stroke(path,3,7,'#dc9e4c');
    g.setLineDash([]);
    const strap = new Path2D(leather);
    stroke(strap,5,20,'#371b1190');
    stroke(strap,0,19,'#381c10');
    stroke(strap,-1,14,'#844622');
    stroke(strap,-4,8,'#a16034');
    stroke(strap,-7,2,'#edb168');
    g.setLineDash([4,4]);
    stroke(strap,-4,1.4,'#ffcd92');
    g.setLineDash([]);
  }
  return g;
}

module.exports = async function ({pose, paint, drawing, key, mask, shadow, p}) {
  const two = pose === 'two';
  const clothes = {};
  // The cloth hangs down between the legs. Remove the linen all the way
  // to its tip there, leaving the knees intact under the short hems.
  const short = two
    ? 'M267 607Q393 638 565 590L723 969L699 1036L537 1054L531 1118L273 1118L265 1034L113 1009L151 810Z'
    : 'M325 607Q496 633 604 607L666 590L706 859L762 960L749 1024L571 1024L565 1130H414L420 1025L305 1022L285 1050H234L278 863Z';
  const tuck = two
    ? 'M0 530H810V1236H585L542 1155H239L199 1220H0Z'
    : 'M135 530H850V1238H616L577 1152H402L361 1238H135Z';
  async function sew(id, pattern, kneeLength = false) {
    const cloth = await material(id, pattern.front, drawing);
    const full = drape(cloth, pattern, two, drawing);
    let under = full, belt;
    if (pattern.tucked) {
      const rows = [...pattern.tucked, ...pattern.rows.slice(3)];
      under = drape(cloth, {rows}, two, drawing);
      under.globalCompositeOperation = 'destination-in';
      under.drawImage(full.canvas,0,0);
      const band = drawing();
      const join = pattern.rows[3][0];
      band.drawImage(full.canvas,0,0,1024,join,0,0,1024,join);
      belt = paint(key(id)+'-belt', band);
    }
    const fit = {
      layer: paint(key(id), shadow(under,5)),
      belt,
      erase: mask(id, kneeLength ? short : p.linen),
    };
    if (!kneeLength && !id.endsWith('_skirt')) {
      const hem = drawing();
      hem.clip(new Path2D(tuck));
      hem.drawImage(under.canvas,0,0);
      fit.withTallBoots = paint(key(id) + '-tucked', shadow(hem,5));
    }
    clothes[id] = fit;
  }
  await sew('chain_leggings', patterns.chain);
  await sew('mile_eaters_leggings', patterns.trail);
  await sew('tidewalker_breeches', patterns.trail);
  await sew('fellrunners_breeches', patterns.fell, true);
  await sew('heather_kilt', patterns.kilt, true);
  await sew('abbey_robe_skirt', patterns.abbey);
  await sew('still_hour_skirt', patterns.midnight);

  const ankles = two ? 'M0 1390H272V1536H0Z M520 1430H878V1536H520Z'
    : 'M130 1430H872V1536H130Z';
  for (const [id, {front, rows}] of Object.entries(footwear)) {
    const shoe = await material(id, front, drawing);
    const pair = shoePair(shoe, rows, two, drawing);
    clothes[id] = {
      layer: paint(key(id),shadow(pair,-5)),
      erase: mask(id,id.endsWith('_boots') ? p.tallAnkles : ankles),
    };
  }
  clothes.rope_sandals = {layer: paint(key('rope_sandals'),woven(pose,drawing))};
  return clothes;
};
