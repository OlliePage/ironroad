# The iPad's list stays still: version 68.1, 30 December 2026

**Version 68.1 is build 3670, on TestFlight since 11:12 on 30 December 2026**, made from `9d0073d02` on the M4 Mac mini.
**The server did not change:** it stays on version 68, from `e34aff4b2`.

## What is new

- **On iPad, the list of routines in Train stays still when one is ticked (813).**

## Authority

Ollie, 30 December 2026: "yes release", asked whether to release 68.1 now or leave it for the next version.

## Checks

- The release's own tests passed: the package tests, and the app tests for iPhone and Watch.
- The iPad test that found the fault, and the journey of a workout with no signal, passed on the branch.
- Apple finished with the build. That took 20 minutes this time, and the upload 10.

**Not checked:**

- Version 68.1 on a real iPad.
- `make -C tools app-check-full` was not run again: it ran on version 68 the evening before, and this is one small change.
- The notice of a new version could not be sent: this Mac has no push set-up.
