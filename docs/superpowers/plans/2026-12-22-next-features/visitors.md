# Lane `visitors`: the Stoker, the Willow and the Floating Llama, server side

Node: `it-random-events-health`. Migration: the next free number, only if you need one.

The Roadwarden (Endurance) is live in production and must behave exactly as it does now: same seeds, same arrivals, same requests and replies, same installed apps. The other three Health visitors have templates, ladders and judges in Core but can never arrive or be completed.

Rules on record, `docs/product/2026-09-14-random-events.md`: Health-fed visitors are judged on the phone and completed by an attested claim; raw Health data never leaves the phone (step 5 of "How a visit works" and nearby); the table "The six visitors" gives each visitor's challenge; "The ladders" gives the numbers; 8% a
session, five days between arrivals, fourteen-day window; "keep random events off if it cant be shown" (about line 514). The names of the Stoker and the Willow are placeholders until new art arrives; the ids are stable. So: everything new stays behind its own default-off server flag, separate from `ROADWARDEN_ENABLED`, and
also needs the phone to have said it can judge that visitor.

Code: `Sources/IronroadPersistence/SQLiteRandomEventStore.swift` (`setCapability`, `complete`, `issueRoadwardenAfterDerivedAward`, `issueRoadwardenAfterHealthSession`), its two callers in `SQLiteDerivedAwardStore.swift` (about 233 and 361) and `SQLiteActivitySettlement.swift` (about 120), the routes in `WebhookRouter.swift` (about 780-845; the
capability body has an exact key set), `RandomEventPayloads.swift`, `Apps/Shared/Orchestration/RandomEventHealthProof.swift`, `Sources/IronroadServer/ServerConfiguration.swift` (about 551).

1. **Capability** per visitor. Old phones keep sending exactly `{"roadwardenHealth": …}` and get exactly today's answer. New phones may add the others. An older server must refuse the new keys cleanly, so say how a new phone should cope with that. Turning one visitor on or off must not reset another's `enabled_at`.
2. **Arrival.** After a positive derived award or activity settlement, offer the Health visitors whose capability and flag are on and whose skill was trained inside `historyDays` (read what "trained" means for the lifting visitors and use the same meaning). With only the Roadwarden enabled the random stream must draw the same
   numbers as today: prove it by comparing against the present code for a large number of proof ids. One live visit at a time and the five-day gap are shared with the lifting visitors.
3. **Completion** for minute-based challenges: the proof must match one single sitting, the right skill, the right source, and fall inside the visit. Prayer awards may group several sittings into one award: read `DerivedAwards` and the phone's prayer path, and refuse anything that could let a day's total pass as one sitting. If the
   stored award cannot show that, say what the claim must carry, without sending raw samples. Repeats, conflicts and late submissions behave as for the Roadwarden.
4. **The phone's evidence rule** in `RandomEventHealthProof` for minutes, tested on Linux, with the Roadwarden's function unchanged. No native wiring: list what `Apps/iOS/PhoneRandomEventStore.swift` will need.
5. `GET /events` never shows a visit whose flag or capability is off, including as a farewell.

Tests: Core, persistence, routes and Orchestration for all three; every Roadwarden test unchanged; boundaries of minutes, window and history; two users; switching a flag off mid-visit; a proof reused for two visits; a deleted or corrected activity.
Propose the runbook text for the new flag. No release note: nothing is switched on.
