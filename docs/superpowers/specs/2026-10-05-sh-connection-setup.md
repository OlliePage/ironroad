# Connection status, setup-code paste and safe replacement

**Owner-selected scope, 15 October 2026:** finish the existing paste path, status and replacement consent. Links, QR, expiry/exchange and scanning are deferred. Welcome artwork remains separate.

**28 December 2026:** links and pictures of them are built on `claude/sh-connection-setup-rest`, as "A code by link or by picture" below says. The lead asked for them as the rest of this card; Ollie put them off on 15 October and has not been asked again. Expiry, exchange and a scanner in the app are still deferred. Since 27 December Apple's button comes first on the page and the setup-code field stands under Developer settings.

PR #334 delivers this source slice. The parent `sh-connection-setup` goal retains deferred work and final release/audit acceptance. The controller records the completed slice separately; merging it does not release the whole parent goal.

## Behaviour

- Connection leads with the actual saved status: "Connected to Ironroad.", "Connected to the test world.", "Connected to your server." or "Not connected yet."
- The setup-code field is visible without opening Developer settings. World/address/key editing remains folded by default, including in TestFlight.
- A build carrying credentials offers only its bundled worlds and an explicit Connect action, including when there is only one. Choosing a world previews fields without writing credentials. Connect uses the same guarded connector as paste.
- Replacing a different saved connection requires confirmation bound to its configuration version. Cancel, malformed input and stale consent preserve the saved connection. A first or unchanged connection does not require replacement consent. Read-only setup remains supported.
- Developer key fields do not offer Apple's strong-password sheet.
- A connection change leaves historical results behind the waiting banner until the player opens them. Genuine cold-launch rules stay unchanged. The full-access paste route retains the existing Home transition; a read-only connection remains on Connection with its limitation message.
- No new accessibility behaviour is added; UI test identifiers remain.

## Source merge acceptance

These checks qualify the selected code slice for review and merge. They do not certify a TestFlight release or physical-device behaviour.

| Requirement | Guard / evidence |
| --- | --- |
| Keyless Connection starts with saved status and setup code; developer controls start folded | `testConnectionStartsWithStatusAndFoldedDeveloperSettings` |
| Bundled one/two-world normal Connect works without developer controls; selecting alone never saves | `testBundledWorldConnectsWithoutOpeningDeveloperSettings`, `testASingleBundledWorldHasAnExplicitConnectRoute` |
| Full paste connects, malformed paste preserves state, manual placeholders never become saved values | `testOneSetupCodeConnectsInOnePaste`, `testABadSetupCodeSaysWhatIsWrong`, `testSettingsNeverPassesItsPlaceholderOffAsAValue` |
| Replacement Cancel/Confirm, stale version and full/read-only changes preserve the consent contract | `testSetupCodeReplacementCanBeCancelledThenConfirmed`, `SetupCodeConnectorTests` |
| Key field remains editable without the strong-password prompt | `testDeveloperKeyFieldDoesNotOfferAStrongPassword`, `AccessKeyFieldScanTests` |
| Connection-triggered one/twenty-result discovery waits; genuine cold-launch rules remain | `PhoneOutcomeInboxTests`, `testConnectionWithTwentyResultsWaitsForThePlayer` |
| Actual simulator captures: keyless/bundled Connection, replacement consent, focused key field and twenty-result waiting state | `design/reviews/2026-10-03-app-audit/after/PC9/manifest.json` |
| Relevant app build, focused native/UI regressions and art/provenance validation | [Qualification receipt](../../qa/2026-10-15-connection-setup-paste-status.md) |

The twenty-result UI fixture serves twenty fictional historical outcomes through the real client's transport and inbox, with no network. It connects through the ordinary normal Connect action, captures the waiting banner while Connection remains visible, then opens the inbox only on the player's explicit action. The native tests separately exercise the production connection-change contract, including retry, stale response and cold-launch cases.

## Release and audit acceptance still required

