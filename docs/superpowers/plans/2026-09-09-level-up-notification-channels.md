# [Size M] Carry level-up art across phone, Watch and notifications

**Date:** 2026-09-09. **State:** implementing on the workout-slice integration;
amended again after the first native Watch capture.
**User amendment:** the OSRS parchment celebration must also be visible on Apple
Watch, in notification banners/inbox, and in push notifications, with artwork
sized for each channel. This makes Watch and physical push delivery required
acceptance for the requested notification experience; they are no longer merely
optional follow-ons to the phone slice. The phone-only loop remains useful while
the existing Apple key/deployment steps are completed.

**Final-level message amendment:** Ollie rejected the combined native preview
(`4 levels gained!`, multiple skill transitions and total XP). Each actual raised
skill gets a distinct congratulations message naming its final recorded level.
A jump from level 1 to 30 yields one Chest level-30 message, with no messages for
levels 2–29. If Triceps also rises, its message follows separately. The numerical
example specifies presentation behavior, not a change to the XP formula.

Use the shared OSRS-style copy: `Congratulations!` and
`Your Chest level is now 30.` Keep the full final-level sentence on each channel. Do not
put total XP, a level range, jump count or another skill on the congratulations
asset. The full workout receipt continues to show those facts below the messages or
after the phone detail sequence.

**Message-only amendment:** Ollie then rejected the custom Continue/Skip footer
on the Watch card. Notification artwork now contains only the icon and message.
Use normal system dismissal/opening; register no extra level-up action button.
The phone's foreground banner dismisses the current skill and exposes the next
queued skill, without a Continue or View levels row. The Watch canonical detail
uses individually framed cards in its standard scroll view, followed by complete
receipt facts, and retains its native sheet dismissal. Phone full-receipt
navigation is separate from these notification cards.

**Fitness and no-aggregate amendment (2026-09-14):** Ollie rejected the aggregate
"N levels gained!" push and in-app card and the paged phone dialog, and asked for
a Fitness level congratulations. Fitness is now a notice subject beside the
fifteen skills; the phone receipt opens complete; see
[the 14 September amendment](../../product/2026-09-14-level-up-notification-feedback.md).

**Watch independence amendment:** native opening must not send the user to iPhone
for routine setup or recovery. The
[independent Watch work order](2026-09-09-independent-watch-workouts.md) adds
native connection Settings, direct Workouts/Stats/results and durable recovery.
It preserves the strict preview/canonical boundary here and makes companion sync
optional. Earlier fallback screenshots containing iPhone-directed copy are
historical component proof, not the final Watch experience.

## Channel contract

| Surface | Content and art | Interaction and evidence |
|---|---|---|
| Phone canonical detail | Existing parchment, left skill icon, blue congratulations, dark recorded new level | One page per actual raised skill; Continue/Skip immediately reaches the complete stored receipt |
| Phone foreground banner and inbox | Compact parchment, about 36–44pt icon; one final-level congratulations per skill, no action row | Dismiss the current banner to expose the next. Tap a banner or separate inbox row to open the original canonical receipt |
| iOS compact system notification | Apple's frame and typography, one skill's frozen congratulations, local thumbnail | Separate delivery per raised skill; offline service extension with text fallback |
| iOS expanded notification | Parchment content extension with one skill's art and frozen final-level message | Ordinary system tap opens the app's canonical fetch; extension never acknowledges a receipt |
| Watch canonical detail | Separate message-only parchment cards, about 28–36pt icon and 15–17pt pixel text | Native scrolling/dismissal, then current receipt facts; no Continue/Skip/page/date chrome on the card; corrections stay neutral |
| Watch system notification | Category-matched long-look scene, one skill's compact parchment and final-level message | Separate delivery per raised skill; ordinary native open routes to canonical fetch |

These sizes are starting layout values, verified at actual available widths.
Do not shrink a phone screenshot onto a Watch. Fit each icon without cropping or
smoothing the pixel artwork. Support long skill names, multiple sequential messages, small Watch screens,
larger text and Reduce Motion. The system owns short-look and collapsed banner
chrome. Notification permission, Focus and paired-device routing can affect which
device alerts; no claim of guaranteed simultaneous phone and Watch banners.

