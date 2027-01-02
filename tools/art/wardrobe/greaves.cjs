// Waist, knee, ankle and instep fittings. The same trousers have one hanging
// hem and another tucked into tall boots. Sabatons keep their own buckled
// collars until the pointed greave overlaps them. All paths use the registered
// armour coordinates, preserving the different angles of the two feet.
const {ImageData, Path2D} = require('@napi-rs/canvas');
const {painting} = require('./armour.cjs');

const profiles = {
  one: {
    // Leave a margin at both fists between the hand and the cut of the hip.
    linen: 'M325 609Q496 635 603 606L670 587L703 867L777 906L824 1290H154L215 906L282 867Z',
    calf: 'M140 1250H824V1368H140Z',
    belt: `M333 605Q354 595 389 608L442 611Q452 597 542 605L614 607L663 590
      L651 684Q626 699 573 710Q564 714 562 698L544 703L531 709
      L455 709L429 700Q426 714 418 711Q377 704 350 687Z`,
    upper: 'M332 648Q510 713 658 642L710 846L773 986H203L276 846Z',
    tassets: 'M335 649L353 651L392 656Q500 693 609 654L644 646L709 847L747 906L784 1090H191L261 890L283 802Z',
    darkTassets: 'M335 649L348 650L409 656L426 658L503 685L575 655L597 657L645 649L710 843L754 915L805 1090H195L257 894L285 800Z',
    ankles: 'M119 1352H900V1536H119Z',
    tallAnkles: 'M115 1237H870V1536H115Z',
    // Follow the very top of the leather boot, just above the double stitch.
    wood: `M181 1184L247 1209Q251 1225 286 1231Q350 1234 374 1218L414 1210L428 1536H135Z
      M571 1214L608 1217Q625 1234 694 1231Q728 1231 736 1217L737 1204L778 1207L860 1536H571Z`,
    hem: 'M120 930H855V1282L726 1322Q669 1344 623 1345L464 1373L355 1342Q307 1341 257 1326L120 1308Z',
    leatherHem: `M162 930H863V1186L739 1213Q729 1234 695 1233Q625 1236 605 1219
      L509 1225L376 1220Q350 1236 286 1233Q252 1228 244 1211L160 1201Z`,
    // Ankles drawn on the quilted painting where the boots are short.
    collar: `M149 1306L257 1324Q338 1350 359 1336L421 1331V1398L324 1403L258 1391H149Z
      M564 1338L625 1342Q654 1351 729 1324L775 1317V1391L725 1391L663 1403L564 1400Z`,
    ankleJoint: `M175 1392L256 1387L326 1396L371 1392V1536H175Z
      M581 1393L663 1396L728 1387H830V1536H581Z`,
    lowTrim: [
      'M251 1326L331 1345L327 1391L253 1382', 'M326 1344L351 1337',
      'M729 1328L660 1347L661 1391L728 1381', 'M659 1346L631 1342',
    ],
    instep: 'M191 1395L252 1403Q298 1358 351 1407L399 1391V1536H151Z M589 1399L641 1409Q694 1357 739 1406L793 1390L879 1536H555Z',
    shin: 'M170 932H808V1395L737 1406Q694 1357 641 1409L510 1420L350 1407Q296 1358 252 1403L166 1395Z',
    shortShin: 'M171 927H820V1180L711 1205L677 1243L611 1211L485 1218L381 1204L313 1242L267 1204L171 1191Z',
    // Keep the original Blackiron poleyn and its gold-edged lames intact.
    // The long shin tucks under the collar between the two sets of rivets.
    darkShin: 'M171 927H820V1240H621Q609 1204 586 1171H405Q378 1198 359 1240H171Z',
  },
  two: {
    // Only the linen below the belt is stripped away. The near fist keeps
    // the painted hollow between thumb and waist.
    linen: 'M268 607Q393 638 562 597L717 1041L768 1253H41L114 938L220 732Z',
    calf: 'M0 1240H795V1344H0Z',
    belt: `M251 608L279 610L329 611Q376 593 454 608L510 606L554 593
      L553 682Q512 702 478 711Q466 713 462 698L436 709L355 710L336 705Q331 717 322 713L251 693Z`,
    upper: 'M218 748Q251 734 279 688L555 660L797 1006H60Z',
    tassets: 'M192 748Q221 738 249 723Q284 703 284 651L396 688L552 650L766 896L824 1078H40Z',
    darkTassets: 'M163 762L214 740Q275 705 283 654L312 661L331 660L397 689L479 658L504 665L552 649L773 918L821 1063H22Z',
    ankles: 'M0 1321H303V1536H0Z M479 1343H870V1536H479Z',
    tallAnkles: 'M0 1233H906V1536H0Z',
    wood: `M45 1175L111 1187L111 1200Q154 1221 225 1202L230 1188L272 1198L222 1536H0Z
      M491 1204L557 1214Q589 1238 694 1211L699 1197L748 1180L827 1536H525Z`,
    hem: 'M0 871H823V1298L705 1317Q667 1351 602 1321L505 1333L290 1310L202 1293Q173 1325 89 1290L0 1294Z',
    leatherHem: 'M0 850H799V1173L695 1208Q650 1237 552 1224L338 1220L229 1208Q148 1226 96 1197L0 1183Z',
    collar: `M0 1275L96 1289Q139 1317 179 1306L203 1292L240 1297V1371L164 1381L99 1363H0Z
      M541 1317L606 1321Q669 1349 705 1316L756 1315V1399L675 1403L611 1392L541 1390Z`,
    ankleJoint: `M0 1357L96 1357L165 1373L226 1363V1536H0Z
      M541 1386H611L675 1396L753 1390L830 1536H541Z`,
    lowTrim: [
      'M93 1294Q128 1310 170 1310L164 1369L95 1352', 'M172 1312L202 1299',
      'M603 1325Q642 1335 685 1336L687 1391Q649 1397 610 1381', 'M687 1336L710 1322',
    ],
    instep: 'M0 1350L88 1371Q123 1331 176 1381L211 1373L220 1536H0Z M555 1384L619 1409Q670 1352 718 1401L772 1390L857 1536H566Z',
    shin: 'M0 923H803V1393L718 1401Q670 1352 619 1409L372 1411L176 1381Q123 1331 88 1371L0 1350Z',
    shortShin: 'M38 917H808V1197L692 1201L653 1242L591 1217L548 1176L383 1189L218 1193L149 1233L104 1202L31 1199Z',
    darkShin: 'M38 917H808V1238H585Q565 1194 539 1156H250L199 1222H38Z',
  },
};

