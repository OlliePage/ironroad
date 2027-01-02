# Rook in Friends

> Historical record. [Rook's current appearance](2027-01-02-rook-parity.md)
> replaces the fixed costume and the earlier clothing fits. The old illustrations
> are preserved at revision `c7762e640`.

A single ring takes Rook off the empty wardrobe path. The previous fitting cut a head,
shirt front and trousers from the standing picture and filled in the missing sleeves.
The empty sample hid the fault. Test both paths whenever Rook or his garments change.

## Which painting to use

| Rook's kit | Portrait | What to check |
|---|---|---|
| Empty | RookFront | Relaxed hands, rolled sleeves and the buckle in one illustration |
| Accessory or one hand free | [Standing master](../../design/style/portrait-poses/rook/one.png) | Same identity and clothes, fingers around the handle, shield facing out |
| Two hands on the shaft | [Raised master](../../design/style/portrait-poses/rook/two.png) | Near hand over the shaft, shirt behind the forearm, no shield |
| Five pieces from neighbouring grades | [Fitted suits](2027-01-01-armour-fittings.md) | Rook's face where the visor is open and the same weapon registration |

The two new paintings use RookFront and the pose studies as references. The source
directory keeps the prompts and hashes. Only exported layers travel with the app.
The standing and raised paintings include the entire clothed figure. The same painting
supplies the visible forearm and fingers. A first find must never require filling an
unpainted shoulder or stitching a belt across the waist.

Follow [item intake](item-intake.md). The shared fittings are in
`tools/art/wardrobe/rook-*.cjs`. Check the hood lining, jaw, collar, shoulders, belt edge,
inside thigh, cuffs, toes and knuckles. A low shoe includes a separate ankle for long
trousers. A robe hangs in front of footwear. A tall boot owns the point where the
trousers tuck in. Keep the weapon between the hand and the near fingers.

Run the locked wardrobe tools from the repository root. Rebuild with
`node tools/art/wardrobe/portrait.cjs`, compare with its `--check` option, then run
`node tools/art/wardrobe/armour.cjs --check` and `python3 tools/art/validate_art.py`.
Verify the bundled PNGs and index. A successful export cannot establish visual quality.

## Review record

- Compared both complete masters with the approved Rook and the grip studies. Reviewed
  the Swift output at phone size and enlarged. Independent reviewers caught misaligned
  hoods, open waistbands, hollow sleeves, fabric under a glove and cuffs behind armour.
  Reworked the fittings and repeated the affected views.
- The last pass contains 299 renders. It includes all 102 items individually, the 70
  non-weapon and non-shield items with the barbell, seven mixed examples and 120 boot
  checks across ten pairs, six leg items and two stances. One mixed case intentionally
  repeats the barbell and Knurled Gauntlets. The raised hem above a low shoe can look
  straight at high magnification.
- The Friends and guide journey checks the original empty profile, then opens the
  first-find and barbell samples separately. Compare the portraits before opening
  Equipment and checking the actual item names. These are offline simulator samples.
  The change covers Rook's Friends portrait. Training sprites have their own fittings.
