// Rook's two original sittings supply the head, down to the shadow cast
// beneath his jaw. The neck and everything below it come from the same
// approved painting as the player. Do this before fitting any kit.
const {createCanvas} = require('@napi-rs/canvas');

module.exports = function identity(source, portrait, stance) {
  const canvas = createCanvas(source.width, source.height);
  const g = canvas.getContext('2d');
  g.drawImage(source, 0, 0);
  const front = stance === 'front';
  const two = stance === 'two';
  const scale = front ? .298 : 1;
  const left = front ? 156 - 502 * scale : 0;
  const top = front ? 2 : 0;
  const head = createCanvas(source.width, source.height).getContext('2d');
  head.imageSmoothingQuality = 'high';
  // The smaller front series has softer edges and a paler, diffuse light.
  head.drawImage(portrait, left, top, portrait.width * scale, portrait.height * scale);
  if (front) {
    const soft = createCanvas(source.width, source.height).getContext('2d');
    soft.filter = 'blur(0.68px)';
    soft.drawImage(head.canvas, 0, 0);
    head.globalCompositeOperation = 'copy';
    head.drawImage(soft.canvas, 0, 0);
    head.globalCompositeOperation = 'source-atop';
    const fill = head.createLinearGradient(0, 27, 0, 76);
    fill.addColorStop(0, 'rgba(231,173,134,0.03)');
    fill.addColorStop(1, 'rgba(231,173,134,0.24)');
    head.fillStyle = fill;
    head.fillRect(0, 0, source.width, 88);
  }
  const height = Math.ceil(top + 286 * scale);
  const image = g.getImageData(0, 0, source.width, height);
  const face = head.getImageData(0, 0, source.width, height).data;
  for (let row = 0; row < height; row++) {
    for (let col = 0; col < source.width; col++) {
      // Follow the underside of the chin. Blend only exposed neck, and
      // stop before the first stitch of the old standing collar on either side.
      const x = (col - left) / scale, y = (row - top) / scale;
      const dx = x - (two ? 384 : 506);
      const edge = two ? (dx > 0 ? 49 : 60) : 54;
      const t = Math.min(1, Math.abs(dx) / edge);
      const end = 283 - (two && dx > 0 ? 61 : 46) * t * t;
      const weight = Math.min(1, Math.max(0, (end - y) / 26));
      if (!weight) continue;
      const i = 4 * (row * source.width + col);
      for (let c = i; c < i + 4; c++) image.data[c] += (face[c] - image.data[c]) * weight;
    }
  }
  g.putImageData(image, 0, 0);
  return canvas;
};
