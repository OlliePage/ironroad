// Package whole paintings for all three app targets and draw the two README plates.
// Run from the repo root after installing the locked wardrobe dependencies.
const fs = require('node:fs');
const assert = require('node:assert/strict');
const { createCanvas, loadImage, GlobalFonts } = require('@napi-rs/canvas');
const catalog = 'app/sources/watchOS/WatchArt.xcassets';
const output = 'docs/images/brochure';
const builds = [1, 20, 40, 60, 80, 99, 'Upper', 'Lower'];
const check = process.argv.includes('--check');

function save(file, bytes) {
  if (check) {
    assert(fs.readFileSync(file).equals(bytes), 'Out of date: ' + file);
  } else {
    fs.mkdirSync(require('node:path').dirname(file), { recursive: true });
    fs.writeFileSync(file, bytes);
  }
}

function asset(name, bytes) {
  const path = catalog + '/' + name + '.imageset/';
  const images = [{ filename: name + '.png', idiom: 'universal', scale: '1x' }];
  const info = { author: 'xcode', version: 1 };
  save(path + name + '.png', bytes);
  save(path + 'Contents.json', Buffer.from(JSON.stringify({ images, info }, null, 2) + '\n'));
}

function plate(figures, mixed) {
  const width = mixed ? 848 : 1860;
  const page = createCanvas(width, mixed ? 638 : 590);
  const ctx = page.getContext('2d');
  const light = ctx.createRadialGradient(width / 2, 300, 0, width / 2, 300, width * 0.63);
  light.addColorStop(0, '#36271c');
  light.addColorStop(1, '#130f0c');
  ctx.fillStyle = light;
  ctx.fillRect(0, 0, width, page.height);
  ctx.font = '42px Ironroad';
  ctx.textAlign = 'center';
  figures.forEach((figure, i) => {
    const x = (i + 0.5) * width / figures.length;
    ctx.fillStyle = '#0e0a0888';
    ctx.beginPath();
    ctx.ellipse(x, 489, 108, 8, 0, 0, Math.PI * 2);
    ctx.fill();
    ctx.drawImage(figure, x - figure.width / 2, 14);
    ctx.fillStyle = '#f3cc80';
    if (!mixed) ctx.fillText('Level ' + builds[i], x, 552);
    else {
      ctx.fillText('Upper body ' + (i ? 20 : 80), x, 548);
      ctx.fillStyle = '#eadac4';
      ctx.fillText('Legs ' + (i ? 80 : 20), x, 594);
    }
  });
  save(output + (mixed ? '/mixed.jpg' : '/growth.jpg'), page.toBuffer('image/jpeg', 95));
}

async function main() {
  const sheet = await loadImage('design/concepts/character/2026-12-30-front/growth.png');
  assert(sheet.width === 1536 && sheet.height === 1024);
  assert(GlobalFonts.registerFromPath('app/sources/Shared/Fonts/runescape_uf.ttf', 'Ironroad'));
  const figures = builds.map((build, i) => {
    const canvas = createCanvas(312, 488);
    const ctx = canvas.getContext('2d');
    const centre = [192, 576, 946, 1329, 192, 576, 960, 1344][i];
    ctx.drawImage(sheet, centre - 156, Math.floor(i / 4) * 512 + 10, 312, 488, 0, 0, 312, 488);
    const image = ctx.getImageData(0, 0, 312, 488);
    const pixels = image.data;
    let area = 0;
    for (let p = 0; p < pixels.length / 4; p++) {
      // Remove the study's translucent backing, keeping a soft silhouette.
      const alpha = p * 4 + 3;
      // Keep the original soft outline through coverage 17. Scaling
      // that edge as well as the skin adds a pixel to the level 40 arm
      // that disappears at 60. The wrist interiors start at coverage 20.
      const coverage = pixels[alpha] - 223;
      const edge = 17 * 255 / 31;
      pixels[alpha] = coverage <= 17 ? coverage * 255 / 31
        : edge + (coverage - 17) * (255 - edge) / (20 - 17);
      if (pixels[alpha] < 64) continue;
      assert(p % 312 > 0 && p % 312 < 311 && p >= 312 && p < 487 * 312, 'Cropped ' + build);
      area++;
    }
    assert(area > 20000);
    // At wrist height the three solid spans are arm, waist, arm.
    const spans = Array.from({ length: 312 }, (_, x) =>
      pixels[(230 * 312 + x) * 4 + 3] === 255 ? '#' : ' ').join('').match(/#{10,}/g);
    assert(spans?.length === 3, 'Light through the wrists or waist on build ' + build);
    // The growth study has two white flecks between the curled fingers.
    // Restore the crease, leaving the knuckles and alpha edge untouched.
    const [left, right, row] = [[81, 226, 258], [81, 228, 258], [81, 230, 259], [82, 230, 259],
      [77, 235, 264], [59, 250, 266], [78, 235, 264], [77, 236, 264]][i];
    for (const x of [left, right]) {
      for (let v = row - 2; v <= row + 2; v++) {
        for (let u = x - 2; u <= x + 2; u++) {
          const offset = (v * 312 + u) * 4;
          if (pixels[offset + 2] < 75) continue;
          const depth = Math.min(1, (pixels[offset + 2] - 75) / 55);
          for (const [c, tone] of [87, 46, 31].entries()) {
            pixels[offset + c] += (tone - pixels[offset + c]) * depth;
          }
        }
      }
    }
    ctx.putImageData(image, 0, 0);
    asset('TravellerFront' + build, canvas.toBuffer('image/png'));
    return canvas;
  });
  // The widget only bundles WatchArt, so give it the same item badge as the app.
  asset('FrontBarbell', fs.readFileSync('app/sources/Shared/SkillAssets.xcassets/EquipmentIronboundBarbell.imageset/EquipmentIronboundBarbell@3x.png'));
  plate(figures.slice(0, 6), false);
  plate(figures.slice(6), true);
}
main().catch(error => { console.error(error); process.exitCode = 1; });
