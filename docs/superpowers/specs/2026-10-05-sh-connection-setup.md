# Connecting without a developer screen, including setup codes by link or QR

**Status:** Owner-selected paste/status slice implemented and branch-verified, 15 October 2026. The PR stays draft and roadmap node `sh-connection-setup` stays active while the remaining acceptance below is outstanding.

Verification: [80 native tests and 9 focused UI tests passed](../../qa/2026-10-15-connection-setup-paste-status.md); normal bundled Connect is covered too.

## Owner scope, 15 October 2026

- Defer setup links and QR codes, including expiry and server exchange design.
- Improve the existing paste path, connection status and confirmation before replacing a working connection.
- Keep Developer settings available, folded by default, including in TestFlight.
- Existing results wait for the player after a connection change; preserve cold-launch behaviour.
- Camera handling is the initial route if link work resumes; no in-app scanner in this slice.
- Simulator checks show engineering progress; physical TestFlight acceptance and final audit captures remain separate.

The original full brief follows. Its historical “not built” and prerequisite statements must be read against this narrower scope and current master; PR #318 has merged.

## Summary

A player connecting Ironroad to the server should see a plain "connected" line and one place to put a setup code, not a Prod/Dev switch, a raw web address and three key fields. The iPhone's own password sheet should never cover a key field, and connecting should never throw the player into an inbox of twenty cards. On top of that, Ollie ruled on 4 October that a setup code may arrive by link or QR code, so connecting becomes one tap on a link or one scan of a code. This is audit card PC9 (the plan's ninth punchcard) and it builds on draft PR #318, which already makes a pasted setup code connect in one step and puts that paste at the top of Settings, Connection. It waits for #318 to land.

## What the player sees today

All captures are in `design/reviews/2026-10-03-app-audit/before/`. The canvas is https://claude.ai/artifact/A5914tKZUcovcV7TP3HPES; the artboards are "Connecting" (the Settings connection page and its sheet) and "Inbox, after connecting".

- **F08**, "Players see a Prod/Dev switch and the raw server address." Capture `04-settings-connection.jpg`: Settings, Connection shows a segmented Prod and Dev switch, the sentence "Your training. Written once and never rewritten.", the address "https://ironroad.fly.dev" and an "Access details" row, all in stock iPhone list styling inside the pixel frame. The page is `connectionPage` in `Apps/iOS/SettingsScreen.swift` (about `:294` on current master). Prod and Dev are `ServerWorld.production` and `.dev` (`Apps/Shared/ServerWorld.swift:30-47`). A TestFlight build carries no stored keys (the release procedure refuses to bundle them, and the 9 September release receipt checks their absence in `docs/operations/2026-09-09-workout-slice-release.md`), so every player sees the world picker and the address. The page shows the same controls whether or not the build carries keys; only the line "Access is included in this build." (`BundledWorlds.isAvailable`, `Apps/Shared/BundledWorlds.swift:55`) differs.
- **F09**, "Three key fields; the setup code is hidden inside them." The three fields (Access key, App write key, Notification write key) sit under "Access details". On current master the setup code is inside that disclosure too. Draft PR #318 moves the setup code to the top of the page, with Paste and a Connect button, and makes it connect at once (`SetupCodeConnector`, `Apps/Shared/SetupCodeConnector.swift` on `origin/claude/sh-first-run-truth-core`), so the "hidden" half is fixed there. The three key fields and the picker are still on the page behind the disclosure.
- **F11**, "iOS 'Use Strong Password?' covers the key field." Capture `07-settings-strong-password-sheet.jpg`. All three key fields are `SecureField`s with `.textContentType(.password)` (`SettingsScreen.swift:408-421` on current master), so iOS offers to generate a password over them.
- **F12**, "The inbox opens itself with 20 unread cards." Capture `08-notifications-after-connect.jpg`. Saving a connection changes the connection identity, and `PhoneOutcomeInbox.invalidate(connection:)` (`Apps/iOS/PhoneOutcomeInbox.swift:296-321`) re-arms the launch rule (`launchEvaluationRequested = true`). `launchRule(for:)` (`:351-358`) opens the inbox itself when four or more cards are unseen. A player who has just connected, with a long history waiting, is therefore thrown into a full inbox.

## Ollie's decisions

