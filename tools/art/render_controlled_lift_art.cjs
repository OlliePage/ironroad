/* Direct SVG raster export. No generative stage, network or persistent cache. */
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const sharp = require('/Users/olliepage/.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules/sharp');
sharp.cache(false);
sharp.concurrency(1);

const MAX_SVG_BYTES = 262144;
function readSVG(filename) {
  const flags = fs.constants.O_RDONLY | fs.constants.O_NOFOLLOW | fs.constants.O_NONBLOCK;
  if (!fs.constants.O_NOFOLLOW || !fs.constants.O_NONBLOCK) throw new Error('No-follow/nonblocking open unavailable');
  const fd = fs.openSync(filename, flags);
  try {
    const before = fs.fstatSync(fd);
    if (!before.isFile() || before.size > MAX_SVG_BYTES) throw new Error('Nonregular or oversized SVG');
    const buffer = Buffer.alloc(MAX_SVG_BYTES + 1);
    let count = 0;
    while (count < buffer.length) {
      const read = fs.readSync(fd, buffer, count, buffer.length - count, null);
      if (!read) break;
      count += read;
    }
    const after = fs.fstatSync(fd);
    if (count > MAX_SVG_BYTES || count !== before.size || after.size !== before.size || after.mtimeMs !== before.mtimeMs) throw new Error('Oversized or changing SVG');
    return buffer.subarray(0, count);
  } finally { fs.closeSync(fd); }
}

async function main() {
  if (process.argv.length !== 3) throw new Error('One existing absolute owned output directory required');
  const root = process.argv[2];
  if (!path.isAbsolute(root) || fs.realpathSync(root) !== root) throw new Error('Canonical absolute directory required');
  const files = fs.readdirSync(root).filter(f => f.endsWith('.svg')).sort();
  if (files.length < 1 || files.length > 10) throw new Error('Bounded one-to-ten asset inventory required');
  const manifest = [];
  for (const name of files) {
    if (!/^[a-z0-9-]+\.svg$/.test(name)) throw new Error('Unexpected source name');
    const raw = readSVG(path.join(root, name));
    if (raw.length > 262144 || /(?:https?:|file:|\bhref\s*=|<image|<script|<foreignObject)/i.test(raw.toString().replace('xmlns="http://www.w3.org/2000/svg"', ''))) throw new Error('Nonlocal or oversized SVG');
    for (const [suffix, size] of [['-64.png',64],['-128.png',128],['-proof.png',1024]]) {
      const target = path.join(root, name.slice(0,-4)+suffix);
      if (fs.existsSync(target)) throw new Error('Refuse output overwrite');
      const data = await sharp(raw,{density:72,limitInputPixels:16384}).resize(128,128,{kernel:'nearest'}).png().toBuffer();
      const out = size === 128 ? data : await sharp(data).resize(size,size,{kernel:'nearest'}).png().toBuffer();
      if (out.length > 8388608) throw new Error('Output exceeds 8MiB');
      const meta = await sharp(out).metadata();
      if (meta.width !== size || meta.height !== size || !meta.hasAlpha) throw new Error('Wrong exported dimensions/alpha');
      fs.writeFileSync(target,out,{flag:'wx'});
      manifest.push({file:path.basename(target),bytes:out.length,sha256:crypto.createHash('sha256').update(out).digest('hex'),width:size,height:size});
    }
  }
  fs.writeFileSync(path.join(root,'export-manifest.json'),JSON.stringify({method:'direct-final-layered-SVG-to-pixels',renderer:sharp.versions,files:manifest},null,2)+'\n',{flag:'wx'});
  console.log(JSON.stringify({assets:files.length,exports:manifest.length,totalPNGBytes:manifest.reduce((a,x)=>a+x.bytes,0)}));
}
module.exports = {readSVG, MAX_SVG_BYTES};
if (require.main === module) main().catch(e=>{console.error(e.stack);process.exitCode=1;});
