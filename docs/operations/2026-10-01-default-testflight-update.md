# Default updates through TestFlight

`make` and `make update` now call the existing audited TestFlight uploader.
The foreground alias shares the same target, so naming both uploads once.
`make update-check` checks Apple access and the existing automatic internal group.
`make update-local` / `make update-device` preserve direct installation;
`make update-local-check` preserves installed-version checks. Recovery messages
from the local updater name the local route. Mixed release/device goals fail
before either route runs. The release-log courtesy warning precedes release tests.

## Verification and limits

The complete script suite passes: 195 tests, two existing skips. The 49 TestFlight
and routing tests cover real Make invocation with a fake executable, failure
propagation, single invocation for aliases, existing uploader dispatch, storage
identity, and the existing mocked upload/audit/availability/recovery pipeline.
`git diff --check` and roadmap generated-page verification pass.
No archive, Apple upload, tester change, device install or backend deployment was
performed. Actual delivery still requires merged app source, credentials,
signing, the full Swift release gate, Apple processing and internal availability.
Physical installation remains a separate TestFlight/device acceptance step.

## Storage and retention

Parent preflight verified mounted UUID F4A058E2-EB97-4268-A3B0-E4D8147C3AD2.
Worktree: `/Volumes/1TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/update-testflight`
(944 MiB); owned scratch: `/Volumes/1TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/sh-update-testflight`
(under 1 MiB; script-test logs and automatically removed test fixtures).
After writes: external free 874 GiB, internal free 20 GiB. No native builds or
new package environments/caches were created. Owner: Codex/update-testflight.
Retain logs for 90 days (review 2026-12-30); retain worktree until PR disposition.
No diagnostic source/state copies or other sessions' artifacts were removed.

The TestFlight runtime now uses the approved 1 TB SSD identity. Other SSD path
migration work remains separate; old 2 TB receipts were not rewritten or moved.
The existing shared pre-push hook was preserved. Its roadmap scratch override
points to this run's verified external scratch, avoiding the old default mount.
Graph and pages travel in this PR under the global no-direct-master rule.
No Claude Artifact publishing tool is available in this session; the live preview
has not been republished. This node is branch-qualified, not merged or live.
