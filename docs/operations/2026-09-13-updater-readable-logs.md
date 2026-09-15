# Readable app update progress

`make update` shows simple INFO messages for fetching, building, installing and
verifying. Repeated receipt writes no longer print repeated installation phases.
Long commands report activity every 20 seconds, even while compiler output is
hidden. The final summary still confirms each device and its notification result.

All command output streams to the existing saved log. A failed or timed-out
command shows an ERROR message and its most recent raw output, limited to 40
lines and 12,000 characters. The saved log retains the complete output. Detached
workers preserve both progress and raw output without duplicating error excerpts.
Private notification transport and its protected provider output are unchanged.

Verification: `make test-updater` passes 32 tests. Real subprocess checks prove
raw output reaches the saved log before exit, successful output stays off the
terminal, INFO activity reaches the terminal before a slow command exits, and
failed-command excerpts are bounded while the full output remains saved.
Timeout cleanup, interruption, partial Watch failure, signed-product identity,
retry behavior, private push transport and dirty checkout isolation remain green.

This changes the local updater only; no app rebuild or install is required to
use the quieter terminal output. The roadmap mirror is published with the
repository script; the separate Claude Artifact tool is unavailable here.
