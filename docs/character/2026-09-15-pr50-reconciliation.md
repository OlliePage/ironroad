# PR #50 reconciliation — 15 September 2026

## Scope and source

Original PR source: e59f53b. Active claim: c1ab936, ch-runtime-proof on
Codex/reconcile-avatar-proof. Integration parent: PR48 477d52f, including
master858f482. Later PR48 review fixes will be merged before handoff.

## Reconciliation decisions

- Preserve current app startup, existing proof routes, preview inventory data,
  background Health store wiring and normal notification behavior. Add the
  avatar launch route ahead of the existing DEBUG proof routes.
- Extend existing smoke-mode isolation to avatar-proof launch: preview settings,
  no default-world auto-connect/live-demo override, no live refreshes or push
  coordinator registration/callbacks. Normal launches retain current behavior.
- Keep current Settings scroll/navigation design and all newer controls; add
  only a DEBUG Avatar lab link using its existing settings-row component.
- Check isolation before foreground build-update notification handling; normal
  launches keep current update banners, isolated proofs suppress all callbacks.
- Keep both current lessons and the original rendering/device lesson.
- Use the refreshed PR48 graph and replace only ch-runtime-proof with its current
  active claim and original evidence; no other status or session is changed.
- Regenerate project with existing pinned XcodeGen2.46.0. Its change against
  PR48 is additive57 lines: avatar source/assets/tests and Release exclusions.
- Original converter, USDZ derivatives, shader and renderer are unchanged.
  Swift proof sources are wrapped in DEBUG; Release excludes proof assets/shader.
- Replace old internal-environment rebuild guidance with external storage policy.

## Validation and limits

Baseline source import initially lacked pxr. Installed only usd-core26.5 into
the external run environment with Python3.12.12; existing original README
records Python3.11. No runtime or source assets were regenerated in-place.

59 art-validator, roadmap and project-generation tests pass before latest
PR48 review fixes. Conversion fidelity results are recorded below at handoff.
Project regenerated successfully, graph322 nodes/build current, diff whitespace
clean. No Xcode build or native UI tests attempted: required platform components
are still owed to the parent. Previous signed-phone evidence remains historical
and does not qualify this newly integrated application. Runtime node stays active.

## Storage receipt

Owner: Codex /root/visual_reconcile for PR50.
Workspace: /Volumes/2TB SSD_Storage/MacOffload/Development/Worktrees/ironroad/pr50-reconcile
Scratch: /Volumes/2TB SSD_Storage/MacOffload/Development/Scratch/ironroad/pr50-reconcile
Venv: scratch/venv, usd-core26.5 only, Time Machine exclusion verified.
Cache: /Volumes/2TB SSD_Storage/MacOffload/Development/Cache/uv.
Temp: scratch/tmp, converter's test-owned export directories removed on completion.
Verified volume UUID74D12A56-7E2E-3D69-8DC7-16D8FA0AA851, writable.
Budget2GiB; measured scratch225MiB after dependency install (wheel37.9MiB).
Internal free29GiB, external913GiB at install preflight; parent notified about
internal warning threshold. Existing interpreter reused, automatic downloads off.
No original-workspace input clone, new native toolchain or internal cache created.
Logs: scratch/integration-tests.log, scratch/conversion-tests.log.
Keep logs and this receipt through review; parent owns venv cleanup after native
qualification. Review deadline2026-09-29. No remote push/merge/publication.
