# Watch muscle-memory result label

The Watch now marks each workout skill award whose frozen muscle-memory bonus is positive. It uses the phone's “MUSCLE MEMORY ×2” wording, keeps the existing XP precision, and never adds the bonus a second time. Legacy and unboosted awards stay plain.

This fulfils owner answer f in `docs/superpowers/specs/2026-09-23-decay-warning-ux-design.md`, following the phone implementation merged in PR #167. A combined accessibility label names the skill, displayed XP and bonus once. Like the phone, the displayed multiplier is shared by every current scoring version; a future per-version rate requires a payload change.

## Verification

The native Watch build and five focused tests passed on the existing 40 mm Apple Watch SE 3 simulator, watchOS 26.5, with zero skips. Coverage includes mixed bonuses, multiple boosted skills without level gains, absent legacy metadata, fractional XP and rendering of the production row.

The first image review rejected the 40 mm layout: long skill names and XP totals split mid-word. Those four images were preserved before changing the layout. `ViewThatFits` now keeps the horizontal row where it fits and moves whole XP onto another line otherwise, with a further stacked icon/name fallback. It does not shrink or truncate text.

After the fix, the native build and all five tests passed again. The coordinator inspected all four fresh component images at 152/198-point content widths and default/accessibility text sizes. Skill names, XP and bonus wording are intact. Independent final review inspected the 40 mm large-text image and found no merge blocker. The existing full-screen ScrollView remains unchanged.

This is native compilation, component rendering and label-string evidence. It does not establish full-screen scrolling, a real VoiceOver announcement or physical-device acceptance; those remain device walkthrough checks. No deployment or physical installation was performed.

Art and brand validation, the five project-generation tests, release-note validation and diff checks passed. The change is confined to Watch presentation and its tests; no scoring or server behaviour changed.

## Evidence and storage receipt

Owner: Codex tech-tree continuation, 28 September 2026. Source worktree:
`/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/pl-teardown-gate`, branch `codex/watch-muscle-memory-tag`.

The approved SSD mount/UUID `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851` and writability were checked before writes. Source/report growth is under 40 KB plus generated roadmap pages. The claim was published through the supported roadmap script and HTTPS mirror; the Claude Artifact tool was unavailable.

Build, package, module-cache, logs and result bundles are under the coordinator's external `Development/Scratch/ironroad/tech-tree-continuation-20260928` directory. The shared run peaked at a measured 29 GiB during the first native build and later measured 5.3 GiB retained. Its `receipt.json` records paths and retention. Final Watch evidence is `native-watch-layout.log`, `native-watch-layout-result.json` and `native-watch-layout.xcresult`; the preceding run is `native-watch.*`.

Four final PNGs are under external `Development/Scratch/ironroad/sh-watch-muscle-memory-tag/renders`. The test host received that exact absolute path through its generated xctestrun environment. The rejected PNGs are in `renders/before-layout-fix`, with a receipt and verified SHA-256 hashes; their combined size is 121,953 bytes. No whole-state copy was made.

The reused macOS-managed Watch simulator is `A196736E-0397-453D-8CCF-2F3F02A7C6B5`; its internal data root was reported before testing. No process or paired-device ownership conflict was found before use. The test host used `--watch-master-proof home` to avoid saved credentials and live connectivity. Render output remained external.

Retain unique renders until device review (coordinator, review due 30 September), resolved failure evidence for 14 days, and this small report for at least 90 days. Rebuildable output may be reviewed after successful completion and 48 hours, with active-user checks. No destructive sweep, teardown or schedule installation was performed.