The original full brief required a fresh keyless TestFlight install and an updated audit canvas. These remain required release/audit checks, explicitly outside this source merge checkpoint; they are not waived or reported passed by simulator evidence.

- Fresh normally signed TestFlight install: confirm status/setup first and folded Developer settings; paste and replace/cancel on the physical phone, then verify saved Keychain state across relaunch.
- Confirm Health/account isolation and notification/Watch ownership on that exact release candidate. Actual APNs delivery and a real workout belong to release qualification, not a fictional simulator fixture.
- Confirm the key keyboard/password suggestion behaviour on the physical phone.
- Reconcile PC9 and F08/F09/F11/F12 with final integrated same-commit captures and the audit canvas. This PR supplies evidence without marking those findings closed.
- F10 panel/keyboard compression belongs to #331 (`sh-shell-floating-bar`). The focused key capture does not claim that shell issue fixed.
- Complete the normal release receipt before any TestFlight upload or deployment. Neither is performed by this PR.

## A code by link or by picture

`ironroad://connect?code=IRONROAD1.<payload>` (`Apps/Shared/SetupLink.swift`) opens Settings › Connection with one button, "Connect to Ironroad" or "Connect to the test world". The iPhone's own camera opens the same link from a QR picture of it. `tools/connection/setup_code.py` makes both, with `--link` and `--qr`.

- **Opening a link changes nothing.** No key, address, account or Watch transfer is written until its button is pressed, and the button goes through `SetupCodeConnector`: a device that is connected is asked "Replace your current connection?", bound to its configuration version. Ollie's iPhone, iPad and Watch are connected and stay so (`SetupLinkConnectionTests`).
- Developer settings stay shut, and the code is shown nowhere: it is a key.
- A link to the connection a device has already offers no button. The page's first line says it is connected.
- A link leads to Ironroad or its test world only. Anybody can send one, so another server's code still has to be pasted by hand.
- A link that cannot be used says why under Developer settings, by the field where the whole code can be pasted.
- It waits until it is answered or Settings is folded away, or until the connection changes.
- The Watch opens no setup link. It follows its iPhone or signs in for itself.
- Everything on the page was drawn and built before: the button is the one of a build that carries its owner's keys (`SettingsConnect`), the question is the one a paste asks. A page of its own for a link ("Connect to Ironroad?") has not been drawn.

A link and a picture hold the same lasting keys as the code. Another app on the phone could claim the `ironroad` scheme and be given the link instead. A code that ends by itself, or works once, needs a change on the server and Ollie's decision.

## Deferred scope

Credential expiry/server exchange and an in-app scanner are deferred by the owner. Universal links, a changed key model and Watch setup remain separate work.

The complete historical brief, including link/QR tooling proposals, is preserved in [the pre-finish version](https://github.com/OlliePage/ironroad/blob/726920893c0064cbb49eb429ca1f2fbc30599a83/docs/superpowers/specs/2026-10-05-sh-connection-setup.md). Its old prerequisite/open-question statements do not override the owner selection above. PR #318 is merged and supplies the connector and Home-first foundation.

## Coordination and retained references

- Audit card PC9: `docs/superpowers/plans/2026-10-03-app-audit-punchcards.md`.
- Register: `docs/product/2026-10-03-app-audit-register.json`, findings F08, F09, F11 and F12. F01/F04 remain owned by first-run work.
- Capture provenance/runbook: `design/reviews/2026-10-03-app-audit/after/PC9/` and `design/reviews/2026-10-03-app-audit/capture-runbook.md`.
- Audit canvas: https://claude.ai/artifact/A5914tKZUcovcV7TP3HPES.
- Shared code: `Apps/Shared/SetupCodeConnector.swift`, `Apps/Shared/ServerWorld.swift`, `Apps/Shared/Orchestration/ConnectionCopy.swift`, `Apps/iOS/SettingsScreen.swift` and `Apps/iOS/PhoneOutcomeInbox.swift`.
- Release note already included: "Connection now starts with your setup code and asks before replacing a working connection."
