# Leather and Plate, the six missing pictures · v1

22 December 2026 · proposed, waiting for Ollie's yes

The four lifting outfits need twenty pictures. Fourteen were already approved. These six
are recoloured from approved Armoury pictures: the drawing and outline are the source's own,
and only the colours change, to match the approved piece each one is worn with.

| New picture | Drawn from (approved, AD-035) | Colours from (shipped) |
|---|---|---|
| Leather Jerkin | Fellrunner's Vest | Leather Hood |
| Leather Leggings | Fellrunner's Breeches | Leather Hood |
| Plate Helm | Blackiron Helm | Plate Cuirass |
| Plate Greaves | Blackiron Greaves | Plate Cuirass |
| Plate Gauntlets | Blackiron Gauntlets | Plate Cuirass |
| Plate Sabatons | Blackiron Sabatons | Plate Cuirass |

No image model was used, so there is no prompt. The 256, 512 and 768 px pictures live in
`Apps/Shared/SkillAssets.xcassets/Items/Item_<id>.imageset/`. Make them again with
`python3 tools/design/recolour_lifting_outfits.py`; add `--check` to prove the committed
files still match the approved sources.

To replace one with new artwork, swap its three PNGs and take its line out of the script.
