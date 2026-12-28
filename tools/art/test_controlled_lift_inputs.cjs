/* Finite input-reader regressions; no rendering or subprocess creation. */
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const {readSVG, MAX_SVG_BYTES} = require('./render_controlled_lift_art.cjs');
const root = process.argv[2];
if (!path.isAbsolute(root) || fs.realpathSync(root) !== root) throw new Error('Owned canonical private directory required');
const regular = path.join(root, '.reader-valid.svg');
const large = path.join(root, '.reader-oversized.svg');
const raw = Buffer.from('<svg xmlns="http://www.w3.org/2000/svg"/>');
fs.writeFileSync(regular, raw, {flag:'wx'});
fs.writeFileSync(large, Buffer.alloc(MAX_SVG_BYTES+1), {flag:'wx'});
assert.deepEqual(readSVG(regular), raw);
assert.throws(()=>readSVG(large), /oversized/i);
// Existing macOS/POSIX read-only nodes test nonregular and symlink refusal.
assert(fs.lstatSync('/dev/stdin').isSymbolicLink());
assert.throws(()=>readSVG('/dev/stdin'));
assert.throws(()=>readSVG('/dev/null'), /nonregular/i);
const repo = path.resolve(__dirname,'../..');
const selection = JSON.parse(fs.readFileSync(path.join(repo,'design/reviews/2026-10-25-lift-mechanics-controlled/selected-candidates.json')));
let selected = 0;
for (const asset of selection.assets) {
  const item = asset.files.find(f=>f.path.endsWith('.svg'));
  assert.equal(crypto.createHash('sha256').update(readSVG(path.join(repo,item.path))).digest('hex'),item.sha256);
  selected++;
}
assert.equal(selected,10);
console.log(JSON.stringify({inputBoundaryRegressions:4,selectedSVGBytesUnchanged:selected,renderedAssets:0}));