- 4 October 2026, on the #283 split: "a link or QR code may carry a setup code". The same day the Map tab stays visible but locked, and the Energy multiplier is on in production; neither changes this card.
- 7 September 2026, recorded in `Apps/Shared/SetupCode.swift` and `Apps/Shared/BundledWorlds.swift`: pasting four values into a game is not something a person should do, and no app anyone uses asks for it. The setup code was created for that reason.
- 3 October 2026 and after: show, don't tell. Onboarding and explainers are illustrated tap-through frames with few words; the connect prompt and the welcome sequence belong to #283 and #318.
- No other ruling is recorded. In particular, nothing is recorded about whether the developer controls (the world picker, address and keys) should remain reachable in TestFlight builds; see the open questions.

## What to build

**Player-facing scope.**

1. The Connection page leads with one status line in the words the welcome uses ("Connected to Ironroad.", "Connected to the test world.", "Connected to your server.", or "Not connected yet."), then the setup code area from #318. The Prod/Dev picker, the address and the three key fields move under a folded "Developer settings" section, closed by default.
2. A build that carries keys offers only the worlds it carries keys for, by name; a build without keys (every TestFlight build) shows the setup code and nothing else above the fold, because a code names its own world.
3. The key fields stop triggering the iPhone's password suggestions.
4. Connecting never opens the inbox by itself. Whatever the connected world already holds waits behind a banner ("N new results waiting") until the player asks. The first arrival after a fresh install belongs to #318's welcome card and Home-first launch.
5. A setup code can arrive as a link or a QR code. Tapping a link in Messages or Mail, or scanning the QR code with the iPhone Camera, opens Ironroad on a confirmation in the game's frame ("Connect to Ironroad?", naming the world and what the code can do, with a CONNECT button and a way to cancel). Confirming runs the same connector as a paste.

**Technical approach.**

