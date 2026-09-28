# Watch muscle-memory result label

Node: `sh-watch-muscle-memory-tag`. Status: implementation awaiting native
verification. The node stays active; this receipt is not acceptance evidence.

The accepted requirement is owner answer f in
`docs/superpowers/specs/2026-09-23-decay-warning-ux-design.md`: the workout
summary identifies each skill whose session award included muscle memory.
The phone implementation from PR #167 supplies the wording and capsule style.

`WatchOutcomeSkillAwardRow` preserves the Watch's existing icon/name/XP line
and adds `MUSCLE MEMORY ×2` beneath it only when that award's stored
`muscleMemoryBonusXP` is positive. It keeps the Watch's existing one-decimal
XP precision. The combined accessibility label names the skill, displayed XP
and bonus once. Legacy awards decode an absent bonus as zero and stay plain.
The bonus is already included in the award and is never added again.

The tag uses existing progress/inset colours and capsule styling, with a
10-point caption that scales with text size. The existing row and scroll
container can grow vertically. No artwork, scoring, API, notification,
haptic or render-acknowledgement behavior changes. Like the phone, the
multiplier comes from the default shared by every current scoring version;
a future per-version multiplier needs a payload change before either client
can present that historical rate.

## Verification pending

Five Watch tests were written before production changes, but have not run.
The coordinator explicitly reserved the native build/simulator slot for
Flee and collection verification. This overrides executing the usual TDD
red/green cycle now; neither a failing run nor a passing run is claimed.

Tests cover per-skill bonus association, multiple boosts without level gains,
legacy decoding, and spoken/displayed fractional XP without double counting.
The renderer uses the actual production row for mixed bonuses and a long
skill name at 152/198-point content widths, default and accessibility text.
It exports four PNGs to an injected absolute output directory (otherwise the
existing Watch test cache pattern); nonblank
pixels are only a rendering sanity check, not proof of readable layout.

Before branch release, run the focused `IronroadWatchTests` suite, inspect
the four images, and verify native result scrolling on a small Watch. Check
full wording, row association, skill-name/XP clipping, large text and the
combined accessibility announcement. Real VoiceOver and physical-device
acceptance must remain separate from helper tests and simulator evidence.
Follow with the repository's required finish checks once, recording results
and any limitation here. Do not label the node branch/merged/live before
its corresponding evidence exists.

Lightweight checks completed before the native slot: art validation passed;
brand validation checked 4,875 maintained files; project regeneration check
passed with its five Python tests and no project diff; `git diff --check`
passed; AGENTS.md and CLAUDE.md remain identical. Swift tests and visual
acceptance remain pending, not implied by these checks.

Native handoff: project `Ironroad.xcodeproj`, scheme `IronroadWatch`, test
target `IronroadWatchTests`, focused suite `WatchMuscleMemoryTagTests`.
Read-only inventory found the existing Apple Watch SE 3 (40mm), watchOS
26.5, UDID `A196736E-0397-453D-8CCF-2F3F02A7C6B5`, shut down (last boot
2026-09-27T18:38:34Z). No process referenced that UDID in the inspected
process list. Recheck ownership immediately before using it. This audit
did not boot it or run any simulator action beyond inventory queries.

## Storage and ownership

Owner: Codex review_cleanup, coordinated by the parent session, 2026-09-28.
Source: existing SSD worktree `pl-teardown-gate`, branch
`codex/watch-muscle-memory-tag`. Plan and prior audit receipts remain under
`MacOffload/Development/Scratch/ironroad/pl-teardown-review-20260928`.

Before source writes: SSD mounted writable with UUID
`74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`, free 215,560,978,432 bytes. New
source/test/report data is under 30 KB plus rebuilt roadmap pages. No
dependencies, builds or simulator actions occurred during implementation.

The claim was committed as `77921538` and published using the supported
roadmap script, master `69b664b8`, HTTPS page mirror. No Artifact tool was
available; the script published its supported preview and GitHub mirror.

Set the test process's `IRONROAD_WATCH_RENDER_OUTPUT` to verified external
`MacOffload/Development/Scratch/ironroad/sh-watch-muscle-memory-tag/renders`.
The repository's acceptance tools already inject test-runner variables with
the `TEST_RUNNER_` prefix; use `TEST_RUNNER_IRONROAD_WATCH_RENDER_OUTPUT`
when invoking the native test runner. Expected output is four PNGs, under
5 MB. A supplied but unwritable path fails the test instead of silently
writing elsewhere.

If simulator sandboxing prevents that supported injection from writing,
stop and record its actual `Library/Caches` location before choosing the
OS-managed fallback. The candidate simulator data root is internal at
`/Users/olliepage/Library/Developer/CoreSimulator/Devices/A196736E-0397-453D-8CCF-2F3F02A7C6B5/data`.
No existing Ironroad data container was found in its container metadata;
`simctl get_app_container` refuses lookup while it is shut down (code 405),
so an exact future app-container UUID cannot be claimed now. Resolve it
after the authorised install, before the rendering test. The coordinator
owns that pending check. No dependency copies, destructive sweep, teardown or schedule work is
authorised by this feature. Retain the small report at least 90 days and
carry unresolved rendering artifacts until acceptance.
