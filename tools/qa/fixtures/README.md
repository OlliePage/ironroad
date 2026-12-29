# QA fixtures

Captured Hevy workouts, one per file, encoded as `HevyWorkout` by
`ironroad-qa capture <hevy-workout-id> --as <name>`, plus
`exercise-templates.json`, the account's exercise-template library from
`ironroad-qa capture templates`. `ironroad-qa send <name>` replays them through
the QA server's real webhook.

These files are the owner's own training sessions and are committed on
purpose: an uncommitted fixture directory exists on one machine until it does
not. The Hevy API key never enters a fixture, and nor does anybody's name: give
the workout a plain title, such as "Full Body B", before committing it. Reversing the decision is gitignoring this directory and
removing the files from history.

`game/tests/IronroadQATests/CommittedFixturesTests.swift` decodes every `*.json`
here on each `swift test`, so a fixture that has stopped decoding fails the
build rather than the next QA session.

Three suites also depend on what `exercise-templates.json` contains:
`StrengthStandardsTests` pins which real templates each strength standard
counts, `DisplayCopyPolicyTests` checks every built-in title against the
banned exercise vocabulary, and `CapturedFixtureTotalLevelTests` resolves
`full-body-a.json`'s exercises through it to reach a pinned total level. A
re-capture that renames, adds or removes templates may need all three
updated.
