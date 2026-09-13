# Watch complication art release · September 13, 2026

The physical Watch is installed and independently verified at **0.1.0 (1363)**,
source `c358f3e1bdd9ca834ca599dddcff7343cca2f6ae`, following
[PR #86](https://github.com/OlliePage/ironroad/pull/86). `make update-watch`
completed successfully at 20:49:36 UTC and Apple accepted the native update notice.
The app and complication profiles both include this Watch. No phone update was
selected in this run.

The Kinetics circular slot is a complete minted coin with the live balance as its
raised denomination. Tinted and Always On appearances use an alpha engraving
with separated rings, mint marks and a large value. Fitness and Energy retain the
weapon and boot with larger values; repeated metric labels are removed from face
content but remain in the picker and VoiceOver. Reading ownership, freshness,
refresh policy and tap routes remain the same. The inline stale clock gets its
own space beside the value.

**Evidence:** 91 native Watch tests, 2,099 shared Swift tests and both Release
compile gates pass. Shared tests and both compile gates also passed after the
merge. The [native gallery](../../design/reviews/2026-09-13-watch-complication-art/index.html)
compares 34-, 40- and 44-point slots, tint, Always On, zero, unavailable and large
balances. [Verification JSON](../../design/reviews/2026-09-13-watch-complication-art/verification.json)
records logs, source hash, signing eligibility and the actual device receipt.

**Appearance acceptance remains pending.** Ollie should open Ironroad once to
refresh the complications and inspect his chosen face. Native simulator exports
and version readback establish different facts from physical face appearance.
Keep `sh-complication-art` at merged while that visual review is outstanding.

The local run is
`.git/ironroad-updates/runs/20260913T204846Z-6733ea5e/`; its install and post-install
version query both succeeded. Follow-up documentation-only master commits may
increment the updater’s calculated build number without changing this installed
artwork. Do not reinstall solely to chase the documentation receipt’s commit.
