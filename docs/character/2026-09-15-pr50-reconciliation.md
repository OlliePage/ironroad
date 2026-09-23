# PR #50 reconciliation — 15 September 2026

## Scope and source

Original PR source: e59f53b. Active claim: c1ab936, ch-runtime-proof on
Codex/reconcile-avatar-proof. Integration parent: PR48 477d52f, including
master 858f482. Latest merged PR48 parent: fc7558c, including independent
image/hash/source-commit pins (716fe21) and verified external publication storage.

## Reconciliation decisions

- Preserve current app startup, existing proof routes, preview inventory data,
  background Health store wiring and normal notification behavior. Add the
  avatar launch route ahead of the existing DEBUG proof routes.
- Extend existing smoke-mode isolation to avatar-proof launch: preview settings,
  no default-world auto-connect/live-demo override, no live refreshes or push
  coordinator registration/callbacks. Normal launches retain current behavior.
- Keep current Settings scroll/navigation design and all newer controls; add
  only a DEBUG Avatar lab link using its existing settings-row component. On
  23 September the link moved below Connection & Support, above the version
  footer, so master's rows above the fold stay where its compact-layout UI test
  expects them (Workout diagnostics is asserted hittable without scrolling).
- Check isolation before foreground build-update notification handling; normal
  launches keep current update banners, isolated proofs suppress all callbacks.
- Keep both current lessons and the original rendering/device lesson.
- Use the refreshed PR48 graph and replace only ch-runtime-proof with its current
  active claim and original evidence; no other status or session is changed.
- Regenerate project with existing pinned XcodeGen 2.46.0. Its change against
  PR48 is additive 57 lines: avatar source/assets/tests and Release exclusions.
- Original converter, USDZ derivatives, shader and renderer are unchanged.
  Swift proof sources are wrapped in DEBUG; Release excludes proof assets/shader.
- Replace old internal-environment rebuild guidance with external storage policy.

## Validation and limits

Baseline source import initially lacked pxr. Installed only usd-core 26.5 into
the external run environment with Python 3.12.12; existing original README
records Python 3.11. No runtime or source assets were regenerated in-place.

Final integration gate: 67 tests and 3 subtests pass across art-validator,
roadmap/storage/publication and project-generation checks. Conversion fidelity: 5/5 pass under the original Python 3.11.14 + OpenUSD 26.5,
including exact output bytes and manifest reproduction. Python 3.12.12 passed
4/5 but changed only generated normal offsets (at most 1.14e-13), failing the
byte-equality gate. No committed output was rewritten; README now explicitly
requires Python 3.11. Both interpreter/dependency versions are recorded.
Project regenerated successfully, graph 322 nodes/build current, diff whitespace
clean. No Xcode build or native UI tests attempted: required platform components
are still owed to the parent. Previous signed-phone evidence remains historical
and does not qualify this newly integrated application. Runtime node is now paused at the native gates, with resume instructions preserved.

## Storage receipt

Owner: Codex /root/visual_reconcile for PR50.
Workspace: /Volumes/2TB SSD_Storage/MacOffload/Development/Worktrees/ironroad/pr50-reconcile
Scratch: /Volumes/2TB SSD_Storage/MacOffload/Development/Scratch/ironroad/pr50-reconcile
Venv: scratch/venv, usd-core 26.5 only, Time Machine exclusion verified.
Cache: /Volumes/2TB SSD_Storage/MacOffload/Development/Cache/uv.
Temp: scratch/tmp, converter's test-owned export directories removed on completion.
Verified volume UUID 74D12A56-7E2E-3D69-8DC7-16D8FA0AA851, writable.
Budget 2 GiB; measured scratch 225 MiB after dependency install (wheel 37.9 MiB).
Internal free 29 GiB, external 913 GiB at install preflight; parent notified about
internal warning threshold. Existing interpreter reused, automatic downloads off.
No original-workspace input clone, new native toolchain or internal cache created.
Final logs: scratch/integration-tests-final.log and scratch/conversion-tests-py311.log.
Earlier 3.12 failure logs remain as the version-drift evidence.
Keep logs and this receipt through review; parent owns venv cleanup after native
qualification. Review deadline 2026-09-29. No remote push/merge/publication.

## Diagnostic artifact receipt update

The run created a second external environment, scratch/venv311, with the
existing Python 3.11.14 interpreter and USD 26.5; Time Machine exclusion applied.
Final scratch size 453 MiB including both environments and diagnostic-export.
The diagnostic export reads only four committed GLBs (base body, clips,
iron cuirass, ash spear) plus the converter; output is three derived USDZs,
a small manifest and decoded diff files. Its purpose was to isolate the
Python-version reproduction failure; original inputs were never copied or edited.
Accepted result: original Python 3.11 reproduces bytes exactly. Parent may remove
venv (3.12) and diagnostic-export after preserving this receipt; retain venv311
if further native/asset review needs it. Review deadline remains 2026-09-29.
Final conversion log: scratch/conversion-tests-py311.log.
A diagnostic weak-reference misuse crashed the 3.12 inspection process before
retrying with retained stage objects; OpenUSD wrote a 198-byte OS diagnostic to
/var/folders/3v/2ghgtnzd08qf8mx7kdsdfxf80000gn/T/st_python.9472 despite TMPDIR.
This is a small OS diagnostic exception, not relocated cache or source work.

## Reviewed handoff and native gate pause

Independent integration review reported no code blockers. Current native
Debug unit/UI tests, avatar isolated-launch notification callbacks, and Release
compile/resource-exclusion checks remain required before merging PR50. Previous
phone evidence is historical. The required native platform gate is unavailable
in this session; ch-runtime-proof is explicitly paused with its remote branch
and resume instructions preserved. No native build is claimed.

Current master 6816b17 includes merged PR48 and its merged visual/full-game
roadmap statuses. PR50 is retargeted to master after a normal fast-forward
update of its existing remote branch; no original commit history is rewritten.

Publication verified: master 741b6d3 contains the paused runtime node and merged
visual/full-game nodes; the public mirror source.json records that exact master
commit. PR50 is open against master, with its existing remote history preserved.
The mirror was published through the supported HTTPS remote override using
existing GitHub authentication after SSH key authentication failed. No global
credential or Git configuration was changed.
