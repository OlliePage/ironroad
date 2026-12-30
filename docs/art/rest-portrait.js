// The app checks RestPortrait before it asks the wardrobe for separate layers.
// Use the same artwork, placement and garment boundaries in both review pages.
const restPicture = (() => {
  const loaded = new Map();
  function image(name) {
    if (!loaded.has(name)) {
      const img = new Image();
      const catalog = name === 'RestStretch' || name === 'RestIron'
        ? 'iOS/TrainAssets' : 'Shared/TrainRoad';
      img.src = '../../app/sources/' + catalog + '.xcassets/' + name + '.imageset/' + name + '.png';
      loaded.set(name, img.decode().then(() => img));
    }
    return loaded.get(name);
  }
  async function seated(kit) {
    const plain = await image('RestSeated');
    if (!kit.body && !kit.legs && !kit.feet) return plain;
    const fitted = await image('RestFitted');
    const canvas = document.createElement('canvas');
    canvas.width = 1086;
    canvas.height = 1448;
    const g = canvas.getContext('2d');
    g.drawImage(kit.legs ? fitted : plain, 0, 0);
    function replace(path, source) {
      g.save();
      g.clip(new Path2D(path));
      g.globalCompositeOperation = 'copy';
      g.drawImage(source, 0, 0);
      g.restore();
    }
    if (!!kit.body !== !!kit.legs) {
      replace('M0 0H1086V690H980L954 688Q900 698 840 708L789 716L735 706L678 697Q650 696 619 709L535 698L424 718L356 714L299 678L166 651L0 647Z', kit.body ? fitted : plain);
    }
    if (!!kit.feet !== !!kit.legs) {
      replace('M0 1041H100L255 1058L329 1100L378 1105Q470 1116 594 1103L707 1140L815 1190L956 1310L1086 1327V1448H0Z', kit.feet ? fitted : plain);
    }
    if (kit.body) replace('M0 0H1086V265H625Q542 296 462 379L310 416H0Z', plain);
    return canvas;
  }
  function portrait(pose, kit) {
    if (!pose.startsWith('RestRoad')) return null;
    const wide = pose.startsWith('RestRoadWide');
    if (pose.endsWith('Standing')) {
      if (Object.keys(kit).length) return null;
      const h = wide ? 115 : 87;
      return { box: [wide ? 255 : 88, wide ? 138 : 151, h * 992/1586, h], load: () => image('RestStretch') };
    }
    const available = {body:'plate_cuirass', legs:'leather_leggings', feet:'wooden_heeled_boots'};
    if (Object.keys(kit).some(slot => available[slot] !== kit[slot])) return null;
    const w = wide ? 65 : 50.5;
    return { box: [wide ? 291 : 141.1, wide ? 154 : 156.05, w, w * 4/3], load: () => seated(kit) };
  }
  return { portrait, image };
})();

// Fixed review loads with the same sheet regions and anchors as RestIron.swift.
function drawWeights(sheet, wide, lift) {
  const canvas = document.createElement('canvas');
  canvas.width = (wide ? 398 : 201)*6;
  canvas.height = (wide ? 278 : 300)*6;
  const g = canvas.getContext('2d');
  g.scale(6, 6);
  g.shadowColor = '#210e0999';
  g.shadowBlur = 14;
  g.shadowOffsetY = 6;
  if (lift === 'Dumbbells') {
    g.translate(wide ? 205 : 106, wide ? 229 : 243);
    if (wide) g.scale(1.11, 1.11);
    for (const [x,y,angle,size] of [[-17.4,-3.1,-0.194,0.94],[18.72,4.58,0.13,1.057]]) {
      g.save();
      g.translate(x,y);
      g.rotate(angle);
      g.scale(size,size);
      g.drawImage(sheet,773,488,688,412,-17.3,-10.37,34.6,20.74);
      g.restore();
    }
  } else {
    g.translate(wide ? 207 : 110, wide ? 244 : 255.3);
    g.rotate(-0.073);
    if (wide) g.scale(1.1,1.1);
    g.drawImage(sheet,50,166,1436,53,-72,-16,144,5.3);
    for (const side of [-1,1]) {
      const discs = [[51.125,9.5,26.8,'#547aae88'],[56.37,7.35,20.3,'#5c926a88']];
      for (const [x,w,h,colour] of side < 0 ? discs : discs.reverse()) {
        g.drawImage(sheet,136,386,180,544,side*x-w/2,-13.4-h/2,w,h);
        g.fillStyle=colour;
        g.fillRect(side*x+w*0.18,-13.4-h*0.42,w*0.12,h*0.84);
      }
    }
    g.drawImage(sheet,50,166,143,53,-72,-16,14,5.3);
    g.drawImage(sheet,767,166,422,53,0,-16,49,5.3);
  }
  return canvas;
}
