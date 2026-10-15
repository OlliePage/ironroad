# A floating resource bar on every screen, and a shell that never clips or squashes

**Status:** Not built. Brief written 5 October 2026 so this is picked up in due course. This draft PR is its tracking home: build it on this branch (roadmap node `sh-shell-floating-bar`), tick the checklist, then mark the PR ready.

## Summary

The four-number bar (Hitpoints, Power level, Energy, Kinetics) will float as a pill above the content on every tab, stay fixed while the content scrolls beneath it, and be draggable anywhere inside the framed area between the two rows of tabs and the two stone pillars. The same card (PC5 in the audit plan, where "PC" stands for punchcard, one fix-at-the-root work package per cause) also stops the panel cutting headings in half at its bottom edge, stops the keyboard squashing the panel to one line, replaces the dashes shown before connecting with a plain "not connected" state, and settles whether the Settings panel really closes on an upward swipe. It matters because the bar currently appears on some tabs and not others, and the player cannot tell why. It waits for nothing that is unbuilt; it should be coordinated with draft PR #318 (the one-paste connect work), which also touches the unconnected presentation.

## What the player sees today

The 3 October audit recorded six findings on this card. The captures are in `design/reviews/2026-10-03-app-audit/before/`, and the canvas Ollie reviews is https://claude.ai/artifact/A5914tKZUcovcV7TP3HPES (artboards "Home, top and scrolled", "Skills", "Equipment" and "Settings with the keyboard open").

| Finding | Register title | Capture |
|---|---|---|
| F02 | "Dashes for hitpoints and Kinetics before anything is connected." | `00-first-launch-gate.jpg` |
| F06 | "Headings cut in half by the panel's bottom edge." | `13-home.jpg` |
| F10 | "The keyboard squashes the panel to one line." | `05-settings-connection-keyboard.jpg` |
| F19 | "The resource capsule disappears on Skills only." | `15-skills.jpg` |
| F35 | "The capsule drops Power level on Equipment." | `23-equipment.jpg` |
| F49 | "An upward swipe once closed the panel instead of scrolling." Status `unproven`: seen once, no capture. | none |

Current master behaves as follows, read from the code. The bar is `PhoneResourceIsland` (`Apps/iOS/PhoneRootScreen.swift:1672`), a 52-point capsule that is not floating at all: it is a row in the shell's bottom `VStack` (`:345-354`), docked directly above the bottom tab row, and `wellFrame` for the panel is shortened by 52 points whenever it shows (`:317`). It is hidden on Skills and in fights by `showsResourceIsland` (`:79`), and it omits Power level on Equipment through `showsFitness: shell.openDestination != .wornEquipment` (`:346-348`). Hitpoints, Energy and Kinetics fall back to the literal "—" (`:1682,1687,1688`). The 13 September ruling that created the Skills and Equipment exceptions is recorded in `docs/product/2026-09-13-fitness-wiki.md` (lines 14 to 18); Ollie's 4 October rulings below replace it.

## Ollie's decisions

All on 4 October 2026, in this order, and the last one wins:

- "lets put the bar back on equipment, as its consistent. and skills too infact. I would rather consistency. it can be a flouting pill on all screens"
- "total level stays where it is. the pill floats above it"
- "user should be able to touch the resource bar to move it around in the boundary of the stone pillars / within the screen that is buttressed between the two rows of tabs on the top and bottom. Stay fixed, content scrolls beneath it"

The bar shows four numbers (Hitpoints, Power level, Energy, Kinetics), groups thousands with commas, and keeps the phone Kinetics count at 17pt and the Watch at 13pt. On 3 October Ollie also confirmed that the phone and Watch disagreeing about the headline number is a bug; that is already fixed by the Power-level headline work in TestFlight 3568.

## What to build

**The player-facing scope.**

1. The pill appears on every tab, including Skills and Equipment, with all four numbers each time. Total level stays at the foot of the Skills grid where it is now (`Apps/iOS/PhoneSkillGridScreen.swift:54`, the line "Total level: N"); the pill floats above it and does not move it.
2. The pill floats over the panel instead of taking a row from it. The panel gets its full height back, and content scrolls beneath the pill. Because content will pass under it, the panel's bottom edge needs a short stepped fade and a matching bottom margin on scrolling content, so a final row can always scroll clear.
3. The player can touch and drag the pill. It cannot leave the framed area: horizontally between the two stone pillars, vertically between the top tab row and the bottom tab row. It stays where it is dropped across tab changes and launches, and does not obscure the tab rows. The default position is where the bar sits today, centred above the bottom row.
4. Before anything is connected the pill shows no dashes. It shows one plain "not connected" state that opens Settings at Connection when tapped. Use #318's wording and its opener, not new wording. A connected value the server has not yet answered is the only remaining case for a dash [ASSUMPTION: a short-lived dash while loading is acceptable, since the audit complained only about the unconnected case].
5. Headings are no longer cut in half by the panel edge (F06): the fade above covers this, and the guard test checks it.
6. Opening the keyboard in Settings leaves the shell's frame untouched and scrolls the focused field into view (F10).
7. Reproduce F49 on the simulator. If it reproduces, fix it; if not, mark it `not-a-fault` in the register with the reason.

