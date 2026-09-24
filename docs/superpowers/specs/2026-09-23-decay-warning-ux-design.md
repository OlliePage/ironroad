# Decay warnings: named, definite, explained — design decisions

**Status:** D1, D2, D3 and D5 (answer g) built on `nt-decay-warning-ux`,
behind `DECAY_DIGEST_ENABLED=false`; quiet hours (D4, answers a–c) is
`nt-quiet-hours`'s own branch. Roadmap nodes `nt-decay-warning-ux` and
`nt-quiet-hours`, branch `claude/decay-warning-ux`.
**Source:** Ollie's review of the design canvas on 22 September 2026
(<https://claude.ai/artifact/E5kE6R7p4uVpmRszsd7GZc>), and his answers of 24
September 2026 to the open questions it left (see "Decisions from Ollie's 24
September 2026 review" below). Each decision quotes his own words.
**Builds on:** PR #114 (`nt-decay-warnings`, merged, `DECAY_DIGEST_ENABLED`
off) and `docs/operations/2026-09-16-weekly-decay-digest.md`.

Ollie confirmed atrophy stays: levels fall after inactivity and are warned
about first. This spec changes how the warnings read and when they arrive. It
does not change whether levels decay.

## What is built today (behind the flag)

- **Weekly push:** title "Your skills", body "N skills may drop a level in the
  next two days." It never names a skill. It goes out right after the nightly
  decay run at 03:00 UTC, which is about 4am UK. Category
  `IRONROAD_DECAY_WARNING_V1`, one action: Open. Copy lives in
  `DecayDigestContentV1.make` in `Sources/IronroadCore/DecayDigest.swift`.
- **Receipt (phone and Watch):** "CURRENT → PROJECTED" rows, e.g. "Level 58 →
  projected 57" and "XP … → projected …", with "View skills" and "Next".
  Files: `Apps/iOS/PhoneWorkoutOutcomeScreen.swift`,
  `Apps/watchOS/WatchWorkoutOutcomeScreen.swift`.
- **Tile marker:** a red `arrow.down` on the skill tile. VoiceOver reads "Level
  may fall within 48 hours" (`SkillDecayForecastContent.warning` in
  `Sources/IronroadCore/SkillDecayForecast.swift`). Each forecast is fresh for
  5 minutes and never restored from cache.
- **After a drop:** nothing. There is no push, no card and no marker. XP
  history has no decay rows, so the total just falls
  (`Sources/IronroadCore/SkillLedgerPayload.swift`).
- **Muscle memory:** the mechanic works but nothing shows it.
- **Pause:** phone only, Settings › Atrophy. Pausing more than once a year
  sometimes fails on the phone; a fix is in progress on its own branch.

## Decisions

### D1. No hedged copy

> "why use the word "may". … Either it will degrade, or it wont. its based on
> maths and time. there should be no ambiguity"

The forecast holds new XP at zero. The only things that stop the drop are
practice and a pause, so the copy states the outcome and names that condition.
No user-facing decay string may contain "may", "might" or "could".

| Surface | Today | New |
|---|---|---|
| Push body | 1 skill may drop a level in the next two days. | Level 5 drops to 4 by Friday, 4am. A few mindful minutes holds it. (see D2) |
| Receipt intro | Projected over the next 48 hours, before any new XP. | Unless you practise, by Fri 2 Oct, 04:00: |
| Receipt heading | CURRENT → PROJECTED | NOW → FRI 2 OCT |
| Receipt row | Level 5 → projected 4 · XP 404 → projected 378 | Level 5 → 4 · XP 404 → 378 |
| Tile VoiceOver | Level may fall within 48 hours | Drops a level within 48 hours unless you practise |

Use "by <deadline>", never "in N days". The forecast proves the level is lower
at `forecastAt`, so the drop happens at or before that moment, not exactly at
it. Show the deadline in the phone's local time.

**Built as a weekday name only ("Friday"), in UTC, not the exact local time
this table illustrates ("Friday, 4am"). [ASSUMPTION]** The device's time zone
is `nt-quiet-hours`'s plumbing to land (device registration carrying it, per
that spec) and is not on this branch. A weekday name is correct in every
time zone without it; guessing an hour would not be. `DecayDigestContentV1
.deadlineText(_:)` is the one place this grows the exact local time once that
plumbing exists.

### D2. Name the skills, with their art

> "this Push needs some artistic direction. it looks very bland. uninteresting
> copy, poor icon, vague about what skills. it should name the skill." — and on
> the decisions note: "i want the skills named"

This reverses decision 23 and the spec's "counting rather than naming" rule.
The push stays one per week at most, and still one per digest.

- **One skill:** title "Prayer is fading". Body "Level 5 drops to 4 by Friday,
  4am." followed by that skill's practice hint.
- **Two skills:** title "Prayer and Chest are fading", body "Both drop a level
  by Friday, 4am unless you train them."
