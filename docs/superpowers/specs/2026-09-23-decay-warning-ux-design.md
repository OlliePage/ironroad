# Decay warnings: named, definite, explained — design decisions

**Status:** designed, nothing built. Roadmap nodes `nt-decay-warning-ux` and
`nt-quiet-hours`, branch `claude/decay-warning-ux`.
**Source:** Ollie's review of the design canvas on 22 September 2026
(<https://claude.ai/artifact/E5kE6R7p4uVpmRszsd7GZc>). Each decision below
quotes his canvas comment.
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
- **Art:** attach the first skill's pixel icon as the notification thumbnail.
  Reuse the frozen-artwork path from `nt-level-up-art-payload`; don't build a
  second one. The receipt header uses the same skill icon, not the generic book.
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

## Open questions (not decided)

1. **Rich push (canvas A1b):** long-press shows the skill art, 5 → 4 and the
   XP bar against the level threshold, with two actions: View <skill> and Pause
   decay.
2. **A notice when a level actually drops (canvas C2):** the spec promises "On
   level-down: one notification, batched across skills". Nothing builds it. If
   it is built it obeys D1, D2 and D4, and points at the way back rather than
   scolding.
3. **Muscle memory on the result (canvas C3):** e.g. a "MUSCLE MEMORY ×2" tag
   on the skill row while XP counts double back to the old peak.
4. **The arrow before the push:** the tile arrow appears as soon as a drop is
   under 48 hours away. For Ollie's Prayer that is about a day before the push.
   Keep it, or align the two?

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
