# Held lift candidates — QA HOLD

All 24 original candidates and the separate Clean/Jerk correction are
**unapproved and unintegrated**. This source archive does not pass anatomy,
grip, load alignment, contact, exercise phase or target highlighting. Current
AD-036 excludes batches 26–28. Original PRs #218, #219 and #220 remain open
for independent visual review and owner acceptance.

**Update, 22 December 2026.** The hold below describes 15 October. Since then 22 of the 24 lifts
have a picture in the app: eleven of these originals and a corrected Dumbbell Snatch (AD-045), and
ten newer drawings from `design/reviews/2026-10-16-lift-support-corrections/` (AD-046, AD-047).
Clean and Hang Clean still need a new drawing. Drafts #218, #219 and #220 are closed.

[Current QA HOLD gallery](index.html) · [Exact manifest](preservation.json)

The archive preserves 93 unique historical Git blobs / 20,225,778 bytes.
All original PNG and prompt bytes are unchanged. The manifest maps source
head, original path, preserved path, Git blob, size and SHA-256 for each file.
Historical Markdown/HTML retains its exact bytes under `.historical.txt`
filenames, preserving withdrawn optimistic self-checks as inactive textual
evidence. Those reports and their embedded old links are historical, not
current navigation or acceptance. Use the current gallery for review status.

`archive/pr218/`, `archive/pr219/` and `archive/pr220/` keep the published
original lineages separate. `archive/pr218-correction-9aecafda/` preserves
only the five changed correction blobs. Its parent is exactly the published
#218 head. The correction's unchanged reduction/sheet prompt sidecars are
mapped to the original archive through two manifest-verified relative symlinks,
so adjacent-sidecar checks work without duplicating or rewriting prompts. It remains
unapproved: correcting lower-leg red does not establish a grip/anatomy pass.

The three named historical batch scratch directories are absent. Raw generator,
rejected-attempt and source-removal logs cannot be reverified there. #219's
committed preservation manifest contains selected historical receipt snapshots;
its `source_removed` statements retain their historical meaning. No new
source-removal or generation receipt is claimed. Missing batch-28 Hevy IDs
are left unspecified rather than inferred into catalogue mappings.

The stdlib-only `verify.py` checks source integrity, pinned #219 hashes,
correction lineage mapping, original/icon IHDR dimensions and current page
links/status. It does not execute generation/cleaning code or qualify anatomy,
fresh hard-alpha decoding, app builds or runtime behaviour. No environment,
render or temporary image copy is required.

[Operational receipt](../../../../../docs/operations/2026-10-15-held-lift-source-preservation.md)
records storage, verification and the remaining review queue. This package
changes no current runtime/catalogue/approved-manifest references.