- **Three or more:** title "Prayer, Chest and 2 more are fading". Order skills
  by the soonest drop, then by the order of `Skill`.
- **Practice hints** are one line per skill group, and each must be true: any
  session that feeds the skill resets its grace.
  - Prayer: "A few mindful minutes holds it."
  - Cardio: "Any cardio session holds it."
  - Lifting: "One session that trains it holds it."
  - Flexibility: wait for its XP rate before writing a hint.

  **Built as "Any cardio effort holds it." / "Any lifting effort holds it."
  [ASSUMPTION]** `DisplayCopyPolicy.Banned.schedules` bans "session" and
  "train"/"training" app-wide — this copy is judged by the same rule as
  everywhere else, and that rule is not this branch's to loosen. "Effort"
  says the same thing without the banned word. Prayer's own hint above
  needed no change.
- **Art:** attach the first skill's pixel icon as the notification thumbnail.
  Reuse the frozen-artwork path from `nt-level-up-art-payload`; don't build a
  second one. The receipt header uses the same skill icon, not the generic book.

  **Built partially. [ASSUMPTION]** The receipt/banner half is built: the
  digest's `iconToken` is now `.skill(<first at-risk skill>)`, which
  `PhoneOutcomeIcon`/`WatchOutcomeIcon` already render generically, so the
  receipt header and banner carry the right skill icon today. The
  notification-thumbnail half is not: `nt-level-up-art-payload`'s code
  (`LevelUpNotificationThumbnail`/`LevelUpNotificationPreview.parse`) is on
  master, but it is level-up-specific — it hard-requires the level-up
  category and a `final_level` field decay has no equivalent of — and the
  server's own outbox never builds that path's `icon_token`/`notification_id`
  payload for a decay delivery in the first place (`SQLiteNotificationOutbox`,
  `kind == .levelUp` only). Wiring decay through it needs its own
  persistence/APNs/notification-extension change, not the smallest change
  for this item; recorded as a follow-up.
- The receipt and Watch receipt titles match the push ("Prayer is fading").

### D3. XP history shows atrophy

> "xp history should have entires for atrophy like it does for sessions that
> gain xp"

- Add one history row per nightly decay event per skill. It sits alongside the
  earned and granted rows: "Atrophy", "Nightly decay, <date>", "−13 XP" in the
  decay colour.
- The row where the level falls reads "Atrophy · level 5 → 4". The first row
  after grace notes "grace ended <date>".
- The rows must reconcile: earned + granted − decay = the total shown. For
  example, 408 − 4 − 13 − 13 = 378.
- The server already writes `skill_decay_event` rows. The ledger read
  (`/skills/{skill}/ledger`, `SkillLedgerPayload`) needs a decay row kind.
  Clients that don't understand it must keep working, which means a capability
  header, or version rules like PR #114's.
- Replays and corrections regenerate decay rows, the same way XP is a
  projection (decision 4).

**Built: the reconciling row and the wire kind, not the richer per-row
copy. [ASSUMPTION]** `SQLiteSkillLedgerStore.entries` now merges
`skill_decay_event` in by date alongside earned/granted awards — one row per
nightly decay event, `kind: "decay"` (`SkillLedgerEntryKind.decay`), `xp`
negative, so a plain sum of every entry's `xp` reconciles to
`SkillTotals.total` exactly (proven in `SQLiteSkillLedgerStoreTests` and
`SkillLedgerPayloadTests`); `kind` stays the free string the type already
was, so an old client that has never heard of "decay" keeps decoding the
page rather than rejecting it — no capability header needed for that.
`workoutTitle` is "Atrophy". The row does not yet carry a per-row "· level 5
→ 4" annotation or a "grace ended <date>" note: `skill_decay_event` stores
only `xp_removed` per night, not the level before/after, so that annotation
needs its own derived computation (replaying the ledger up to that row), and
the native ledger screen (`PhoneSkillDetailScreen`) still assumes every row's
`xp` is non-negative (its "+" prefix and its `kindLabel`'s default case both
predate a negative-XP row). Both are cosmetic follow-ups on top of data that
is already correct and tested, not blockers to it.

### D4. Quiet hours: no notifications from 10pm to 6am

> "push shouldnt land at 4am. respect a blackout period of any notifications
> between 10pm and 6am"

This covers every Ironroad notification, not just decay warnings: workout
results, level-ups, corrections and decay digests.

- Anything due between 22:00 and 06:00 waits until 06:00, and the weekly decay
  warning therefore lands at 6am.
- **Assumed, not yet confirmed by Ollie:**
  - The window follows the phone's local time zone.
  - Everything held in one night is merged into a single push at 06:00, not a
    burst.
- The server must know the device's time zone to hold deliveries. Check whether
  device registration carries it before choosing where the rule lives. The
  choice is between the durable outbox's claim time and the digest's creation
  time.
- In-app surfaces (inbox, banners when the app is open, tile markers) are not
  notifications and are unaffected.

### D5. Align the arrow with the push (answer g)

