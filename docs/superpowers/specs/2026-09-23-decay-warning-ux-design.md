# Decay warnings: named, definite, explained — design decisions

**Status:** D1, D2 and D5 (answer g) built on `nt-decay-warning-ux`, behind
`DECAY_DIGEST_ENABLED=false` — they depend on `SQLiteDecayDigestStore`/the
live forecast read, both flag-gated. **D3 (the XP-history atrophy row) is
not behind that flag.** `/skills/{skill}/ledger` and the `SQLiteStoreSet`
ledger store check no flag, only the client's own
`X-Ironroad-Decay-Ledger: 1` opt-in header, so D3 goes live for any capable
client as soon as this branch's server deploys, whatever
`DECAY_DIGEST_ENABLED` is set to. Quiet hours (D4, answers a–c) is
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

**Built as a weekday name only ("Friday"), anchored to Europe/London, not the
exact local time this table illustrates ("Friday, 4am"). [ASSUMPTION]**
(Corrected third review — the earlier note here, "in UTC" and "a weekday
name is correct in every time zone", was wrong: the branch's own test,
`deadlineTextIsAnchoredToLondonNotUTC`, shows a plain UTC reading names the
wrong day for a London reader under British Summer Time, which is exactly
why this now uses Europe/London instead.) The device's own time zone is
`nt-quiet-hours`'s plumbing to land (device registration carrying it, per
that spec) and is not on this branch; Europe/London is the fixed fallback
zone that spec already settled on, and every surface that states this
deadline — the push, the receipt, and both the phone and Watch on-device
headings — reads it from this one function, so they always agree with each
other even though none of them yet reads the device's true local zone.
`DecayDigestContentV1.deadlineText(_:)` is the one place this grows the
exact local time once that plumbing exists.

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

  **Built as "Both are due to drop by Friday unless you practise them." /
  "All 3 are due to drop by Friday unless you practise them.", in
  `Skill.allCases` declaration order — not by soonest drop.
  [ASSUMPTION]** "A level" was dropped from both bodies (second review,
  should-fix): a skill's drop can cross more than one level in a single
  digest, and the original wording claimed exactly one for every held skill
  regardless. "Set to drop" was tried first and rejected — "set"/"sets" are
  in `DisplayCopyPolicy.Banned.counts`. Ordering by "the soonest drop" was
  never built; `DecayDigest.forecast` returns rows in `Skill.allCases` order
  and `DecayDigestContentV1.make` never re-sorts them, so the title and body
  order skills exactly as `Skill` declares them, not by proximity to their
  deadline. Marking this [ASSUMPTION] here rather than silently shipping an
  unbuilt claim (second review, nit).
- **Practice hints** are one line per skill group, and each must be true: any
  session that feeds the skill resets its grace.
  - Prayer: "A few mindful minutes holds it."
  - Cardio: "Any cardio session holds it."
  - Lifting: "One session that trains it holds it."
  - Flexibility: wait for its XP rate before writing a hint.

  **Built as "Any effort that earns `<Skill>` XP holds it." (Prayer keeps its
  own line, "A few mindful minutes holds it."). [ASSUMPTION, corrected on
  second review]** First built per-category ("Any cardio effort holds it." /
  "Any lifting effort holds it."), which is false for some of its own
  members: "Any lifting effort holds it." is wrong for Chest, since a
  leg-only workout earns Chest no XP; "Any cardio effort holds it." is wrong
  for Conditioning, since `CardioXP` gives a below-band effort to Endurance
  only. Naming the skill instead of the category is true for every skill
  without exception — the grace-reset rule
  (`SQLiteSkillDecayStore.evaluate`, `MAX(occurred_at)` from `xp_event` for
  that one skill) never depended on the category in the first place — and it
  closes Flexibility's gap too: the original canvas text asked to wait for
  its XP rate before writing a hint, which left the single-skill body's
  fallback broken ("...Friday. unless you practise.", a lower-case clause
  after a full stop, since only the prefix was ever tested). No skill needs
  a wait any more. `DisplayCopyPolicy.Banned.schedules` bans "session" and
  "train"/"training" app-wide — this copy is judged by the same rule as
  everywhere else, and that rule is not this branch's to loosen.
