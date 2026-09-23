# Addendum to the generated-mesh-inputs plan — 2026-09-23

Applies to `docs/superpowers/plans/2026-09-07-generated-mesh-inputs.md` and its
spec, `docs/superpowers/specs/2026-09-07-generated-mesh-inputs.md`. Both stay
in place as the design record; this addendum is what actually gets built,
sixteen days later, against master as it now stands.

## What changed since the plan was written

**Only the documents reached master.** `origin/mesh-inputs`
(`94147a80096fd768ce852bb9123854ffe2f65d4e`) is an ancestor of `origin/master`
— confirmed with `git merge-base --is-ancestor` and `git log
origin/master..origin/mesh-inputs` (empty). That single commit added the spec,
the plan and the `ch-mesh-inputs` roadmap node at status `designed`; it never
touched `tools/art/validate_art.py` or `docs/art/art-pipeline-contract.md`.
The roadmap's branch registry (`docs/roadmap/tech-tree.json`, entry `name:
"mesh-inputs"`) records `"role": "merged", "ahead": 0, "files": 0"`, which is
true of the registry-tracked commit count but reads, to a person skimming the
board, as if the feature itself merged. It did not: `grep -n "No generated
meshes as sources" docs/art/art-pipeline-contract.md` still finds the old,
unamended §6 bullet, and `validate_art.py` has no `check_raw_inputs`,
`IN_HEADER` or `PROVENANCE_FIELDS`. This addendum does the implementation the
plan specified and never landed.

**Task 1 is obsolete.** The plan's Task 1 adds `"accepted"` to
`STATUSES` because AD-010 through AD-012 were written with that status and
§2.6 never defined it, so `validate_art.py` was red on master. That is no
longer true: AD-010 is now `superseded by AD-027`, AD-011 and AD-012 are both
`in build`, and `grep -n '| accepted |' docs/art/decision-log.md` matches
nothing. `python3 tools/art/validate_art.py` passes clean on current master
without any status change. Task 1's own tests
(`test_accepted_is_a_status`, `test_real_decision_log_is_clean`) would test a
problem that no longer exists — `test_real_decision_log_is_clean` is also
already redundant with the suite's existing `test_real_repository_passes`,
which calls `va.validate(REPO)` and so covers `check_decision_log(REPO)` too.
**Task 1 is skipped.** `STATUSES` stays `{"in build", "proposed", "rejected",
"anchor"}` and this work does not touch it.

**Identifiers the plan assigned are now taken.** The plan wrote AD-013 for
the new decision-log row and named the new check T-ART-06. Both names are now
in use by unrelated, already-shipped work:

| Plan's id | Now belongs to | Evidence |
|---|---|---|
| AD-013 | Watch art must match the eleven supplied concepts (2026-09-09) | `docs/art/decision-log.md:27` |
| T-ART-06 | The approved-visual manifest check (`check_approved_visuals`, pinned anchors/hashes/prompts) | `tools/art/validate_art.py:283-330`; contract §8 row |

T-ART-07 (contract-authority pointers, same function) is also taken. The
decision log's highest id is AD-028 (`| AD-028 | 2026-09-08 | Adopt
intent-only... |`). This work uses **AD-029** for the decision-log row and
**T-ART-08** for the new conformance check, the next free ids of each series
as of 2026-09-23. `T-ART-03` (id-sequence and status checks) enforces the
AD numbering at validator level, so a wrong id here would fail the gate, not
just look wrong.

**Origin and status for AD-029.** The plan's draft row used `origin: AI`,
`status: accepted`. `accepted` is not a valid status (Task 1 above), and the
precedent for "an AI session proposed it, Ollie adopted it the same session"
— which is exactly what the spec's own header says happened on 2026-09-07 —
is logged as `origin: USER` elsewhere in the log (AD-010's "chosen by Ollie",
AD-016's "Ollie approves ... and says 'looks amazing let's build it'", AD-018's
"Ollie accepts"). AD-029 follows that pattern: `origin: USER`, `status: in
build` (the contract text and the validator check are being built in this
PR, which is what `in build` means elsewhere in the log — see AD-002, AD-009).
**`[ASSUMPTION]`**: marked in the PR body; if Ollie would rather this row
read `origin: AI` (crediting the session that wrote the spec, distinct from
Ollie clicking accept), that is a one-line edit to the row, not a re-plan.

## What this addendum actually builds

- **Task 2** (renamed check: `T-ART-08`, not `T-ART-06`) — `check_raw_inputs`
  in `tools/art/validate_art.py`, the `IN_HEADER` pattern, and the plan's six
  failing-first test cases in `tools/art/tests/test_validate_art.py`, unchanged
  in substance from the 2026-09-07 plan (only the row id in assertions/comments
  moves from T-ART-06 to T-ART-08).
- **Task 3** (renamed: AD-029, T-ART-08) — the contract's version bump (to
  1.2.0 — master's version line already reads 1.1.0, amended 2026-09-08, so
  this is the next minor bump, not the plan's stale 1.0.0 → 1.1.0), the §6
  bullet rewrite, new §3.4, the §5 location row, the §8 conformance row for
  T-ART-08, and the AD-029 decision-log row.
- **Task 1 is not built.** No `STATUSES` change, no Task-1 tests.

## Files touched

- `tools/art/validate_art.py`
- `tools/art/tests/test_validate_art.py`
- `docs/art/art-pipeline-contract.md`
- `docs/art/decision-log.md`
- `docs/roadmap/tech-tree.json` — the `mesh-inputs` branch-registry entry's
  `note` gains a correction that the registry commit count is accurate but
  the feature itself did not land until this PR, so a future reader of the
  registry is not misled the same way this survey nearly was.

## Steps

- [x] Verify the survey's four claims against the actual repository state
      (branch ancestry, contract text, validator source, decision-log ids).
- [ ] Task 2: write the six failing tests, watch them fail for
      `AttributeError: module 'validate_art' has no attribute
      'check_raw_inputs'`, then implement `check_raw_inputs` /
      `IN_HEADER` / `PROVENANCE_FIELDS` and add it to `CHECKS`, at the
      T-ART-08 id.
- [ ] Task 3: version bump, §6 rewrite, new §3.4, §5 row, §8 row (T-ART-08),
      AD-029 in the decision log.
- [ ] Correct the `mesh-inputs` branch-registry note in
      `docs/roadmap/tech-tree.json` so it stops implying the feature merged.
- [ ] Run `python3 -m pytest tools/art/tests -q` and
      `python3 tools/art/validate_art.py` clean after every task, per the
      plan's Global Constraints.
- [ ] Open the draft PR; keep the claim active for review.
