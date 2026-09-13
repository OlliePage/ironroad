# Ironroad migration execution record

**Date:** 2026-09-13. **Branch:** `codex/ironroad-migration`.
[Checklist](ironroad-rename-completion.md) ·
[Punch cards](../superpowers/plans/2026-09-13-ironroad-migration.md).

## Delivered workspace state

The main checkout is `/Users/ollie/Developer/ironroad`. At 21:49:35 UTC,
18 atomic directory moves completed: the main checkout and 17 older worktrees
consolidated under `.claude/worktrees/`. Both former directory roots are absent.
The 35 registered checkouts comprise main, 32 agent worktrees, the updater's
nested source and one unchanged temporary external checkout. Explicit Git
repair and a second independent verification confirmed all 35 links.

The private manifest verified unchanged refs, HEADs, raw indexes, staged and
unstaged diffs, file hashes/modes and untracked work. The existing main-checkout
image deletion and branding-worktree image modification both survived. Ignored
files moved with their directories; none were recursively removed by the helper.
Git's 17 historical worktree administration IDs remain intact: supported Git
moves preserve those IDs, and rewriting that metadata is outside this migration.
Older branches retain their historical source; no branch history was rewritten.

Private preservation evidence is under:
`~/Library/Application Support/Ironroad/migrations/2026-09-13/workspace/`.
Its `manifest.json` records the original/final mapping and verification. It is a
point-in-time preservation proof, taken before later authorised commits/fetches;
its strict comparator is not intended to stay green after normal development.

## Application locations and operational state

The unique documented Codex `config.toml` project trust header now names the
new root. A mode-0600 backup retains the original config, and all other config
bytes were preserved. Six Claude project-history directories were moved to the
new encoded root; 1,984 file hashes and modes matched after the move. Transcript
contents were not edited. Four directories represent historical absent worktrees,
not newly created checkouts. Application-path evidence is in the private sibling
`application-paths/` directory.

Codex's saved UI project still needs reopening at the new root. No path-setting
tool is exposed, and Computer Use denied access to Codex. Its internal database
and global app state were not edited. Other open terminals/previews may need
reopening if they retained the former absolute path. Git and build processes
were quiescent at relocation; this session did not stop Colima or unrelated apps.

`make update-status` successfully read the retained build-1382 receipt. A
follow-up fixes its historical log links: a missing recorded path resolves only
when the current run directory contains an existing log and a matching original
receipt identity. All 51 retained formerly absolute log links resolved; no
historical receipt or log bytes were rewritten.

`make update-check` reached Apple's device service from the new root but failed
because the iPhone was locked (`kAMDMobileImageMounterDeviceLocked`). This was a
read-only check; no installation, app launch, re-pairing or push was performed.
The last independently installed version remains the preserved 0.1.0 (1382)
receipt. A fresh installed-version comparison remains a device-unlock check.

## Repository and validation

The [brand audit](2026-09-13-brand-scrub-verification.md) records the text guard,
474-image OCR audit, nine retired images, preserved study and link checks.
Runtime Swift source, package/project configuration, current app icons, bundle
identities and deployment configuration are unchanged. Python changes comprise
the relocation/brand gates and resolving retained updater log paths.

Before relocation, 2,103 package tests / 242 suites, 65 then-current script tests,
project generation and both Apple compile gates passed. After relocation, the
first Swift build exposed a precompiled module cache carrying the former path.
`swift package clean` removed only this checkout's generated Swift build output;
package dependency checkouts were retained and the full suite was rebuilt.

Final-path gate results are recorded below and updated only after exit success:

| Gate | Result |
|---|---|
| `python3 -m unittest discover -s scripts/tests -v` | 70 tests pass: relocation, brand, generator, updater and push tooling. |
| `./scripts/regenerate-project.sh --check` | Pass; five controls and byte-identical generated project. |
| `./scripts/test.sh` after cache rebuild | 2,103 tests / 242 suites pass after clean rebuild. |
| iOS Simulator `xcodebuild ... -scheme Ironroad ... build` | Pass from relocated checkout. |
| watchOS Simulator `xcodebuild ... -scheme IronroadWatch ... build` | Pass from relocated checkout. |
| Brand scan, local links and `git diff --check` | Pass; after permanent retirement, only the five exact policy definitions are exempt. |

The punch cards contain the full command lines. Run logs are retained privately
under the migration evidence's `validation/` directory when finalised. The
independent review found no historical-data falsification, dangling retired-asset
references or runtime-identity changes. It required the final-path build checks;
those are included above. The relocation helper independently passed review of
collisions, stale plans, interruptions and complete worktree repair.

## Remaining external actions

The [legacy deployment receipt](2026-09-13-legacy-deployment-retirement.md)
records the verified independent backup, reversible stop at 21:59 UTC and a
successful subsequent discovery cycle at 22:04 UTC. Ollie then explicitly
approved permanent removal after disclosure of unverified saved callback/client
dependencies and full-service restoration. The obsolete app and associated cloud
resources were deleted at 22:18:21 UTC; removal and unchanged current production
were verified at 22:18:40 UTC. The independent SQLite backup is retained.
The prior monitoring caveat is unchanged; no old workouts were replayed.

The temporary retirement-inventory brand exception is now removed. All seven
focused guard tests pass, including rejection of the formerly exempt row;
independent review reproduced the failure through the CLI. The maintained scan
passes over 1,863 files. This follow-up changes the guard and documentation only;
the earlier Swift and Apple build qualification remains applicable.

Reopen the saved Codex project through its supported UI. Unlock devices to
repeat the installed-version check. Provider-origin webhook delivery remains a
separate unproved path; no device setup or natural workout was manufactured.

Roadmap claims and releases are published to the Pages mirror. This session
cannot publish the Claude Artifact preview because that tool is unavailable.

The implementation is carried by [PR #90](https://github.com/OlliePage/ironroad/pull/90).
That PR and the roadmap are the authoritative merge/release status.