> Ollie, 24 September 2026, answer (g): "same time" — the tile's red
> down-arrow and the decay warning notification should appear at the same
> time.

Open question 4 (below, now resolved) named the gap: the tile's live
forecast (`skillsSnapshot`, answered fresh on every request) can turn true
hours before `SkillDecayService`'s once-nightly digest check catches up, so
for a drop that crosses its 48-hour threshold mid-morning the push could lag
the arrow by most of a day.

The smallest change that closes this without touching either protected
invariant (the digest's at-most-weekly floor in `SQLiteDecayDigestStore
.evaluate`, and D1's 48-hour forecast window, both untouched): `evaluateDigest`
is now checked on every scan tick once the day's decay has evaluated, not once
a day. `evaluate` already owns full idempotency — `.tooSoon` below the weekly
floor, `.silent` on an empty forecast — so asking more often can only catch a
genuinely due digest sooner; it can never issue an extra one. With the default
hourly `scanInterval`, the two surfaces now agree within the hour instead of
within the day. Deploy cron frequency itself (out of this branch's reach) is
unchanged; this is app code, not infrastructure.

This does not, and cannot, fully close the gap the weekly throttle itself
creates: if a digest already fired for a different skill within the last
seven days, a second skill's arrow can still show before its own push clears
that floor. That is the accepted cost of the throttle Ollie kept, not a new
gap this change opens.

**Evidence:** `SkillDecayServiceTests` — a digest is retried every tick once
decay has run for the day, not gated to one attempt per calendar day.

## Decisions from Ollie's 24 September 2026 review

Quiet hours (a–c) are `nt-quiet-hours`'s branch, not built here; recorded so
this spec carries every answer in one place.

- **(a) Time zone:** the 10pm–6am window follows the phone's own time zone,
  settling the "assumed, not yet confirmed" note under D4.
- **(b) Several at once:** notifications held overnight are sent as
  themselves at 6am, not merged into one digest push.
- **(c) Pop-ups only:** the blackout holds push pop-ups only. The in-app
  inbox, open-app banners and tile markers are unaffected, exactly as D4
  already said.
- **(d) Rich push — not built.** The warning push just opens the app; no
  long-press preview, no "View <skill>"/"Pause decay" actions. Closes open
  question 1 as declined.
- **(e) Level-down notice — not built.** A drop stays silent apart from the
  atrophy rows D3 already puts in XP history. `ironroad-app-spec.md`'s "On
  level-down: one notification, batched across skills" promise is removed
  (see that file's own diff). Closes open question 2 as declined.
- **(f) Muscle memory on the result — yes, build it.** The workout summary
  should carry some identifier that a muscle-memory bonus applied to a
  skill in that session. Closes open question 3 as accepted, but it is not
  built on this branch: `nt-decay-warning-ux`'s brief was D1, D2, D3 and
  answer (g) only. [ASSUMPTION] Recorded here as a decision for whichever
  card next touches the workout summary screen, not implemented in this PR.
- **(g) Align the arrow with the push — same time.** Closes open question 4;
  see D5 above for the change and its remaining limit.

## Open questions, as put (now resolved above)

1. **Rich push (canvas A1b):** long-press shows the skill art, 5 → 4 and the
   XP bar against the level threshold, with two actions: View <skill> and Pause
   decay. Resolved: not built (answer d).
2. **A notice when a level actually drops (canvas C2):** the spec promises "On
   level-down: one notification, batched across skills". Nothing builds it. If
   it is built it obeys D1, D2 and D4, and points at the way back rather than
   scolding. Resolved: not built (answer e).
3. **Muscle memory on the result (canvas C3):** e.g. a "MUSCLE MEMORY ×2" tag
   on the skill row while XP counts double back to the old peak. Resolved:
   build it (answer f), on a later card.
4. **The arrow before the push:** the tile arrow appears as soon as a drop is
   under 48 hours away. For Ollie's Prayer that is about a day before the push.
   Keep it, or align the two? Resolved: align them (answer g, D5 above).

## Evidence required when built

- **Core:** copy tests showing no decay string contains "may", "might" or
  "could" (extend `DisplayCopyRegistry`). Push title and body for 1, 2 and 3+
  skills. Deadline formatting in a non-UTC time zone.
- **Server:** quiet-hours tests with an injected clock and time zone.
  - A digest created at 03:00 UTC is delivered at 06:00 local.
  - A workout result at 22:30 waits until 06:00.
  - Items held overnight merge into one push.
  - Nothing sends inside the window.
- **Ledger:** decay rows reconcile to the total. Old clients' ledger reads are
  unchanged.
- **Native:** receipt and Watch receipt copy, the tile VoiceOver string, and
  the push thumbnail. Update `IronroadDecayWarningAcceptanceTests`, which looks
  for today's warning text, and re-run it with the recipe in the operations
  record.
- **Before enabling `DECAY_DIGEST_ENABLED`:** D1, D2 and D4 are built, then the
  deploy gates in the operations record.
