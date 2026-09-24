# Potion concept review

24 September 2026 · Concept review; later owner selection AD-037; native acceptance pending

The six PNGs use the approved axe and cuirass directly as generation references.
All are 1254 × 1254 RGBA, with real transparent pixels, intact borders and
separate hashes. Original pixels are unedited; requested 1024 dimensions were
not the actual returned dimensions. Preservation A and Bonus XP C were subsequently selected by Ollie.

An independent reviewer compared all six source images with the approved
AD-033 axe and cuirass. The closest style matches are **Preservation A** and
**Bonus XP C**. Ollie subsequently selected that pair; see [the approval record](../../../items/approved/reward-potions-v1/approval.json).

| Candidate | Observed strengths | Detail to resolve if selected |
|---|---|---|
| Preservation A | Broad green shading; leather and metal connect well to the reference equipment | Its round, short-neck silhouette is similar to C |
| Preservation B | Clearly square silhouette | Heavier, more engineered fittings than A or C |
| Preservation C | Calm field-flask alternative; lower leather sleeve | Mid-body reflection can read as an extra liquid band |
| Bonus XP A | Tall angular profile; strongest shape contrast with Preservation A | Glass reflections are brighter and more jewel-like than the equipment reference |
| Bonus XP B | Distinct long neck and teardrop body | Two bright horizontal bands can imply two liquid levels; reflections are strong |
| Bonus XP C | Broad facets, leather collar and rivet best match the equipment materials | Shares a broadly square outline with Preservation B |

All six are fully framed and use continuous illustrated shading instead of
the rejected granular pixel treatment. Cork, leather and metal retain some
fine grain; the reference should continue to guide any finishing pass.
The source alpha bounds in the manifest show less than the requested 12%
margin at some top/bottom edges. Deterministic exports must normalize padding
after selection; these sources are not claimed to satisfy the runtime rubric.

The [two-page comparison](potion-comparison.pdf) embeds the unchanged source
PNGs beside the exact approved references. Small examples are 32/48/64 PDF
points, not captured app pixels. Both pages were rasterized with Poppler and
visually inspected for clipping, overlap and legibility. The HTML gallery has
relative file links and CSS-size examples; it has not been qualified in a
browser or on a native device.

Native size, device, colour-profile and deterministic export qualification
remain future work for the selected pair. No numerical rubric score or production
acceptance is claimed. The three fragment families are the next concept batch.

## Packaging checks

Independent read-only review found no blocking issues in the gallery, manifest,
decision log or retirement records. All six source/prompt hashes and SSD copies,
two unchanged reference hashes, 95 local links, eight recoverable retirements
and four removed compatibility links passed verification. The art validator
and whitespace check pass. The PDF reopens with two pages and expected text.
The [validation receipt](validation-receipt.json) records measured storage and
retained PDF-render scratch.