**Technical approach.**

- Add one `ShellChrome` value (a single description of what the chrome shows, so no destination decides for itself). The closed reference PR #286 has a working one at `Apps/iOS/WorldMap/PhoneShellOverlay.swift:25-100` on `origin/claude/eloquent-mccarthy-pzms2x`, with `Capsule`, `Fact`, `facts(for:)`, `reading(...)`, a stepped four-band viewport fade (`fadeBandOpacities`, `PhonePanelViewportFade`) and tests in `AppsTests/iOS/PhoneShellLayoutTests.swift` and `Tests/IronroadCoreTests/ShellChromeScanTests.swift`. The comparison file `/Users/olliepage/Developer/ironroad/.claude/state/audit-branch-comparison.md` judged the root fix and unit tests good, the F06 fade sound but its guard weak (it tested constants, not a clipped heading), and the F10 behaviour unverified. That branch kept the 13 September omissions "unchanged on purpose" in `ShellChrome.omittedFacts`; Ollie has now ruled, so this build deletes that table and the Skills and Equipment exceptions instead.
- The reference branch was written against an older master, so port by reading, not by cherry-pick. In particular do not port its "NOT CONNECTED YET" label; take #318's `ConnectionCopy.promptTitle`.
- On current master the places to change are: `showsResourceIsland` (`PhoneRootScreen.swift:79`), the `wellFrame` subtraction (`:317`), the docked island in the bottom `VStack` (`:345-354`), `PhoneResourceIsland` (`:1672-1711`), the fitness-guide popup, which positions itself from the island's anchor and a hard-coded `well.maxY - 52 - 145` (`:371-378`, anchors in `Apps/iOS/PhoneFitnessGuide.swift:4-15`), and the panel's clip (`Apps/iOS/WorldMap/PhoneShellOverlay.swift:196-201`, `.clipped()` after `.padding(12)`).
- Draw the pill in an overlay above `PhoneShellOverlay` and below the tab rows, positioned from a stored offset clamped to `PhoneShellOverlayLayout.wellFrame(in:inFight:)` (`PhoneShellOverlay.swift:15`), whose constants `topRailHeight` 79, `bottomRailHeight` 85 and `sideRailWidth` 4 already define the framed area. Use a `DragGesture` with a minimum distance, so a tap on a number still opens its destination (Hitpoints and Energy open Home, Power level opens the fitness guide, Kinetics opens Inventory). Persist the offset as a fraction of the well, not points, so it survives a different phone size [ASSUMPTION: UserDefaults is enough].
- Move the fitness-guide popup to follow the pill's actual frame via the existing `fitnessAnchor("island")` preference, and drop the hard-coded 52 and 145 arithmetic.
- Keyboard: the shell's `GeometryReader` (`PhoneRootScreen.swift:252`) is resized by the keyboard safe area, which is why the panel collapses; the repository has no `ignoresSafeArea(.keyboard` anywhere. Apply it to the shell and give Settings' scroll content a keyboard-aware bottom inset with `ScrollViewReader` so the focused field scrolls into view. Settings text fields are in `Apps/iOS/SettingsScreen.swift` (the URL field at about `:328`, number pads at `:736,761`). `PhoneRootScreen` already tracks `keyboardVisible` (`:57,572-575`) to defer other presentations; keep that.
- Kinetics counts: the pill keeps the shared `CountFormat.whole` (`Sources/IronroadCore/XPFormat.swift:29`) so thousands carry commas, and the Kinetics number stays 17pt, matching `Apps/Shared/KineticsViews.swift:67`.
- The Watch has its own island (`Apps/watchOS/WatchResourceIsland.swift`); it is not draggable and is not in this card, but its unconnected dashes (`:25,33,37,40`) should follow the same "not connected" rule so the two do not disagree.

## Out of scope

