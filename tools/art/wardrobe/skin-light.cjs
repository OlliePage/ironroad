// Re-light once the limbs have turned. Sample the silhouette at several
// distances so the light stays broad and high on the left in screen space.
// No previous frame, background colour or wardrobe choice enters the result.
const exposed = new Set(['torso', 'arm', 'grip', 'thigh', 'shin', 'calf', 'foot']);

// The forearm painting has its own dark outline. Where it overlaps the
// upper arm, mix the crease with the skin beneath it. Keep the outer ink.
function joinElbow(ctx, elbow, forearm) {
  const { a, d, e, f } = ctx.getTransform();
  const r = Math.ceil(25 * Math.abs(a));
  const x = Math.round(elbow[0] * a + e) - r;
  const y = Math.round(elbow[1] * d + f) - r;
  const upper = ctx.getImageData(x, y, 2 * r, 2 * r).data;
  forearm();
  const joint = ctx.getImageData(x, y, 2 * r, 2 * r);
  const data = joint.data;
  for (let k = 0; k < data.length; k += 4) {
    if (!upper[k + 3] || data[k] >= upper[k]) continue;
    const mix = (upper[k + 3] / 255) * Math.max(0, 0.8 - data[k] / 200);
    for (let c = k; c < k + 3; c++) data[c] += mix * (upper[c] - data[c]);
  }
  ctx.putImageData(joint, x, y);
}

function lightSkin(ctx, job, frame) {
  const { layer, width, height, picture } = job;
  const part = layer.replace(/^(near|far)-/, '');
  if (job.worn || !exposed.has(part)) return;
  const far = layer.startsWith('far-');
  const scale = picture.startsWith('RestRoadWide') ? 1.9 : picture.startsWith('RestRoadTall') ? 1.4 : 1;
  const x = frame * width;
  const pixels = ctx.getImageData(x, 0, width, height);
  const data = pixels.data;
  const radius = (part === 'foot' || part === 'grip' ? 13 : part === 'torso' ? 33 : 24) * scale;
  const taps = [];
  for (let n = 1; n <= 12; n++) {
    const d = Math.round((radius * n) / 12);
    taps.push([4 * d, 4 * width * d]);
  }
  for (let k = 0; k < data.length; k += 4) {
    const r = data[k],
      g = data[k + 1],
      b = data[k + 2];
    if (!data[k + 3] || r <= g || g < b) continue;
    // Legs are enlarged more than the torso in the atlas. Keep a fine
    // outer contour and turn the rest of the heavy ink into form shadow.
    if ((part === 'shin' || part === 'thigh') && r < 105 && picture !== 'TrainRideTurn') {
      const inner = Math.min(data[k - 1], data[k + 7], data[k + 3 - 4 * width], data[k + 3 + 4 * width]);
      if (inner > 160) {
        const fill = (105 - r) * (far ? 0.55 : 0.83);
        data[k] += fill;
        data[k + 1] += fill * 0.54;
        data[k + 2] += fill * 0.31;
      }
    }
    const column = (k / 4) % width;
    let dx = 0,
      dy = 0;
    // Less coverage to the left or above means the surface faces the sun.
    for (const [u, v] of taps) {
      dx += (column + u / 4 < width ? data[k + 3 + u] : 0) - (column >= u / 4 ? data[k + 3 - u] : 0);
      dy += (data[k + 3 + v] || 0) - (data[k + 3 - v] || 0);
    }
    const facing = (0.55 * dx + 0.83 * dy) / (255 * taps.length);
    // Preserve the ink. Soften baked highlights and fill the shadow side
    // with reflected light, leaving depth between the near and far limbs.
    const strength = part === 'torso' ? 0.55 : 1;
    const tone = strength * Math.min(1, Math.max(0, (r - 32) / 83));
    const highlight = Math.max(0, g - 112);
    const shade = (far ? -0.17 : -0.035) + 0.16 * facing;
    data[k] += tone * (r * shade - 0.21 * highlight + 5);
    data[k + 1] += tone * (g * shade - 0.26 * highlight + 5);
    data[k + 2] += tone * (b * shade - 0.16 * highlight + (far ? 10 : 6));
  }
  ctx.putImageData(pixels, x, 0);
}
module.exports = { joinElbow, lightSkin };
