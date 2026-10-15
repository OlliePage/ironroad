# Lift art batch 26 — QA HOLD preservation checkpoint

Eight generated candidates are preserved because the owner paused generation after reporting malformed barbell anatomy elsewhere in the backlog. **Visual review is unfinished. None of this batch is approved, integrated, or ready to merge.** No new image generation was performed for this checkpoint.

[Preservation gallery](lift-art-batch-26-hold.html) · [Hashes and source receipts](lift-art-batch-26-preservation.json)

| Lift | Hevy templates | Status |
|---|---|---|
| Seated Wrist Curl | 95F2E076 Seated Wrist Curl (Barbell) | QA HOLD — visual review unfinished |
| Seated Wrist Extension | 9202CC23 Seated Wrist Extension (Barbell) | QA HOLD — visual review unfinished |
| Wrist Roller | 0E4523F4 Wrist Roller | QA HOLD — visual review unfinished |
| Calf Extension | 47B9DF13 Calf Extension (Machine) | QA HOLD — visual review unfinished |
| Calf Press | 91237BDD Calf Press (Machine) | QA HOLD — visual review unfinished |
| Seated Calf Raise | 062AB91A Seated Calf Raise | QA HOLD — visual review unfinished |
| Ball Slams | F51D9080 Ball Slams | QA HOLD — visual review unfinished |
| Bear Crawl | B3B1D947 Bear Crawl | QA HOLD — visual review unfinished |

## Known unfinished work

- Seated Wrist Curl and Seated Wrist Extension require strict barbell, anatomy, grip and support review.
- Calf Extension, Calf Press and Seated Calf Raise had redraw attempts before the stop. Target-muscle placement, heel clearance and machine contact still need review; no successful correction is asserted.
- Wrist Roller, Ball Slams and Bear Crawl also remain visually unqualified.
- The former production self-check standard proved too permissive for barbell geometry. Format checks do not establish anatomy or exercise correctness.

## Preservation and provenance

The eight full originals and exact selected prompts are paired in this folder. Deterministic 64px icons are inspection artifacts only. Each selected original matches a generated-file SHA receipt; its temporary generated source is absent. No app catalogue, asset mapping, runtime image or approval log was changed.

Scratch and rejected attempts remain at `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/lift-art-batch-26-20260927`. Eleven generation receipts are retained in `generated-files.jsonl`. Unsubmitted further calf prompts are preserved separately in `unsubmitted-prompts.json` and were never dispatched. Duplicate retained attempt-2 copies are preservation copies, not additional calls.

The active `ch-lift-art-batch-26` claim remains active while QA and owner approval are outstanding. Its existing claim publication completed at `e46a18fd55ac6f14d8e9ead481ee83fd27718df7`. The unavailable Claude Artifact tool remains a preview hold; the supported Pages publication completed.

## Mechanical verification

Passed: art validator, roadmap build check and diff whitespace check. Original receipt/hash/source-absence and eight 64px RGBA hard-alpha checks passed. The first local format attempt incorrectly assumed 1280px originals; inspection established 1254px originals and the corrected check passes without changing original bytes. No Swift build is required for this candidate-only checkpoint.

## Storage

SSD mount UUID `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851` verified writable before writing; 254 GiB external and 236 GiB internal free. Images and reports are on the SSD; common Git directory is `/Volumes/2TB_SSD_Storage/MacOffload/Development/Projects/ironroad-lift-art.git`. No internal bulk environment or new generation output was created.