module.exports = async function ({pose, paint, drawing, source}) {
  const two = pose === 'two';
  const p = profiles[pose];
  const key = id => 'kit/' + pose + '-' + id;

  function trim(g, canvas, path) {
    g.save();
    g.clip(new Path2D(path));
    g.drawImage(canvas, 0, 0);
    g.restore();
  }

  function mask(id, path) {
    const g = drawing();
    g.fill(new Path2D(path));
    return paint(key(id) + '-cut', g);
  }

  async function plate(name) {
    const {pixels} = await painting(pose, name);
    const g = drawing();
    g.putImageData(new ImageData(new Uint8ClampedArray(pixels.buffer), 1024, 1536), 0, 0);
    return g.canvas;
  }

  // Keep the contact shadow on the receiving skin. The back of the
  // calf and the space between the feet remain transparent.
  function shadow(layer, offset) {
    const g = drawing();
    g.drawImage(layer.canvas, 0, offset);
    g.globalCompositeOperation = 'source-in';
    g.fillStyle = 'rgba(38,18,8,.52)';
    g.fillRect(0, 0, 1024, 1536);
    g.globalCompositeOperation = 'destination-in';
    g.drawImage(source, 0, 0);
    const out = drawing();
    out.filter = 'blur(3px)';
    out.drawImage(g.canvas, 0, 0);
    out.filter = 'none';
    out.drawImage(layer.canvas, 0, 0);
    return out;
  }

  const harness = await plate('ironbound');
  const quilt = await plate('boots-23');
  const short = await plate('boots-32');
  const metal = await plate('plate');
  const dark = await plate('blackiron');

  // Complete the waistband that normally disappears under the cuirass.
  // The thumb is in front of the belt on the guard painting. Continue the
  // leather underneath from the exposed return on the opposite side.
  const waist = drawing();
  trim(waist, harness, p.belt);
  if (two) {
    waist.save();
    waist.clip(new Path2D('M238 624L280 622L281 699L248 702Z'));
    waist.translate(799, 0);
    waist.scale(-1, 1);
    waist.drawImage(harness, 0, 0);
    waist.restore();
  }

  // The metal cuirasses have their own pointed faulds over the waistband.
  // Keep the freestanding buckle separate so it cannot jut out below them.
  const belt = paint(key('greaves-belt'), shadow(waist, 5));

  function upper(canvas, path) {
    const g = drawing();
    if (canvas !== harness) {
      // A short mail hauberk ends above the point of a metal cuirass.
      // Return the upper edge of the fauld under its hem as well.
      trim(g, canvas, two
        ? 'M273 617L530 606L553 662L397 701L279 662Z'
        : 'M369 608H625L647 651L500 692L346 652Z');
    }
    if (two) {
      // The low hand hides the far hip in each of the masters.
      g.save();
      g.clip(new Path2D('M250 670L295 663L284 738L220 753Z'));
      g.translate(790, 0);
      g.scale(-1, 1);
      g.drawImage(canvas, 0, 0);
      g.restore();
    }
    trim(g, canvas, path);
    if (canvas === harness) {
      // The straps of the harness hide the top of the linen. Continue the
      // fly and folds underneath a narrower hem, keeping the buckle separate.
      const start = two ? 748 : 730;
      const [left, right] = two ? [218,581] : [332,663];
      const [inside, outside] = two ? [263,531] : [365,627];
      const fold = drawing();
      for (let y = 614; y < start; ++y) {
        const t = (start-y) / (start-614);
        const x = left + (inside-left)*t;
        const w = right - x + (outside-right)*t;
        // Carry the side seams back to the belt along the same taper.
        // Keep every painted fold below the join at its native scale.
        const edge = (two ? 26 : 16)*t;
        fold.drawImage(g.canvas,left-edge,start+Math.floor(46*t),right-left+2*edge,1,x,y,w,1);
      }
      g.clearRect(0,0,1024,start);
      g.drawImage(fold.canvas,0,0);
    }
    return g;
  }

  function trousers(id, body, top, shins, lower, shortLegs, trimmed) {
    const g = upper(body, top);
    const tucked = drawing();
    tucked.drawImage(g.canvas, 0, 0);
    trim(g, shins, lower);
    trim(tucked, shortLegs, trimmed);
    return {
      layer: paint(key(id), shadow(g, 5)),
      belt,
      erase: mask(id, body === harness ? p.linen : p.linen + ' ' + p.calf),
      withTallBoots: paint(key(id) + '-tucked', shadow(tucked, 5)),
    };
  }

  function wooden() {
    const g = drawing();
    trim(g, harness, p.wood);
    return {
      layer: paint(key('wooden_heeled_boots'), shadow(g, -5)),
      erase: mask('wooden_heeled_boots', p.tallAnkles),
    };
  }

  // The short articulated cuff is drawn on the Plate sitting. Both smiths
  // use this joint. Retain all engraved wear and relief, darken the steel
  // and pick out only the bevels for Blackiron.
  function darkSteel(canvas, trimPaths) {
    const g = drawing();
    g.drawImage(canvas, 0, 0);
    const band = drawing();
    band.lineJoin = 'round';
    band.lineWidth = 9;
    for (const path of trimPaths) band.stroke(new Path2D(path));
    const gilding = band.getImageData(0, 1275, 1024, 130).data;
    const strip = g.getImageData(0, 1275, 1024, 130);
    const rgba = strip.data;
    for (let i = 0; i < rgba.length; i += 4) {
      if (!rgba[i+3]) continue;
      const gilt = gilding[i+3] / 255;
      const light = rgba[i], shine = Math.pow(light / 255, 4);
      rgba[i] = (light * .59 + shine * 102) * (1-gilt) + (light + 34) * gilt;
      rgba[i+1] = (rgba[i+1] * .61 + shine * 88) * (1-gilt) + (light * .72 + shine * 40) * gilt;
      rgba[i+2] = (rgba[i+2] * .72 + shine * 65) * (1-gilt) + (light * .4 + shine * 59) * gilt;
    }
    g.putImageData(strip, 0, 1275);
    return g.canvas;
  }

  function sabatons(id, standalone, armoured) {
    const low = drawing();
    // A buckle sits behind the first articulated plate. Changing trousers
    // only hides that buckle. The toe cap, heel and sole never change.
    trim(low, standalone, p.collar);
    trim(low, armoured, p.ankleJoint);
    const toe = drawing();
    trim(toe, armoured, p.instep);
    return {
      layer: paint(key(id), shadow(low, -5)),
      erase: mask(id, p.ankles),
      withGreaves: paint(key(id) + '-instep', toe),
    };
  }

  return {
    ...await require('./lower-tailoring.cjs')({pose, paint, drawing, key, mask, shadow, p}),
    quilted_knee_wraps: trousers('quilted_knee_wraps', harness, p.upper, quilt, p.hem, harness, p.leatherHem),
    wooden_heeled_boots: wooden(),
    plate_greaves: trousers('plate_greaves', metal, p.tassets, metal, p.shin, short, p.shortShin),
    blackiron_greaves: trousers('blackiron_greaves', dark, p.darkTassets, dark, p.shin, dark, p.darkShin),
    plate_sabatons: sabatons('plate_sabatons', quilt, metal),
    blackiron_sabatons: sabatons('blackiron_sabatons', darkSteel(quilt, p.lowTrim), dark),
  };
};
