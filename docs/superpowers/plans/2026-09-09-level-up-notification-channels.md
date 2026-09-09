# [Size M] Carry level-up art across phone, Watch and notifications

**Date:** 2026-09-09. **State:** implementing on the workout-slice integration.
**User amendment:** the OSRS parchment celebration must also be visible on Apple
Watch, in notification banners/inbox, and in push notifications, with artwork
sized for each channel. This makes Watch and physical push delivery required
acceptance for the requested notification experience; they are no longer merely
optional follow-ons to the phone slice. The phone-only loop remains useful while
the existing Apple key/deployment steps are completed.

## Channel contract

| Surface | Content and art | Interaction and evidence |
|---|---|---|
| Phone canonical detail | Existing parchment, left skill icon, blue congratulations, dark recorded new level | One page per actual raised skill; Continue/Skip immediately reaches the complete stored receipt |
| Phone foreground banner and inbox | Compact parchment row, about 36–44pt skill icon; stored title/body, readable wrapping | Existing open/dismiss, canonical render identity, seen retry and current Stats routing |
| iOS compact system notification | Apple's frame and typography, stored alert text, local skill-art thumbnail | Offline service extension; ordinary text survives invalid/missing art or extension expiry |
| iOS expanded notification | Parchment content extension with bundled skill art and the exact stored alert text | Existing category action opens the app's canonical fetch; extension never acknowledges a receipt |
| Watch canonical detail | Watch-specific vertical parchment, about 28–36pt icon and 15–17pt pixel text | Per-raised-skill Continue/Skip, then current receipt facts; corrections stay neutral |
| Watch system notification | Category-matched long-look scene with compact parchment and bundled art | Display bounded push summary only; existing native action routes to canonical fetch |

These sizes are starting layout values, verified at actual available widths.
Do not shrink a phone screenshot onto a Watch. Fit each icon without cropping or
smoothing the pixel artwork. Support long/multi-skill text, small Watch screens,
larger text and Reduce Motion. The system owns short-look and collapsed banner
chrome. Notification permission, Focus and paired-device routing can affect which
device alerts; no claim of guaranteed simultaneous phone and Watch banners.

## Immutable payload and authority

The existing presentation already stores its category, title, body, icon token,
route and action. Add `icon_token` only for `.levelUp` with a validated skill
token, copying that stored value. Add `aps.mutable-content: 1` for the iPhone
level-up attachment path. Keep `schema_version = 1`, `event_id`, route, category,
alert text, delivery IDs, preferences, expiry and the existing outbox unchanged.
There is no migration, new XP field, image URL, client recomputation or rescore.

`LevelUpNotificationPreview` is a small Core value for native display. Its
`parse(userInfo:title:body:categoryIdentifier:)` accepts only the known schema,
route, valid event ID, level-up category, whitelisted skill token and bounded
nonempty alert text. It contains event ID, skill, title and body, never canonical
XP/level state or receipt state. Missing/invalid metadata produces ordinary text.
Do not infer a skill or level by parsing notification copy.

The iOS service extension uses only its bundled art and a disposable local file;
no network, Keychain, shared credentials or App Group. It completes once, including
expiry/failure. The content extension and Watch scene use immediately available
notification data. Only the existing app canonical render boundary can create
seen intent. Keep foreground system presentation suppressed where the app already
shows its canonical banner/sheet, avoiding duplicate presentations.

## Mini tasks and ownership

1. **Payload (`nt-level-up-art-payload`, Noether).** Add the frozen icon hint and
   iPhone mutable flag; implement the strict Core preview parser. Pin exact wire
   shape, old-client compatibility, Watch distinction, correction/summary fallback,
   malformed/oversized input and existing delivery/retry gates with real tests.
2. **Phone (`nt-phone-level-up-surfaces`, Lovelace).** Extract the existing paper
   into shared `LevelUpParchment`, retaining its current rendering. Restyle canonical
   raised-level banners/inbox and add embedded service/content extensions. Own
   `project.yml` and generated project edits. Publish the shared-paper checkpoint
   early so Watch can compile against the same visual treatment.
3. **Watch (`nt-watch-level-up-surfaces`, Tesla).** Add its compact canonical intro
   and `WKNotificationScene`/hosting controller for `IRONROAD_LEVEL_UP_V1`. Preserve
   captured presentation identity, schema-1 fallback, neutral corrections, stored
   action, current Stats and existing haptics. Coordinate new source registration
   with the phone owner; do not edit the shared project concurrently.
4. **Integration (`qa-workout-slice-e2e`, root).** Review all changes, run the real
   configured workout Continue/Skip/Stats/manual-mass/correction proof, inspect actual
   channel captures, qualify affected package/Apple/image inputs and update W7/W8/W9.

Each builder claims its named node before changes, commits graph and built pages,
and sends the claim checkpoint to root for serialized roadmap publication. Code
and this work order travel by PR; only the roadmap goes directly to master.

## Acceptance and release evidence

- [ ] Payload/parser behavioral RED/GREEN, unchanged original text/IDs/receipt rows.
- [ ] Signed phone banner/inbox/content and service success/failure/expiry controls.
- [ ] Actual native iOS notification presentation and action; clearly distinguish
  content-extension/attachment execution from merely simulated APNs transport.
- [ ] Signed Watch small/large layouts, Continue/Skip, notification scene and action;
  no celebration for zero/decreased/correction-only Stats and no premature seen.
- [ ] Final configured HTTPS workout loop plus affected package/Release/image/project
  gates. The separate level-80 calibration assertion remains unresolved, never skipped.
- [ ] Reviewable release packet and an authorised production maintenance window.
- [ ] Actual APNs key, signed physical phone/Watch registration and closed-app Hevy
  delivery, readable art, tap-to-canonical result, repeat without duplicate XP/event.

The existing `nt-apple-setup` node records the missing APNs token-auth key and Fly
secrets. The push runbook governs those operations. Simulator notification injection
proves local presentation/routing only. Do not mark `nt-closed-app-proof` live from it.

## Platform references

- [Apple: custom full notification interface](https://developer.apple.com/documentation/usernotificationsui/customizing-the-appearance-of-notifications).
- [Apple: service extension and mutable content](https://developer.apple.com/documentation/usernotifications/modifying-content-in-newly-delivered-notifications).
- [Apple: attachment sizing and thumbnails](https://developer.apple.com/documentation/usernotifications/unnotificationattachment).
- [Apple: Watch notification scene](https://developer.apple.com/documentation/swiftui/wknotificationscene).
- [Apple: paired-device notification routing](https://support.apple.com/en-gb/108369).

## HANDOFF NOTES

The pre-amendment phone parchment is integrated through `0d3208f`, including the
reviewed same-event no-level-to-gain upgrade repair. Its current proof is 24 hosted
tests plus 11 sequence tests. The prior full configured phone loop and signed Watch
proof remain evidence of those earlier source checkpoints, not this expanded scope.
