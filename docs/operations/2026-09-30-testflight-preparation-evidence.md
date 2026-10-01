# Internal TestFlight preparation tooling evidence

Scope: local archive/export command and owner documentation. No archive, export,
Apple upload, certificate creation, device install or server deployment was run.
No in-app change; release-log entry is not applicable to this owner tooling.

Validation on the implementation branch:

- Initial new-module RED: expected missing-module failure before implementation.
- Review RED: two secret-file assertions and storage-receipt assertion failed
  before the corresponding hardening.
- GREEN: 11 preparation tests passed, covering the six-bundle fixture, wrong or
  missing widget, malformed versions, secret/test/unexpected bundles, wrong
  distribution APS/team/debugger entitlement, shared capabilities, storage guard,
  local-only export and audit-before-export failure ordering.
- Existing 81 updater tests passed; direct-update code is unchanged.
- `git diff --check` passed.
- Independent parent and Spending Stone archive-agent source review found no
  blocking issue in the bounded local-only path; storage receipt observations
  were addressed and retested.

Run logs: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/testflight-prepare/`:
`red.log`, `review-red.log`, `testflight-green.log`, `updater-green.log`.

Actual Xcode archive/export and Apple validation remain unverified. An owner
upload through Organizer can re-sign again and must preserve Internal Only and
version settings; local export success will not prove that upload or device
acceptance. Follow `testflight.md` for phone/Watch retention and production push
checks after the eventual TestFlight installation.

Storage owner: Codex testflight-prepare, 30 September 2026. SSD UUID verified
`74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`, writable. Worktree:
`/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/testflight-prepare`.
All test fixtures/logs use the above external scratch with process-local TMPDIR
and Python bytecode disabled. No dependencies or build caches were created for
this implementation. Tests remove their fixtures; logs and review worktree are
retained for PR/owner follow-up. Initial free SSD 80 GiB, internal 165 GiB;
post-tests SSD 78 GiB, internal 165 GiB. Measured worktree 944 MiB and
scratch 496 KiB before roadmap publication; concurrent work changed SSD
availability during the session. Retain this evidence
for at least 90 days, and review disposable logs after acceptance; do not delete
active or unresolved work. No diagnostic source copies were made.
