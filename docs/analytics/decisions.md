# Analyst-readiness decisions — 6 October 2026

Requested audience: a human analyst using DataGrip locally. The user approved a
permanent calculation record and an overall review of table names, fields, keys
and relationships. Local DataGrip access was selected during the review.

## Delivered design

1. Add three source tables for immutable initial calculation evidence. Capture
   original inputs, causal context and credited results atomically; keep later
   changes in the existing Energy-check and history ledgers.
2. Keep operational table names stable. Publish a separate account-scoped SQLite
   mart with descriptive table/column names and real composite foreign keys.
   Broad source renames would break app SQL without resolving measure ambiguity.
3. Distinguish logged workouts, canonical activities, derived awards and legacy
   unclassified entries. Separate current, originally captured and adjustment
   facts. Never manufacture historical calculation provenance.
4. Catalogue every source table/column/declared FK, but export rows only from the
   reviewed workout/activity/Energy domains. Dictionaries explicitly identify
   the other domains as catalogued only.
5. Keep row data private and outside Git. Export one account from one read
   transaction. Fail on missing required schemas, unsupported receipt versions,
   broken joins, non-finite measures or an existing destination.
6. Deliver examples and join guidance. Expose restricted raw calculation context
   only via explicit opt-in; omit operational tokens/queues by default.

## Publication assessment

The operational database is a sound application foundation, but not a ready-made
warehouse. The high-risk issues are semantic, not cosmetic: replay changes rows,
several audit sources overlap, and many older source constraints do not encode
account ownership. The local mart provides a first analyst contract without
pretending those source-wide issues have all been repaired.

Required follow-ups before claiming a complete game-wide warehouse:

- Add domain marts for items/rewards, journeys/diaries, fights and forecasts with
  reviewed grains and measures; these currently have metadata coverage only.
- Audit real source orphans before adding composite ownership FKs to older
  tables. Preserve existing globally unique IDs and migration compatibility.
- Differentially verify all-account XP totals against the application before
  publishing a consolidated XP fact. Current base XP is not net credited XP.
- Establish an owner-approved snapshot refresh/retention schedule if recurring
  reporting is wanted. This change creates no background refresh or public access.

Original calculation capture starts only when v72 is deployed. Opening a local
extract does not deploy that migration or change production scoring.
