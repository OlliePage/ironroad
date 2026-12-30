# Rook on the river and between sets

Ship the first two encounters in the same TestFlight build. The rowing session coordinates the release. The Workouts session owns the lifting changes and verifies its branch. Neither branch uploads separately.

## What players get

- **Rowing** (`sh-row-rival-engine` and `sh-rook-boat`). On a new measured machine row of at least 500 m, race a previous personal effort within 10% of the planned distance. One in four eligible rows gets Rook at halfway. He rows 5% faster than the slower of the prior effort and today's active first half. The personal ghost keeps its own result. The Watch follows the recording device.
- **Lifting** (`sh-rook-work-in`). One in four saved routines can bring Rook to a familiar weighted lift. He goes first, using the previous load and up to one rep either side of the previous set. Compare reps only at the same weight. His sets stay in the workout draft so resuming preserves his turn without adding to the player’s history.
- **Stakes**. Losing costs nothing. An eligible saved rowing win gives a one-in-eight chance of taking Rook’s pennant. It stays with that account on the device that recorded the row. There is no shared career record, extra XP, wager, inventory transfer or new server requirement in this release. The custom character study stays separate.

## One release decision

1. Check both pull requests against the same master revision. Preserve both lines in What's new and all unrelated entries. Check the combined app builds and the two sets of changes agree on Rook’s name and on what happens when you lose. If either encounter fails its check, hold the joint upload.
2. Verify a row with a personal ghost, Rook’s arrival, the gap and the finish on the recording screen and companion Watch. Check a saved win and an ordinary row without him. On a familiar lift, log a set, see his turn during rest, resume and complete the workout. Verify that his set never counts towards the player’s work. Try a different account to check isolation. Use controlled draws on the branch so the short release check need not wait for an encounter.
3. After approval and both merges, record both merge commits and the candidate commit together in the release receipt. Follow [A release in 20 minutes](production-runbook.md#a-release-in-20-minutes) once for the combined candidate. Check the release notes and use the normal version from the runbook. Never include the draft rowing artwork to turn the encounter on.
4. After delivery, verify the TestFlight build includes both changes. Preview the roadmap receipt with the actual app and server revisions. Include all three nodes, checking the previously hidden rowing engine explicitly. Mark only delivered behaviour live.
5. If the candidate fails before upload, hold it. For a regression after delivery, stop distribution of the affected build, keep the previous working build available where possible and ship a corrected build through the same runbook. Disable new encounters at the affected start point if needed. Preserve recorded workouts, in-progress drafts and earned pennants. These features have no remote switch.
