// From the repository root with the locked wardrobe dependencies installed:
// node tools/art/wardrobe/held-weapons.cjs [--check]
const { createCanvas, loadImage } = require('@napi-rs/canvas')
const fs = require('node:fs')
const assert = require('node:assert/strict')
const config = require('./rig-config.json')
const render = require('./weapon-surfaces.cjs').makeRig(config)
const dir = 'design/assets/PortraitGear/weapon'
const check = process.argv.includes('--check')
const catalogue = require('../../../design/assets/WidgetGear/index.json')
const expected = Object.keys(catalogue)
  .filter((id) => catalogue[id].slot === 'weapon')
  .sort()
const supplied = [...Object.keys(config.one.weapons), ...Object.keys(config.two.weapons)].sort()
assert.deepEqual(supplied, expected)
// Measure the exported alpha silhouette in grip coordinates. Check both edges of the
// handle and the exposed end independently, including any offset through the plates.
function checkAxis(id, pose, ctx) {
  const rig = pose.weapons[id]
  if (!rig.plateCentres) return
  const [[x, y], [bx, by]] = pose.grips
  const [left, top, width, height] = pose.weaponFrame
  const dx = bx - x
  const dy = by - y
  const length = Math.hypot(dx, dy)
  const pixels = ctx.getImageData(0, 0, width, height).data
  const opaque = (station, offset) => {
    const col = Math.floor(x - left + (station * dx - offset * dy) / length)
    const row = Math.floor(y - top + (station * dy + offset * dx) / length)
    return pixels[4 * (row * width + col) + 3] >= 128
  }
  function section(a, b) {
    const centres = []
    for (let t = a; t <= b; t++) {
      let low = 0,
        high = 0
      while (low > -160 && opaque(t, low)) low--
      while (high < 160 && opaque(t, high)) high++
      assert(high > 10 && low < -10 && high < 48 && low > -48, id + ' missing shaft at ' + t)
      centres.push((low + high) / 2)
    }
    const mid = (centres.length - 1) / 2
    const offset = centres.reduce((s, x) => s + x, 0) / centres.length
    const slope =
      centres.reduce((s, x, i) => s + x * (i - mid), 0) / centres.reduce((s, x, i) => s + (i - mid) ** 2, 0)
    console.log(
      id,
      a,
      'to',
      b,
      'mean offset (px)',
      offset.toFixed(3),
      'angle (deg)',
      ((Math.atan(slope) * 180) / Math.PI).toFixed(3),
    )
    assert(Math.abs(offset) < 0.5 && Math.abs(slope) < 0.01, id + ' shaft deviates from hand axis')
    return slope
  }
  const before = section(474, 555)
  const after = section(rig.shaft[1] - 44, rig.shaft[1] - 8)
  assert(Math.abs(before - after) < 0.01, id + ' bends through the plates')
}

// Register the painted axe in its own haft coordinates. The centre of
// the leather binding sits between palm and thumb. Retain the curve of
// the original tool and the broad grind on the silver edge. A thick bag
// handle is tapered for a human grasp independently of the blade.
async function paintedTool(id, pose) {
  const tool = pose.weapons[id]
  const {anchor, axis, lengthScale, handleScale, bladeScale} = tool.painting
  const file = fs.readFileSync('docs/art/item-audit.csv','utf8').split('\n')
    .find(row => row.startsWith(id + ',')).split(',')[5]
  const source = await loadImage(file)
  const [left, top, width, height] = pose.weaponFrame
  const [x,y] = pose.handles[180+tool.heading]
  const stock = createCanvas(1024,1024).getContext('2d')
  stock.translate(256,512)
  stock.rotate(-axis*Math.PI/180)
  stock.drawImage(source,-anchor[0],-anchor[1],768,768)
  const fitted = createCanvas(1024,1024).getContext('2d')
  fitted.imageSmoothingQuality = 'high'
  for(let i=0; i<1024; i++) {
    const k=Math.min(1, Math.max(0, (i-354)/294))
    const size=handleScale + (bladeScale-handleScale)*k*k*(3-2*k)
    fitted.drawImage(stock.canvas,i,0,1,1024,i,512-512*size,1,1024*size)
  }
  const out=createCanvas(width,height).getContext('2d')
  out.imageSmoothingQuality='high'
  out.translate(x-left,y-top)
  out.rotate(tool.heading*Math.PI/180)
  out.scale(lengthScale,1)
  out.drawImage(fitted.canvas,-256,-512)
  return out.canvas
}

async function main() {
  if (!check) fs.mkdirSync(dir, { recursive: true })
  for (const id of expected) {
    const two = !!config.two.weapons[id],
      pose = two ? config.two : config.one
    const [left, top, width, height] = pose.weaponFrame
    const image = pose.weapons[id].painting ? await paintedTool(id, pose) : await loadImage(Buffer.from(render(id)))
    assert(image.width === width && image.height === height, id)
    const surface = createCanvas(width, height)
    const ctx = surface.getContext('2d')
    ctx.drawImage(image, 0, 0)
    if (two) checkAxis(id, pose, ctx)
    const sockets = two ? pose.grips : [pose.handles[180 + pose.weapons[id].heading]]
    for (const [x, y] of sockets) {
      const alpha = ctx.getImageData(x - left - 5, y - top - 5, 11, 11).data
      for (let i = 3; i < alpha.length; i += 4) assert(alpha[i] > 200, id + ' misses a hand')
    }
    for (const edge of [
      [0, 0, width, 1],
      [0, height - 1, width, 1],
      [0, 0, 1, height],
      [width - 1, 0, 1, height],
    ]) {
      const a = ctx.getImageData(...edge).data
      for (let n = 3; n < a.length; n += 4) assert.equal(a[n], 0, id + ' clipped')
    }
    const file = dir + '/' + id + '.png'
    const pixels = surface.toBuffer('image/png')
    if (check) assert(fs.readFileSync(file).equals(pixels), id + ' needs an updated drawing')
    else fs.writeFileSync(file, pixels)
  }
  console.log(expected.length + ' held weapons. Grip, dimensions and edge checks passed.')
}
main().catch((e) => {
  console.error(e)
  process.exitCode = 1
})