## Immutable payload and authority

Keep the canonical workout event and XP receipt unchanged. Separate presentation
identity from receipt identity: each raised skill needs its own durable delivery,
APNs ID and collapse ID, while the route still names the original workout event.
Retries must reuse that skill's delivery and frozen title/body/icon; different
skills must not replace each other. The fan-out is bounded by the fifteen skills,
not by the number of crossed level thresholds. Emit no extra combined level-up
push alongside the individual messages. Zero-level workouts and corrections
retain their neutral presentation and existing notification preference behavior.
When level-up notifications are disabled, preserve the existing independently
enabled workout-summary/reward fallback. Choose that path or per-skill delivery,
never both; turning off level-up messages must not also disable workout summaries.

The original icon-only payload checkpoint `d68c6b9` and its aggregate Watch
capture are superseded for this acceptance. The per-skill delivery task uses
additive **v36-per-skill-level-up-notifications**, moving the unstarted F1/accounts
reservation to **v37+**. It adds frozen notices keyed by event and skill, plus an
independent delivery table; the existing delivery tables and their history stay
intact. Existing queued legacy messages are not retroactively expanded. In particular,
do not rewrite accepted delivery history, manufacture new workout receipts or
retroactively rescore XP. Preserve lease/retry/expiry/token-registration guards.

Add `icon_token` for the validated single skill and `aps.mutable-content: 1` for
the iPhone attachment path. Use immediately available, bounded frozen preview
data, never an image URL or a client-derived XP calculation. A push remains a
preview; the canonical app fetch supplies authoritative Stats and receipt state.

`LevelUpNotificationPreview` is a small Core value for native display. Its
`parse(userInfo:title:body:categoryIdentifier:)` accepts only the known schema,
route, valid canonical event ID, level-up category, whitelisted skill token and
bounded nonempty alert text. A new `level_up_version: 1` marker distinguishes an
individual notification, with `notification_id = event_id + ".level." + skill`
and integer `final_level` in 1…99. It exposes those frozen preview values plus
title/body; they never become canonical XP/level or receipt state. Missing,
legacy aggregate or invalid metadata produces ordinary text.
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
   The follow-up **`nt-per-skill-level-up-delivery`** replaces aggregate level-up
   delivery with one frozen final-level message per actual raised skill, preserving
   canonical receipt identity and independently retryable delivery identity.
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

- [x] Per-skill behavioral RED/GREEN: one 1→30 message, separate second-skill
  message, no intermediate thresholds or extra aggregate push, deterministic
  order, distinct collapse/delivery IDs and stable retries; one canonical receipt.
- [x] Exact final-level preview wire contract, malformed/legacy fallback and
  copied migration preservation with no rewriting of accepted historical sends.
- [x] Signed phone banner/inbox/content and service success/failure/expiry controls.
- [x] Actual native iOS notification presentation and action; clearly distinguish
  content-extension/attachment execution from merely simulated APNs transport.
- [x] Signed Watch small/large message-only layouts, native dismissal/opening and
  notification scene; separate cards and immediately reachable full receipt facts;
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

The current component and integrated evidence is in the
[release record](../../operations/2026-09-09-workout-slice-release.md): backend
checkpoint `0578e51` has 2,078 tests / 238 suites on each platform with only the
unchanged calibration issue; all 30 migrations and the new runtime image pass.
Phone notification components and final fallback icons have signed tests and
captures. The real HTTPS per-skill workout loop passes. Native Simulator
Chest 30/Triceps 2 banners, parchment expansion and default taps pass in
`/tmp/ironroad-final-native-skills-background3.json`, with both skill-specific
fallbacks inspected. Watch components pass 38 tests / 3 suites and generic
Release, with real small/native captures and wider component exports. These
checked component gates do not complete the independent Watch amendment or
physical APNs/VoiceOver proof; final integration repeats affected Apple gates.
