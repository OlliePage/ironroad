# Ironroad repository brand verification

13 September 2026 · `qa-ironroad-brand-scrub`

The maintained tree uses Ironroad. Historical branch names, commits, results
and receipt hashes remain the evidence; machine-specific absolute prefixes
were replaced by explicitly documented portable locators. Historical references
to the pre-cutover service describe that separate deployment without relabelling
it as the current production app. Git history has not been rewritten.

## Text and filenames

`python3 scripts/check_brand.py` checks tracked working files and new non-ignored
files, filenames, symlink targets and literal binary metadata. Every normal
`scripts/test.sh` invocation runs this before the compiler. The five explicit
retired-name definitions in the guard are allowed once on their exact definition
lines. One exact Fly app inventory row in the legacy retirement record is also
temporarily allowed, so the destructive operation's target remains explicit and
reviewable until retirement is proven. Remove that exception when the remote
resource is gone. These are readable detection rules. Ignored local
state and Git history are outside this repository-content gate.

Source exports without Git metadata are supported through a temporary Git index;
their `.gitignore` still applies and common build caches are excluded. The seven
integration tests exercise dirty tracked content, new files, filenames, binary
metadata, symlink targets, ignored files, pending deletions, case variants,
narrow exceptions and exports. They prove actual forbidden additions fail and
that diagnostics do not disclose surrounding file content.

The obsolete repository-wide replay helper was retired after confirming its
only external reference was a historical lesson. That lesson now points to the
preserved helper commit. Current setup and older punch cards use the main
repository's `.claude/worktrees/` layout.

## Artwork

The archived research icon was visually inspected and removed because its large
gold monogram retained the retired brand. The skill study sheet contains only
skill names and artwork; it was preserved as
`design/research/skill-logo-study.png`.

Apple Vision accurate text recognition then inspected **474 distinct images**,
including tracked raster assets and PNG/JPEG/WebP images decoded from HTML data
URIs. Duplicate images were compared by SHA-256; provenance was checked for
every hit. All 474 images decoded and were inspected without an OCR error.
Eight additional files carried the retired wordmark or monogram and were
removed from the maintained tree:

- The unselected pixel-art icon candidate.
- Four original phone/Watch Energy demonstration screenshots.
- Three historical notification-board raster exports.

Together with the original research icon, nine images were retired. None of
the eight OCR hits had another tracked or embedded copy by SHA-256. The
notification HTML boards remain available with their maintained Ironroad copy;
their README makes clear that the original raster evidence remains in Git
history. Historical screenshots were not repainted or presented as new results.
The approved current app icons and runtime asset catalogues were unchanged.

OCR is a supporting audit, not a proof about every possible stylised glyph.
Future artwork still needs visual review; the text gate cannot read lettering
drawn into pixels. Local audit input/provenance/output are under
`/tmp/ironroad-brand-ocr/` and are not permanent release evidence.

## Verification commands

```sh
python3 -m unittest discover -s scripts/tests -p test_check_brand.py -v
python3 -m unittest discover -s scripts/tests -p test_regenerate_project.py -q
python3 scripts/check_brand.py
bash -n scripts/test.sh scripts/regenerate-project.sh
git diff --check
```

The focused brand gate passes seven tests and the existing generator gate passes
five. The integrated content scan passes over 1,861 maintained files at this
checkpoint. The link audit checked 98 actual local links across 35 changed
Markdown/HTML documents against their Git baseline and found no introduced
broken links; JavaScript URL interpolation strings were excluded. A reference
search found no surviving text reference to the nine removed images, old study
filename or retired replay helper. Shell syntax and `git diff --check` pass.
The migration checklist records the final integrated repository scan,
Swift and Apple build gates, relocation evidence and deployment retirement
separately.
