# Approved Fitness, Wiki and Settings app release

Ollie approved the native screenshot review and requested merge to the main
branch and physical release, with the temporary coin/pouch samples removed.
This repository's main branch is named `master`.

## Release contents

- Permanent ninth Wiki tab; existing Quests, Equipment and bottom-tab ordering retained.
- Home Fitness with next-level suggestions beside it; compact A — Dark Panel on Skills.
- All fifteen skills contribute through the unchanged Fitness formula. The guide
  labels its three suggestions and links to every available route in the Wiki.
- Small centred Skills Total level footer and no Skills resource island.
- Grouped Settings overview, cohesive Body weight/detail navigation, no cog status dot.
- Only the actual Kinetics stack appears in Inventory. Temporary sample projection
  code is removed; saved slot positions, drag/swap and Watch arrangement sync remain.
- Equipment's native screen is unchanged. Watch navigation is unchanged; the latest
  already-merged Watch complication and updater fixes are preserved.

No backend deployment, XP replay, wallet mutation, data reset or credential
replacement is part of this release. The native UI fixtures use sample data;
the physical updater preserves the existing phone and Watch containers.

## Qualification and deployment

The final portable suite passes 2,103 tests in 242 suites after integrating master.
Project generation is current and its five script checks pass. All 378 selected
native tests pass (372 unit/presentation and six UI scenarios), including real
currency drag/swap, persistence, zero-balance cleanup and the full screen tour.
Both generic iPhone and Watch Simulator compile gates pass after integration.
Logs and `release.xcresult` are under `/tmp/ironroad-fitness-wiki-native/`.
PR [#88](https://github.com/OlliePage/ironroad/pull/88) merged at
`342a74f0ed2c9869cfae111a8bbd8b512498a17b`. The merged native files were compared
with the qualified branch and the removed sample paths were verified absent.
Signed physical installation is the remaining step.

Device discovery found both OPage (iPhone 17 Pro) and Ollie's Apple Watch Ultra
available and paired. Final source, version and independent installation results
will be added after the updater completes. No installation is claimed here yet.