- Watch complications and any stat other than the four (see `nt-watch-stat-complications`).
- The connection screen itself, the setup-code paste and link or QR codes (`sh-connection-setup` and #318).
- Making the bar customisable beyond position: no choosing which numbers it shows.
- Any accessibility work: no VoiceOver labels, hints or actions, and no larger-text layouts. Keep only `.accessibilityIdentifier` (the current `phone.resources.island` and `phone.resources.<icon>` identifiers stay, because UI tests use them).
- The in-frame detail containers (that is `sh-detail-screens`).

## Depends on and blocks

- Depends on `sh-audit-punchcards` (merged): the register, the capture runbook and the shipped cards PC2 to PC4 and PC8.
- Coordinate with draft PR #318 (`sh-first-run-truth-core`): it adds `PhoneConnectPrompt`, `ConnectionCopy` and the `openConnection` environment value, and edits `PhoneRootScreen.swift` and `SettingsScreen.swift` heavily. Build after #318 lands or rebase onto it, and reuse its not-connected wording.
- Coordinate with `sh-connection-setup`, which edits the same Settings Connection page: only the keyboard and scroll behaviour here, none of its layout.
- Blocks `qa-audit-closeout`, which cannot close F02, F06, F10, F19, F35 and F49 until this lands.

## References

- Register: `docs/product/2026-10-03-app-audit-register.json` (F02, F06, F10, F19, F35, F49; root R5).
- Plan card PC5, "One chrome contract for the shell": `docs/superpowers/plans/2026-10-03-app-audit-punchcards.md`. Its guard: `ShellChromeTests` iterates every `ShellDestination` and asserts four capsule facts and no dash when unconnected; a UI test focuses a Settings field and asserts the rail frames are unchanged; a UI test asserts no destination's first hidden section starts within 20pt of the clip; a UI test reproduces F49.
- Earlier ruling being replaced: `docs/product/2026-09-13-fitness-wiki.md`.
- Captures: `design/reviews/2026-10-03-app-audit/before/00-first-launch-gate.jpg`, `05-settings-connection-keyboard.jpg`, `13-home.jpg`, `15-skills.jpg`, `23-equipment.jpg`; runbook `design/reviews/2026-10-03-app-audit/capture-runbook.md`.
- Canvas: https://claude.ai/artifact/A5914tKZUcovcV7TP3HPES.
- Reference implementation: closed PR #286, `origin/claude/eloquent-mccarthy-pzms2x`, files `Apps/iOS/WorldMap/PhoneShellOverlay.swift`, `Apps/iOS/PhoneRootScreen.swift`, `AppsTests/iOS/PhoneShellLayoutTests.swift`, `Tests/IronroadCoreTests/ShellChromeScanTests.swift`; comparison `/Users/olliepage/Developer/ironroad/.claude/state/audit-branch-comparison.md`.
- Existing tests to extend: `Tests/IronroadAppOrchestrationTests/ShellOverlayPresentationTests.swift` (destination and overlay behaviour) and `Tests/iOSUITests/IronroadUISmokeTests.swift` (Settings scroll helpers at about `:541-577`).
- Repository rules: `CLAUDE.md` (no accessibility work, release log) and `HANDOVER.md`.

## Acceptance and proof

- On every tab (Map, Home, Skills, Log, Challenges, Inventory, Equipment, Wiki, Settings) the pill shows all four numbers, with commas for thousands, and the panel behind it has its full height.
- Dragging the pill moves it; it stops at the pillars and at both tab rows; it stays after switching tabs and relaunching; tapping a number still goes where it went before.
- With nothing connected there is no dash; the pill shows the not-connected state and opens Connection.
- Opening the keyboard in Settings leaves the top and bottom rows exactly where they were, and the focused field is visible.
- No heading is cut in half at the panel's bottom edge on Home, Log or any tab.
- F49 is either reproduced and fixed, or recorded `not-a-fault` with the reason.
- Guards (each fails if the problem returns): a `ShellChromeTests` over every `ShellDestination` asserting four facts and no dash when unconnected; a UI test that focuses a Settings field and compares the rail frames before and after (a source scan cannot prove the keyboard behaviour); a UI test that drags the pill to each corner and asserts it stays inside the well; a UI test that scrolls the Log and asserts no heading is clipped within the fade band.
- After captures, saved to `design/reviews/2026-10-03-app-audit/after/PC5/` using the capture runbook: the gate, Skills, Equipment, Settings with the keyboard open, Home, and Home with the pill dragged to the top.
- Release-log line for `Apps/Shared/releases.json`: "Your four numbers now float on every screen, and you can drag them out of the way."

## Open questions for Ollie

- When the pill is dragged over a screen's own controls, should it ever snap back, or does it stay exactly where he leaves it? The default proposed here is to stay put.
- Should the not-connected pill read the same as #318's "NOT CONNECTED" prompt, or stay as a quiet padlock with no words? The default proposed here is #318's wording.

## Checklist

- [ ] Claim the node (`python3 tools/roadmap/claim.py sh-shell-floating-bar "..."`) and confirm #318's state; rebase onto it if merged.
- [ ] Add `ShellChrome` (four facts on every destination, one unconnected state) and delete the Skills and Equipment exceptions; unit tests over every `ShellDestination`.
- [ ] Move the bar out of the bottom `VStack` into a floating overlay with a clamped drag and a persisted position; re-anchor the fitness-guide popup.
- [ ] Add the panel's bottom fade and content margin; UI test for clipped headings.
- [ ] Stop the keyboard resizing the shell and scroll the focused Settings field into view; UI test comparing rail frames.
- [ ] Reproduce F49 on the simulator; fix it or record `not-a-fault` in the register.
- [ ] Update the register statuses and guard names for F02, F06, F10, F19, F35, F49.
- [ ] Take the after captures into `design/reviews/2026-10-03-app-audit/after/PC5/`.
- [ ] Add the release-log line, ship a TestFlight build, update the audit canvas, release the roadmap node.
