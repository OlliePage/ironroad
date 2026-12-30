// Select only book entries. The URL is never used to construct an asset path.
const wearable = catalogue.rows.filter(row => +row.poses);
const wardrobeQuery = new URLSearchParams(location.search);
function readKit(query) {
  const kit = {};
  for (const row of wearable) {
    if (query.get(row.slot) === row.id) kit[row.slot] = row.id;
  }
  return kit;
}
function wardrobeFiles(pose, kit, stage) {
  const layers = catalogue.pictures[pose];
  kit = Object.fromEntries(Object.entries(kit).map(([slot, id]) => [slot, catalogue.sharedFits[id] ?? id]));
  const selected = layers.filter(layer => !layer.slot || layer.items.includes(kit[layer.slot]));
  const slots = new Set(selected.map(layer => layer.slot).filter(Boolean));
  const whole = !slots.size && selected.some(layer => layer.name === 'whole');
  return selected.filter(layer => layer.name === 'ground' || (layer.name === 'whole') === whole)
    .filter(layer => !layer.hiddenBy?.some(slot => slots.has(slot))).map(layer => {
    const parts = [layer.name];
    if (layer.slot) parts.push(kit[layer.slot]);
    if (layer.skills) {
      // The study moves every muscle together. Ties go to the smaller stage.
      const nearest = layer.stages.reduce((a,b) => Math.abs(a-stage) <= Math.abs(b-stage) ? a : b);
      parts.push(String(nearest).padStart(2, '0'));
    }
    return parts.join('-') + '.png';
  });
}
