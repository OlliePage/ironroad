# Exercise art coverage tooling implementation plan

> Execute inline using the executing-plans and test-driven-development skills.

**Goal:** report artwork gaps from actual logged exercise occurrences without changing pictures or production data.

**Spec:** `docs/superpowers/specs/2026-10-05-ch-exercise-picture-coverage.md`.

**Architecture:** retain the app's ID-to-asset mapping; expose its pictured ID set and deliberate exclusions in Core. A persistence reader opens an existing database read-only without migrations, combines live/imported history, deduplicates the same account/workout/exercise occurrence and prints grouped gaps through an operator command. A fixture allowlist detects uncovered built-in additions/regressions.

**Constraints:** no production invocation, image generation/selection or lookup/fallback changes; preserve held batches and deliberate exclusions. No accessibility work. Build/cache/scratch on verified 2TB SSD; Swift jobs limited to two. No player release-log line for operator tooling.

**Review focus:** missing files must not be created; opening older schemas must not migrate them; overlapping imported/live rows count once with live metadata preferred; separate accounts with the same workout ID remain separate occurrences; null IDs and renamed templates retain deterministic useful output; CLI output must escape control characters.

## Tasks

1. Add parser regression; observe rejection of the new exact command. Add Core inventory and fixture/mapping parity tests, store tests using real SQLite (overlap, two accounts, excluded/pictured/null/renamed IDs, order, read-only file evidence), and app parity check. Implement minimum code and run affected suites.
2. Wire command before full configuration/listener startup, using the read-only store. Document local/production operator invocation as a future authorised step, not an executed action. Add fixture guard and update this plan with results.
3. Run affected Swift tests, art/roadmap/source hygiene checks, inspect diff and request independent root review. Root serializes the completed tooling child and unfinished parent follow-up, then performs the readiness/push/merge checkpoint. Art, production reads and app/device proof remain parent work.

## Progress

- Claim `bf73c924`; master merged normally as `ef27cbbb`.
- Parser RED: exact command rejected as `.invalidArguments`; coverage RED: seven new tests failed against empty implementations (14 issues). GREEN: 17 targeted tests passed.
- Four local executable checks passed without service secrets: correct deduplicated report, missing-file exit 74/no creation, invalid-argument exit 64/no creation, incompatible-schema exit 74/unchanged bytes. No production invocation.
- Full Swift pass 1 exposed the old lift-history source guard's sole new reader. Ruling: permit the exact read-only operator report file while retaining scoring/drop/projection isolation; this is the consumer the approved coverage spec requires. Cost if wrong: a future caller could misuse a counting-only API, so read-only/no-migrate byte evidence and unchanged gameplay isolation tests remain required.
- Final full Swift gate: 4,052 tests in 472 suites passed, exit 0. Art, roadmap freshness, diff checks and wrapper help passed. Native app parity test was not run in Xcode; source mapping parity passed under SwiftPM.
- Implementation was pushed at `29304f63`, including the normal roadmap-only master merge. This docs-only scope correction reuses the unchanged source evidence. Proposed completed child `ch-exercise-art-coverage-tooling` belongs to parent `ch-exercise-picture-coverage`; root owns its roadmap reconciliation, independent final review and merge checkpoint. No production read, new artwork or native/release acceptance is claimed.
