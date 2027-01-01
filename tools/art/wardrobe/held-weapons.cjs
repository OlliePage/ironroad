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
async function main() {
  if (!check) fs.mkdirSync(dir, { recursive: true })
  for (const id of expected) {
    const two = !!config.two.weapons[id],
      pose = two ? config.two : config.one
    const [left, top, width, height] = pose.weaponFrame
    const image = await loadImage(Buffer.from(render(id)))
    assert(image.width === width && image.height === height, id)
    const surface = createCanvas(width, height)
    const ctx = surface.getContext('2d')
    ctx.drawImage(image, 0, 0)
    for (const [x, y] of pose.grips.slice(0, two ? 2 : 1)) {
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
