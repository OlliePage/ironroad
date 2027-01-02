// Lined helmets and accessories for both travellers. Fit on the full master before exporting a layer.
// Each hood is traced around its own lining on a 280-unit inventory canvas.
// Its front seam and ties stay in front of the face, the lining behind it.
const {loadImage, Path2D} = require('@napi-rs/canvas');

const hood = {
  abbey_cowl: [165, 1.83, 1.97, 'M134 137C136 115 152 80 162 67Q176 53 184 71L201 125Q204 136 196 137Q178 145 168 162Q157 143 134 137Z'],
  still_hour_cowl: [159, 1.77, 1.94, 'M119 122Q141 64 166 73Q194 77 195 94L204 123L193 148L169 166Q131 158 119 122Z'],
  chain_coif: [117, 1.77, 1.68, 'M82 95C97 60 151 82 156 135Q162 171 120 185C111 161 80 167 82 153L85 128Z'],
  tidewalker_hood: [154, 1.61, 1.44, 'M111 151Q115 127 129 112C150 100 177 78 201 96Q213 104 206 122L194 165Q193 180 200 186L179 202L143 195Q114 182 111 151Z'],
};
hood.summit_hood = hood.tidewalker_hood;

// Coordinates relative to the crop around each registered head painting.
const armour = {
  leather_hood: ['rook-leather',
    'M15 0H362V256Q411 264 409 299Q353 370 238 382Q226 384 201 315Q176 381 154 382Q54 382 -5 312L-5 277L27 265Z',
    'M14 0H332V251L410 266L390 274C366 277 326 351 227 380L180 327Q146 375 134 389Q50 392 12 307L-8 286L14 270Z'],
  ironbound_headguard: ['rook-ironbound',
    'M42 0H305V249L256 244Q207 284 152 242L153 245L86 251Z',
    'M46 0H294V252L243 248L238 243Q212 288 143 249L138 252L60 255Z'],
  plate_helm: ['plate',
    'M88 0H312V231L263 230Q237 264 222 272L151 244L143 227H87Z',
    'M65 0H310V224L258 227L225 266L154 234L130 216L65 223Z'],
  blackiron_helm: ['blackiron',
    'M75 0H320V239L290 242L252 269L154 250L135 223H75Z',
    'M63 0H296V227L257 221L224 265L154 241L132 222H65Z'],
};

module.exports = async function ({id, pose, rook, inventory, paint, key, drawing, player = false}) {
  const layer = drawing();
  const two = pose === 'two';
  const x = two ? 175 : 300;
  const eyes = x + 195;
  if (armour[id]) {
    const [plate, onePath, twoPath] = armour[id];
    const name = player ? plate.replace(/^rook-/, '') : plate;
    const source = await loadImage('design/style/portrait-poses/armour/' + pose + '/' + name + '.png');
    layer.translate(x, 0);
    layer.clip(new Path2D(two ? twoPath : onePath));
    layer.drawImage(source, -x, 0);
    if (id === 'ironbound_headguard') {
      // Feather only the exposed neck, keeping the cheek plates sharp.
      const fade = layer.createLinearGradient(0, 236, 0, 258);
      fade.addColorStop(0, 'transparent');
      fade.addColorStop(1, '#000');
      layer.globalCompositeOperation = 'destination-out';
      layer.fillStyle = fade;
      layer.fillRect(two ? 145 : 157, 236, 97, 46);
    }
  } else {
    const item = await loadImage(inventory);
    if (hood[id]) {
      const [centre, sx, sy, opening] = hood[id];
      const ox = eyes - centre * sx, oy = 9 - 34 * sy;
      if (id === 'abbey_cowl') {
        // Bring the left fold back towards the shoulder on the front view.
        layer.translate(eyes, 150);
        layer.rotate(-.11);
        layer.translate(-eyes, -150);
      }
      layer.translate(ox, oy);
      layer.scale(sx, sy);
      layer.drawImage(item, 0, 0, 280, 280);
      layer.clip(new Path2D(opening));
      layer.resetTransform();
      layer.drawImage(rook, 0, 0);
      // The hood casts a soft shadow around the temple and under the brim.
      const shade = layer.createRadialGradient(eyes, 181, 48, eyes, 181, 104);
      shade.addColorStop(0, 'rgba(24,12,9,0)');
      shade.addColorStop(1, 'rgba(24,12,9,.73)');
      layer.fillStyle = shade;
      layer.fillRect(eyes - 160, 0, 320, 310);
    } else if (id === 'fellrunners_cap') {
      layer.save();
      layer.translate(x, 0);
      layer.clip(new Path2D('M103 91H285V224H69V159L92 136Z'));
      layer.drawImage(rook, -x, 0);
      layer.restore();
      layer.translate(eyes - 148, -38);
      layer.scale(1.06, .93);
      layer.clip(new Path2D('M0 0H280V233H181L199 177Q147 185 112 186L78 180Q35 185 36 214H0Z'));
      layer.drawImage(item, 0, 0, 280, 280);
    } else {
      layer.translate(eyes, two ? 164 : 160);
      layer.rotate(two ? -.23 : -.15);
      if (id === 'night_divers_goggles') {
        layer.rotate(two ? .05 : -.03);
        layer.translate(two ? 7 : 11,two ? -9 : -5);
        layer.scale(.79, .67);
        layer.translate(-112, -159);
        layer.clip(new Path2D('M27 128L62 110L99 137L172 117L196 119Q207 133 219 149L206 162V225H27Z'));
        layer.drawImage(item, 0, 0, 280, 280);
      } else if (id === 'willow_wreath' || id === 'gilded_laurel') {
        layer.scale(1.02, .65);
        layer.translate(-140, -284);
        layer.clip(new Path2D('M12 72L91 100L110 170L201 141L227 58H274V232H12Z'));
        layer.drawImage(item, 0, 0, 280, 280);
      } else throw Error('Missing Rook head fit for ' + id);
    }
  }
  return {layer: paint(player ? key : key + '-Rook', layer, .78)};
};
