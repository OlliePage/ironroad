# Exercise artwork coverage: operator tooling checkpoint

15 October 2026 · PR #324 · completed read-only tooling slice.
Proposed child: `ch-exercise-art-coverage-tooling`; parent follow-up:
[`ch-exercise-picture-coverage`](../superpowers/specs/2026-10-05-ch-exercise-picture-coverage.md).
Root owns the roadmap reconciliation and final readiness/merge checkpoint.

This slice adds a read-only gap report and coverage regression guards. It does
not add artwork or change the existing app mapping/fallbacks. The Core set
matches all 317 current template mappings. The whole-library fixture has 145
uncovered built-ins after deliberate exclusions; that is not the count of
missing pictures in real player history.

The reader opens the existing SQLite file read-only, without the migrating
`IronroadDatabase` initializer. It combines live/imported exercise occurrences,
counts an overlap once using live metadata, and preserves separate account
identity while aggregating counts. Null IDs are reported separately. Titles
and IDs are escaped for terminal/TSV output.

## Verification

- Parser RED: the exact new command failed with `.invalidArguments`.
- Coverage RED: seven new tests failed against empty implementations, with
  fourteen issues. GREEN: all 17 targeted parser/coverage tests passed.
- Full Swift gate: **4,052 tests in 472 suites passed**, exit 0. The first
  full run exposed the old lift-history source guard. It now permits only the
  exact additional read-only report filename, with a reason; scoring, drops,
  decay, projection and the directory scan remain protected.
- Four local executable checks passed without service secrets: deduplicated
  output; absent-file exit 74/no creation; extra-argument exit 64/no creation;
  incompatible-schema exit 74/unchanged file bytes. The real SQLite tests also
  cover exclusions, repeated occurrences, multiple accounts, renamed titles,
  null IDs, deterministic ordering and escaped text.
- Art validator, generated roadmap freshness and diff hygiene passed. The
  Python wrapper's help path passed; its production action was not executed.
- The new native app parity test was **not run in Xcode**. SwiftPM separately
  checks the actual app mapping against Core. No native capture, paired Watch,
  physical-device, TestFlight or deployment acceptance is claimed.

## Remaining work

Bench Press (Dumbbell) art, owner review, any authorised production gap-list
read, later reviewed batches, native captures and TestFlight remain open.
Held batches 26–28 and rejected exclusions remain held. No new visual endpoint
or image selection is implied. This operator-only slice needs no player
release-log note. These are parent follow-ups, outside the completed tooling
slice; they do not imply that this PR supplies artwork or final app proof.

## Reproduction and storage

Use `scripts/test.sh` with node-scoped external Swift scratch, the existing
external `ironroad-release-swiftpm` cache and two jobs. Qualification logs,
synthetic CLI fixtures and the artifact receipt are in
`MacOffload/Development/Scratch/ironroad/pr-backlog-20261015/`.
Build/module/index scratch is
`MacOffload/Development/Scratch/ironroad/ch-exercise-picture-coverage/swift/`
(40 GiB measured); the external test temporary root was empty after tests.
Time Machine reports build scratch and package cache excluded. The worktree
was not added to exclusions. Current free space was 99 GiB internal and
988 GiB external; concurrent disk changes are not attributed to this slice.
Retain evidence and build outputs pending root review; no cleanup authority
over another worker's data is implied.
