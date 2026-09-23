// The Armoury's one art treatment (Ollie, 23 September: souls-like crossed with old-school
// RuneScape, for adult players; muted colour, never glossy). Every concept icon is rendered small,
// graded towards the game's own equipment glyphs (earthy muted colour, crushed highlights, light
// falling away to the lower right) and given their one-pixel dark outline and drop shadow.
// The SVG sources stay the drawings; this is how they are shown.
const PIXEL = { size: 56, supersample: 4, alphaCut: 0.5, saturation: 0.68, levels: 10 };

function hsl(r, g, b) {
  const max = Math.max(r, g, b), min = Math.min(r, g, b), l = (max + min) / 2;
  if (max === min) return [0, 0, l];
  const d = max - min, s = l > 0.5 ? d / (2 - max - min) : d / (max + min);
  const h = max === r ? (g - b) / d + (g < b ? 6 : 0) : max === g ? (b - r) / d + 2 : (r - g) / d + 4;
  return [h / 6, s, l];
}
function rgb(h, s, l) {
  if (!s) return [l, l, l];
  const q = l < 0.5 ? l * (1 + s) : l + s - l * s, p = 2 * l - q;
  const f = t => { t = (t + 1) % 1; return t < 1 / 6 ? p + (q - p) * 6 * t : t < 1 / 2 ? q : t < 2 / 3 ? p + (q - p) * (2 / 3 - t) * 6 : p; };
  return [f(h + 1 / 3), f(h), f(h - 1 / 3)];
}

async function pixelIcon(svgMarkup, seed) {
  const { size, supersample, alphaCut, saturation, levels } = PIXEL;
  const big = size * supersample;
  const img = new Image();
  img.src = "data:image/svg+xml;charset=utf-8," + encodeURIComponent(svgMarkup.replace("<svg ", `<svg width="${big}" height="${big}" `));
  await img.decode();
  const c1 = document.createElement("canvas"); c1.width = c1.height = big;
  const x1 = c1.getContext("2d"); x1.drawImage(img, 0, 0, big, big);
  const src = x1.getImageData(0, 0, big, big).data;

  // Box-downsample, weighting colour by coverage, then cut the soft edges to hard pixels.
  const out = new Float32Array(size * size * 4);
  for (let y = 0; y < size; y++) for (let x = 0; x < size; x++) {
    let r = 0, g = 0, b = 0, a = 0;
    for (let j = 0; j < supersample; j++) for (let i = 0; i < supersample; i++) {
      const k = ((y * supersample + j) * big + x * supersample + i) * 4, w = src[k + 3] / 255;
      r += src[k] * w; g += src[k + 1] * w; b += src[k + 2] * w; a += w;
    }
    const o = (y * size + x) * 4, n = supersample * supersample;
    if (a / n < alphaCut) continue;
    out[o] = r / a / 255; out[o + 1] = g / a / 255; out[o + 2] = b / a / 255; out[o + 3] = 1;
  }

  // Grade: keep the colour but take the gloss out. Mute and earth every hue a little (a pull
  // towards dull olive), crush the highlights, band the light into a few steps, add grime.
  let s = seed >>> 0;
  const rand = () => ((s = (s * 1664525 + 1013904223) >>> 0) / 4294967296);
  for (let p = 0; p < size * size; p++) {
    const o = p * 4; if (!out[o + 3]) continue;
    let [h, sat, l] = hsl(out[o], out[o + 1], out[o + 2]);
    sat = Math.min(sat * saturation, 0.5);
    const olive = 0.14; h = h + ((((olive - h) % 1) + 1.5) % 1 - 0.5) * 0.1;
    l = 0.07 + 0.66 * Math.pow(l, 1.1);
    // Light from the upper left, falling away across the object, so nothing looks evenly lit.
    const x = p % size, y = (p / size) | 0;
    l *= 1.1 - 0.34 * ((x + y) / (2 * size));
    // Strong, bright colours (gold, honey, heather) are held down so they read as tarnished.
    if (sat > 0.3 && l > 0.5) l = 0.5 + (l - 0.5) * 0.5;
    l = Math.round(l * levels) / levels;
    l = Math.max(0.05, Math.min(0.72, l + (rand() - 0.5) * 0.035));
    const [r, g, b] = rgb(h, sat, l);
    out[o] = r; out[o + 1] = g; out[o + 2] = b;
  }

  // Outline and drop shadow, as the game's glyphs have them.
  const solid = (x, y) => x >= 0 && y >= 0 && x < size && y < size && out[(y * size + x) * 4 + 3] === 1;
  const c2 = document.createElement("canvas"); c2.width = c2.height = size;
  const x2 = c2.getContext("2d"), px = x2.createImageData(size, size), d = px.data;
  for (let y = 0; y < size; y++) for (let x = 0; x < size; x++) {
    const o = (y * size + x) * 4;
    if (solid(x, y)) {
      // Darken the pixel just inside the outline so the silhouette reads heavy, like the glyphs.
      const rim = !solid(x - 1, y) || !solid(x + 1, y) || !solid(x, y - 1) || !solid(x, y + 1) ? 0.72 : 1;
      d[o] = out[o] * 255 * rim; d[o + 1] = out[o + 1] * 255 * rim; d[o + 2] = out[o + 2] * 255 * rim; d[o + 3] = 255;
    } else if (solid(x - 1, y) || solid(x + 1, y) || solid(x, y - 1) || solid(x, y + 1)) {
      d[o] = 12; d[o + 1] = 11; d[o + 2] = 8; d[o + 3] = 255;
    } else if (solid(x - 2, y - 2) || solid(x - 1, y - 2) || solid(x - 2, y - 1)) {
      d[o] = 0; d[o + 1] = 0; d[o + 2] = 0; d[o + 3] = 90;
    }
  }
  x2.putImageData(px, 0, 0);
  return c2;
}
