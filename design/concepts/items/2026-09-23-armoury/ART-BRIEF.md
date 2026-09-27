# Ironroad item concept icons: the brief every artist works from

## Direction, revised by Ollie on 23 September 2026

The first set of icons was too shiny, too saturated and too cartoonish. The direction now is a
souls-like game crossed with old-school RuneScape, for adult players in their twenties to
forties who train: grim, weathered, matte, understated, with muted but real colour (not
monochrome). No gloss, no glows, no sparkles, no cartoon faces, nothing cute. The catalogue page
shows every icon through `pixel.js`, which shrinks it to 56 pixels, mutes and earths the colour,
crushes highlights, lets the light fall away to the lower right and adds the game glyphs'
near-black outline and drop shadow; the build strips glow elements. So draw big, readable
shapes with honest materials, and judge your work on that rendered result, not on the raw SVG.
The rules below still hold for construction.

Ironroad is an iPhone RPG where real strength training levels a traveller in a northern
British iron-age world of moors, fells, basalt quarries, forges and a drowned abbey. You are
drawing concept icons for new items, as hand-authored SVG, to sit on the game's dark stone bag
tiles. They are concept art for the owner to react to, not final production art, but they must
look deliberate, readable and of one family.

## Look at these first

- `kit.svg`: the shared material gradients and filters. Read every id in it.
- `icons/ironbound_barbell.svg`, `icons/abbey_robe.svg`, `icons/smelling_salts.svg`: the three
  approved exemplars (weapon on a diagonal, garment centred, small object). Match their
  construction, line weight and level of detail.
- `sheets/exemplars.png`: how they render on the tiles, large and at bag size.

## Rules

1. One file per item: `icons/<id>.svg`, root `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128">`.
   No width/height attributes, no `<defs>`, no `<style>`, no text, letters or numbers anywhere
   in the art, no images, no external references, no scripts. Keep each file under 6 KB.
2. Reference kit materials only by id: `fill="url(#ir-iron)"` and so on. Available: ir-iron,
   ir-blackiron, ir-bluesteel, ir-bronze, ir-gold, ir-verdigris, ir-leather, ir-darkleather,
   ir-linen, ir-wool, ir-wood, ir-palewood, ir-stone, ir-rubber, ir-chalk, ir-moss, ir-heather,
   ir-crimson, ir-indigo, ir-honey, ir-glass (a translucent shine overlay), ir-earthen,
   ir-ember (radial), ir-glow (radial, for halos), filters ir-grain and ir-soft. You may also use
   flat hex fills for small details, taken from the same families as the gradients.
3. Wrap everything in `<g filter="url(#ir-grain)">`. Start with a soft ground shadow ellipse
   (`fill="#000" opacity=".25"` to `.3`) under the object near y 112 to 118.
4. Outline: the main shapes carry `stroke="#2b1a0f"` (warm dark brown, never black) at
   `stroke-width="3"`, `stroke-linejoin="round"`. Interior detail lines use the same colour at
   1.3 to 2 wide with stroke-opacity .5 to .8. Highlights are thin light strokes (#fff3d6 or a
   pale tint of the material) at opacity .4 to .7 on the upper-left edges. Light always comes
   from the upper left.
5. Straps, cords and ropes: draw a dark path at width 7 to 8, then the same path in the
   material colour at width 3.5 to 4 on top (see the barbell's wrist loop and the robe's belt).
6. Composition: weapons and long objects run diagonally from lower-left (grip) to upper-right
   (head), like the barbell; the easy way is to draw along the x axis and wrap the group in
   `transform="rotate(-38 64 64)"`. Garments and armour are centred and front-on. Pairs (boots,
   gauntlets, wraps) show both, slightly overlapped. Fill roughly 80% of the tile: nothing
   closer than 6 units to the edge, nothing lost at the small size.
7. Silhouette first: at 48 px the item must still be recognisable. Big clear shapes, then two or
   three details that sell the idea (the knurling, the chalk, the barnacles). Do not
   over-detail.
8. Rarity shows in material and restraint, not in effects. Junk and common: plain, a little
   worn. Uncommon and rare: a better material or a distinctive detail. Epic and legendary: rich
   but tarnished materials (old gold, heather, ember, lodestone). No glows: the build strips
   ir-glow and ir-soft elements. Never a rainbow or neon.
9. Fitness nods live in the object itself (a kettlebell's handle, a plate's hub, knurling,
   chalk). Never write or draw exercise names, weights, numbers or letters.
10. Do not edit kit.svg, the exemplars, items.json or any file outside your batch.

## Your loop

1. Read the kit, the exemplars and your batch list (id, name, rarity and the art brief).
2. Draw every icon in your batch.
3. Render once: `python3 sheet.py "$PWD/sheets/<batch>.png" <id> <id> ...` from the armoury
   folder (it prints the path; Chrome may take up to 25 seconds). Look at the image.
4. Fix anything that reads wrong, is clipped, is unrecognisable at the small size, or clashes
   with the exemplars. Render again and look once more. Stop there.
5. Reply with: the sheet path, one line per icon saying what you drew, and any icon you think
   is weak and why. Keep the reply under 25 lines.