- `ConnectionPageLayout`: closed PR #286 has a tested value type for exactly this (`Apps/Shared/ServerWorld.swift:111` on `origin/claude/eloquent-mccarthy-pzms2x`, with `worldChoices`, `showsWorldPicker`, `leadsWithSetupCode` and `statusLine(connectedURLString:)`, tests in `AppsTests/Shared/ServerWorldTests.swift`). The comparison file `/Users/olliepage/Developer/ironroad/.claude/state/audit-branch-comparison.md` judged it good, a medium-risk Settings rewrite of about 300 lines that changes UI tests, and said to port it after #283 using #283's connector rather than its own. Take the layout type and the `statusLine` words, but reuse `ConnectionCopy.connectedProduction`, `connectedTest` and `connectedOther` from #318 (`Apps/Shared/Orchestration/ConnectionCopy.swift`) instead of duplicating them.
- F11: `.textContentType(.password)` on `SettingsScreen.swift:410,415,420` is the cause. The reference branch used plain, privacy-sensitive text fields with no content type and added `AccessKeyFieldScanTests`. Verify on the simulator which of "keep `SecureField` with no content type" and "plain text field" stops the strong-password sheet, since three secure fields on one page can trigger it regardless of content type [ASSUMPTION: that needs proving, not assuming; the plan's guard is a scan that fails on `textContentType(.password)` in `SettingsScreen.swift`].
- F12: add a trigger to the launch rule, as the reference branch did (`launchRule(for:after:)` with a `PhoneOutcomeLaunchTrigger` of `.launch` or `.connectionChange`, `PhoneOutcomeInbox.swift:360-380` there, with tests in `AppsTests/iOS/PhoneOutcomeInboxTests.swift`): a connection change only ever yields `.waiting`, never `.presentOnlyOutcome` or `.openInbox`. In `invalidate(connection:)` record that the next evaluation is for a connection change. The waiting banner already exists (`PhoneOutcomeWaitingBanner`, used in `Apps/iOS/PhoneRootScreen.swift:~420`).
- Link route: the app already registers the `ironroad` URL scheme (`project.yml:78-81`) and handles incoming URLs in `PhoneRootScreen`'s `.onOpenURL` (`Apps/iOS/PhoneRootScreen.swift:431-442`), currently only for the Skills widget (`PhoneSkillsWidgetRoute`, `SkillsWidgetContract.accepts` in `Apps/SkillsWidgetSupport/SkillsWidgetData.swift`, which accepts exactly `ironroad://widget/skills`). Add a second route in the same style, for example `ironroad://connect?code=IRONROAD1.…`, that parses with `SetupCode.decode` (`Apps/Shared/SetupCode.swift`, which already rejects non-https addresses) and, on success, shows the confirmation. Never connect from a link without the confirmation. Never overwrite an existing connection without naming what will be replaced [ASSUMPTION].
- QR: the iPhone Camera app reads a QR code and opens the link above, so an in-app scanner is not required for the first version and avoids adding a camera permission. If an in-app "Scan a code" button is wanted, VisionKit's `DataScannerViewController` needs an `NSCameraUsageDescription` string in `project.yml` (there is none today); list that as a separate step the builder can defer.
- Making the code and QR: `tools/connection/setup_code.py` builds codes from an env file and already prints, or copies, the `IRONROAD1.` string. Extend it with a `--link` output and a `--qr <png path>` output. The Mac has no `qrencode` installed, and Python's standard library has no QR encoder, so the QR image is made by a short Swift script using Core Image's `CIFilter.qrCodeGenerator` run through `subprocess`. Follow the operator-script rules in the global instructions: print each command, and prompt through `input()` rather than taking the link or any string containing `?`, `&`, `=` or spaces as an argument. `SetupCodeTests` holds a golden vector produced by that script; keep it passing.
- Security: `SetupCode.swift` documents that a setup code is a credential carrying every key for a server and "belongs on a clipboard for a few seconds, never in a message, a commit or a screenshot". A link in Messages or Mail, and a QR image saved on a Mac, put it in exactly those places. Ollie has ruled that links and QR codes are allowed, so build it, but update that doc comment, keep the confirmation step, and see the open question about expiry.

## Out of scope

- The welcome sequence, the "not connected" prompt on other screens and the Home-first launch (#283 and #318).
- Universal links over https and an associated-domain entitlement. The custom scheme already exists and needs no server file [ASSUMPTION: Ollie is content with a scheme link that does nothing if the app is not installed].
- Changing the three-key model, the key formats or what each key can do. Least privilege stays (the Watch never receives the app-write key).
- The Watch connection screens (`sh-watch-connection-ownership` and `sh-watch-connection-settings` are merged).
- Removing the developer controls from debug builds. They stay, folded.
- Any accessibility work: no VoiceOver labels or larger-text layouts (CLAUDE.md); keep `.accessibilityIdentifier`.

## Depends on and blocks

- Depends on draft PR #318 (`sh-first-run-truth-core`): the connector, `ConnectionCopy`, the setup code at the top of Settings, the Home-first launch. It also edits the same Settings Connection section, so rebase after it merges.
- Depends on `sh-audit-punchcards` (merged). Plan card PC9 says to coordinate with `sh-first-run-truth` so the two plans do not change the same Settings code twice.
- Coordinates with `sh-shell-floating-bar`, which fixes the keyboard squashing the panel (F10) on this same page.
- Blocks `qa-audit-closeout` for F08, F09, F11 and F12.

## References

- Register: `docs/product/2026-10-03-app-audit-register.json` (F08, F09, F11, F12, and F01 and F04 owned by #283/#318; root R9).
- Plan card PC9, "Connection for players": `docs/superpowers/plans/2026-10-03-app-audit-punchcards.md`. Its guard: a UI test with bundled fixture keys asserts no address field and no key disclosure; a test asserts the setup code is visible without the disclosure when there are no keys; a scan fails on `textContentType(.password)` in `SettingsScreen.swift`; an inbox test asserts that `invalidate` followed by a refresh with 20 unseen does not open the inbox.
- #283 and #318: `docs/superpowers/specs/2026-10-03-first-run-and-truth-design.md` and `docs/superpowers/plans/2026-10-03-first-run-and-truth.md` (Task 3, "Connect with one paste", and Task 7) on `origin/claude/sh-first-run-truth`; code on `origin/claude/sh-first-run-truth-core`.
- Captures: `design/reviews/2026-10-03-app-audit/before/04-settings-connection.jpg`, `05-settings-connection-keyboard.jpg`, `07-settings-strong-password-sheet.jpg`, `08-notifications-after-connect.jpg`; runbook `design/reviews/2026-10-03-app-audit/capture-runbook.md`.
- Canvas boards: "Connecting" (`Connecting.dc.html`) and "Inbox" (`Inbox.dc.html`), local copies named in the shared writer context.
- Setup code files: `Apps/Shared/SetupCode.swift`, `Apps/Shared/BundledWorlds.swift`, `Apps/Shared/ServerWorld.swift`, `tools/connection/setup_code.py`, `tools/connection/embed_world_credentials.sh`, `docs/operations/dev-server.md`, `docs/operations/qa-rig.md`.
- Existing UI tests to update: `testSettingsPicksAServerByNameInsteadOfTyping`, `testOneSetupCodeFillsInEverything`, `testABadSetupCodeSaysWhatIsWrong` and `testSettingsNeverPassesItsPlaceholderOffAsAValue` in `Tests/iOSUITests/IronroadUISmokeTests.swift` (about `:249-420` on current master; #318 rewrites several).
- Reference implementation: closed PR #286, `origin/claude/eloquent-mccarthy-pzms2x`: `Apps/iOS/SettingsScreen.swift`, `Apps/Shared/ServerWorld.swift`, `Apps/iOS/PhoneOutcomeInbox.swift`, `AppsTests/iOS/PhoneOutcomeInboxTests.swift`, `AccessKeyFieldScanTests`.
- Repository rules: `CLAUDE.md` and `HANDOVER.md`.

## Acceptance and proof

- A fresh TestFlight install, with no bundled keys: Settings, Connection shows the status line and the setup code area, and no world picker, address or key field until "Developer settings" is opened.
- Pasting a code, tapping a `connect` link, or scanning its QR code with the Camera app each connect to the right world after one confirmation; a malformed code, a non-https address or a code with no access key says what is wrong in plain words and changes nothing.
- No password-suggestion sheet appears over any key field.
- Connecting with twenty unseen results shows a waiting banner and leaves the player where they were.
- Guards, each failing if the problem returns: the plan's four (fixture-key UI test, setup-code-visible test, no `textContentType(.password)` scan, inbox `invalidate` test); a unit test for the link route that accepts a valid `ironroad://connect` link, rejects other hosts and paths, and never calls the connector without the confirmation; a golden-vector test that `setup_code.py --link` output decodes to the same credentials.
- After captures, saved to `design/reviews/2026-10-03-app-audit/after/PC9/` using the capture runbook: the Connection page with and without bundled keys, a key field with the keyboard up, the confirmation screen, and the moment after connecting.
- Release-log line for `Apps/Shared/releases.json`: "Connecting is now one tap on a link or a scan of a code, with no developer settings."

## Open questions for Ollie

- Should a setup code carried in a link or QR code stay valid for good, or expire? As built, a link holds the same long-lived credential as the paste. A short-lived one-time code exchanged with the server would be safer but needs a server change; the builder can do either, but expiry is Ollie's decision.
- Should Developer settings (the world picker, address and keys) remain reachable in TestFlight builds, or only in debug builds? The reference branch kept them folded in TestFlight; removing them would stop Ollie switching a TestFlight phone to the test world.
- Does Ollie want an in-app "Scan a code" button, or is the Camera app opening the link enough?

## Checklist

- [ ] Claim the node (`python3 tools/roadmap/claim.py sh-connection-setup "..."`); confirm #318's state and rebase onto it.
- [ ] Add `ConnectionPageLayout` (status line, worlds by name, setup code first on a keyless build); fold the picker, address and keys under Developer settings; update the UI tests.
- [ ] Stop the strong-password sheet on the key fields (prove which approach works on the simulator) and add the scan test.
- [ ] Add the launch trigger so a connection change never opens the inbox; add the 20-unseen test.
- [ ] Add the `ironroad://connect` link route, the confirmation screen in the game's frame and its tests; update the setup-code doc comment.
- [ ] Extend `tools/connection/setup_code.py` with `--link` and `--qr`; keep the golden vector passing.
- [ ] Update the register statuses and guard names for F08, F09, F11, F12.
- [ ] Take the after captures into `design/reviews/2026-10-03-app-audit/after/PC9/`.
- [ ] Add the release-log line, ship a TestFlight build, update the audit canvas, release the roadmap node.
