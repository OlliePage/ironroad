# Leather and Plate, the six missing pictures · v1

22 December 2026 · approved by Ollie the same day (AD-048)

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
`app/sources/Shared/SkillAssets.xcassets/Items/Item_<id>.imageset/`. Make them again with
`python3 tools/design/recolour_lifting_outfits.py`; add `--check` to prove the committed
files still match the approved sources.

The approved pictures, by the hash of the 768 px file:

| Picture | SHA-256 |
|---|---|
| Leather Jerkin | `0e470cc3751aa3c90c812564af0f99d0203fe5dfa1ec023b915104f18b78753b` |
| Leather Leggings | `5ecbb9c33cca315da4076899c1a5b4554d15dfe6905d2b0420b7eb0cae7ab61b` |
| Plate Helm | `22113c85ef51c714d9033c1424aa35d1786cd8e3ae28c5fd28bef156262ee162` |
| Plate Greaves | `0747e0866c17aa6540c21d4466cc4b5a7eba02e7b1593c75cfdbc8a688d4250d` |
| Plate Gauntlets | `e838e622cd05248c395d1aaddbe886343286e2d787e8ad760928614ea40c4823` |
| Plate Sabatons | `fde01bd96dbb04e885ca99e7e4c81a2852826de11b8ad23d2a3f2b65902d842b` |

To replace one with new artwork, swap its three PNGs and take its line out of the script.