- **Art:** attach the first skill's pixel icon as the notification thumbnail.
  Reuse the frozen-artwork path from `nt-level-up-art-payload`; don't build a
  second one. The receipt header uses the same skill icon, not the generic book.

  **Built: both halves (second review, blocker-adjacent fix).** The
  receipt/banner half was already built: the digest's `iconToken` is
  `.skill(<first at-risk skill>)`, which `PhoneOutcomeIcon`/`WatchOutcomeIcon`
  already render generically. The notification-thumbnail half is now built
  too, without reusing `nt-level-up-art-payload`'s own type end to end (that
  path hard-requires the level-up category and a `final_level` field decay
  has no equivalent of): a new, lighter `NotificationArtworkPreview.parse`
  (`Sources/IronroadCore/LevelUpNotificationPreview.swift`) recognises both
  the level-up and decay-warning categories from `schema_version`/`route`/
  `icon_token` alone, and `LevelUpNotificationDelivery` (the notification
  service extension) now attaches `LevelUpNotificationThumbnail`'s bundled
  art for either. `APNsPushProvider` sends `icon_token` (and
  `mutable-content`) for a decay-warning push the same as a level-up one.
  The rich, expandable press-and-hold layout stays level-up-only and
  untouched — that is answer (d), still declined, not this thumbnail.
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

**Built: the reconciling-where-possible row, the wire kind, the capability
gate and the native display — not the richer per-row copy.
[ASSUMPTION]** `SQLiteSkillLedgerStore.entries` merges `skill_decay_event` in
by date alongside earned/granted awards — one row per nightly decay event,
`kind: "decay"` (`SkillLedgerEntryKind.decay`), `xp` negative. A plain sum of
every entry's `xp` reconciles to `SkillTotals.total` **for any skill that has
never carried a muscle-memory bonus** — `SkillTotals.total` is
`earned + granted + muscleMemory − decayed`, and this ledger has no row for
`muscle_memory_event` (`v14-muscle-memory`'s own migration comment: "nothing
but the totals projection reads it"), so once a skill's `muscleMemory` is
nonzero the row sum undercounts the total by exactly that amount — a known,
documented and tested gap (`SkillLedgerPayload`'s own doc comment,
`SQLiteSkillLedgerStoreTests.rowSumDoesNotReconcileWhenMuscleMemoryContributed`),
not the "exactly" this line originally claimed. `kind` stays the free string
the type already was, so an old client that has never heard of "decay" keeps
decoding the page — but the row itself is capability-gated behind
`X-Ironroad-Decay-Ledger: 1` (second review, blocker fix), the same shape as
`X-Ironroad-Decay-Forecast` on `/skills`, so an old client that has not opted
in gets none of these rows at all, not merely an unrendered kind it happens
to tolerate. `workoutTitle` is "Nightly decay". `PhoneSkillDetailScreen` renders a
decay row correctly: "−13 XP" in the decay colour, labelled "Atrophy" (second
review, blocker fix — it previously floored the negative `xp` at zero and
read "+0 DECAY"). The row does not yet carry a per-row "· level 5 → 4"
annotation or a "grace ended <date>" note: `skill_decay_event` stores only
`xp_removed` per night, not the level before/after, so that annotation needs
its own derived computation (replaying the ledger up to that row) — a
cosmetic follow-up on top of data that is already correct and tested, not a
blocker to it. Paging is trimmed one-directionally: when the award list is
truncated, decay rows older than the oldest shown award are trimmed too, so
none floats from a period whose award is missing (second review, should-fix
— the reverse direction was tried first and reverted: decay is nightly, so
it is almost always the truncated list, and trimming awards to match it
deleted real, complete award history unrelated to the bug). See
`SQLiteSkillLedgerStoreTests
.awardTruncationTrimsTheDecayGapItLeftBehind`). **Limit (fourth review,
nit):** the trim only removes decay rows *older* than the oldest shown award,
so it cannot itself create a gap between two award rows that are both shown
in full — but if a skill has piled up more than 100 non-zero decay nights,
`hasMore` is set for the same reason an award-truncated page sets it, and the
decay rows beyond that page's limit are simply not present between the award
rows they belong among. Nothing marks that spot; it is silent by the same
"by design" reasoning as the trim above, not a new gap this trim opens.

### D4. Quiet hours: no notifications from 10pm to 6am

> "push shouldnt land at 4am. respect a blackout period of any notifications
> between 10pm and 6am"

