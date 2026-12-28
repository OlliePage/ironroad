---
name: testing-never-eats-the-day
description: "Ollie is furious about hours lost to tests; one joined version, one test at the end, then release; 30 minutes a day per branch"
metadata:
  type: feedback
---

On 28 Dec 2026 about 6 of 7.5 overnight hours went on slow commands, mostly tests, while nothing reached Ollie. "This is absolutely unacceptable… this is a hobby app. I am the only user." and "We need to never have this happen ever again."

**Why:** each stage (build, whole workout, boards, try to break it) reran the same suites, and nobody was building the next piece.
**How to apply:** follow "Testing: my time comes first" in the global CLAUDE.md. Never write a workflow whose stages each run the full suites. Ollie said yes to dropping "never skip or delete a test to save time" and to removing tests that add little. The limit is enforced by `~/.claude/hooks/test-budget.py`. See [[ship-small-and-often]], [[train-in-ironroad-build]].
The limit finds the branch from a plain `cd /full/path` on its own line. `cd /path || exit 1` or a `$VAR` path is not read, and the time is charged to the session's own folder instead: check which branch was charged before believing a stop, and never use this to dodge a real one.
With ten parts building side by side (28 Dec 2026), Ollie ruled: "When I just release them all and do one test at the end, that captures everything." So several finished parts are joined on one branch, built once, tested once and released together; never a build or test run per part, and never a request for more test minutes per part.
