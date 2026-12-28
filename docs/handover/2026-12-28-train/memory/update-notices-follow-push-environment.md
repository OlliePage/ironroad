---
name: update-notices-follow-push-environment
description: "Release notices to Ollie's phone depend on the device's APNs environment and on Colima sharing only the SSD; TestFlight release gate times out under load"
metadata:
  node_type: memory
  type: project
  originSessionId: e77a04bb-c3ae-48f4-9b8d-7cffab3930ff
  modified: 2026-10-02T18:29:46.180Z
---

Since 2 Oct 2026 (PR #275) `make update` (TestFlight) sends the mapped iPhone "Ironroad update ready" once Apple makes the build available; `make update-local` still sends "Ironroad updated". Ollie wants these notices on every release.

- The Fly registration row is one per Keychain installation; a TestFlight build re-registers it as `production`, a direct Xcode install as `sandbox`. Each notice kind requires its environment, so after switching channels a notice fails ("re-registers") until the app is opened once.
- Colima on the M5 Mac shares only `/Volumes/2TB_SSD_Storage/MacOffload` with its VM, so Docker bind mounts of `~/Developer/...` fail. The push helper now builds over stdin/stdout and is cached in `.git/ironroad-updates/push-tools/` by source digest; Colima is only needed when `tools/connection/update_push_target.c` changes.
- On 2 Oct three morning TestFlight runs (3558–3560) stopped at the release script-test gate: migration-rehearsal tests hit their 20 s timeouts while the Mac was loaded. The same suite passed in 16 s later. Retry a release when load is lower before suspecting code.

- APNs keys on team 4YXXQUP56L (2 Oct): `UL25DPYGP5` "Ironroad Push", Sandbox & Production, Ironroad phone+Watch topics, at `MacOffload/Libraries/Ironroad/OperatorSecrets/` — the Mac's push-config now uses it. `Z97SZ38BJ6` is sandbox-only (old); `T5ZT2W8J8U` is Spending Stone's, production, topic-specific. A fake-token probe proves environment only, not topic. The auto-mode classifier blocks me from creating keys in the portal or rewiring another project's key; Ollie creates keys himself.
- Fly server moved to UL25DPYGP5 on 2 Oct 19:29 (release v24, Ollie ran the secrets script); before that it signed with the sandbox-only Z97 key, so server pushes to the TestFlight phone from 1 Oct were dead-lettered and are not resent.

**Why:** Ollie noticed the notices stopped after the TestFlight switch; the cause was a sandbox-only sender.
**How to apply:** if a release notice is missing, read `noticeError` in the run's `upload-state.json` first. Related: [[release-from-m5-mac]], [[new-mac-mini-m5]].