This covers every Ironroad notification, not just decay warnings: workout
results, level-ups, corrections and decay digests.

- Anything due between 22:00 and 06:00 waits until 06:00, and the weekly decay
  warning therefore lands at 6am.
- **Confirmed by Ollie, 24 September 2026 (answers a and b, `qa-owner-answers-0924`):**
  - The window follows the phone's own local time zone, read fresh at every
    claim attempt, not snapshotted.
  - Held notifications are **not** merged. Ollie: **"several at once"** —
    each one (a late workout result, a level-up, the weekly decay warning)
    is delivered separately at 06:00, in due order. This reverses the
    assumption this section originally recorded.
- Building: `nt-quiet-hours` on `claude/nt-quiet-hours`, PR #165 — already
  built to both confirmed answers; no follow-up fix is owed for either.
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
within the day — once the day's own decay evaluation has run. Deploy cron
frequency itself (out of this branch's reach) is unchanged; this is app code,
not infrastructure.

**Correction (second review, nit):** "within the hour" is not true for the
whole day. `evaluateDigest` is only checked once `lastEvaluatedEpochDay`
already equals today, which itself only happens once the day's decay
evaluation has run — at or after `evaluationHourUTC` (03:00 UTC by default),
on the next scan tick. An arrow that turns true between 00:00 and ~03:00 UTC
therefore still waits for that tick before its digest is even checked, up to
about `evaluationHourUTC` plus one `scanInterval` — roughly four hours by
default — not within the hour. This is unchanged from before this fix: the
fix closes the up-to-a-day gap between the once-nightly digest and the live
tile, not this narrower, pre-existing window right after the UTC day turns
over.

This does not, and cannot, fully close the gap the weekly throttle itself
creates: if a digest already fired for a different skill within the last
seven days, a second skill's arrow can still show before its own push clears
that floor. That is the accepted cost of the throttle Ollie kept, not a new
gap this change opens.

**Evidence:** `SkillDecayServiceTests` — a digest is retried every tick once
decay has run for the day, not gated to one attempt per calendar day.

**Interaction with D4/quiet hours (fourth review, nit):** the "within the
hour" figure above is this branch's alone and assumes nothing holds the push
back once it is due. D4's blackout (`nt-quiet-hours`, PR #165) holds any
notification due between 22:00 and 06:00 UK until 06:00 — and a typical
digest, created just after the 03:00 UTC decay run, falls inside that window
for most of the year. Once both branches are live, the push routinely trails
the arrow by two to three hours, not one; neither PR's description says so
today. Whichever of the two PRs merges second should add this sentence to
its own body, since the interaction only exists once both are in.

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
- **(e) Level-down notice — not built.** *Replaced on 29 December 2026: a
  level lost has a page of its own in the app, and still no push
  (`docs/product/2026-12-28-owner-answers-train.md`).* A drop stays silent apart from the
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
   scolding. Resolved: not built (answer e). Reopened and answered yes on
   29 December 2026, as a page in the app.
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
  - Several notifications held overnight are delivered as separate pushes at
    06:00, due-ordered, never merged (answer b, 24 September — reverses this
    bullet's original assumption; already the built and tested behaviour on
    `nt-quiet-hours`, PR #165).
  - Nothing sends inside the window.
- **Ledger:** decay rows reconcile to the total for a skill with no
  muscle-memory bonus (the gap when it has one is itself tested and
  documented, not silently left unproven). Old clients' ledger reads are
  unchanged — gated behind `X-Ironroad-Decay-Ledger: 1`, not merely an
  unrendered `kind`. A truncated award page never shows a decay row from a
  period it cannot vouch for (corrected third review: only this one
  direction trims — decay pages far outnumber award pages, so trimming
  awards whenever decay is the truncated list would silently drop complete
  award history that has nothing to do with the gap; a decay-only
  truncation leaves every award row exactly as fetched). A paused night
  that removed 0 XP is excluded outright, never shown as an Atrophy row.
- **Native:** receipt and Watch receipt copy, the tile VoiceOver string, and
  the push thumbnail. Update `IronroadDecayWarningAcceptanceTests`, which looks
  for today's warning text, and re-run it with the recipe in the operations
  record.
- **Before enabling `DECAY_DIGEST_ENABLED`:** D1, D2 and D4 are built, then the
  deploy gates in the operations record.
