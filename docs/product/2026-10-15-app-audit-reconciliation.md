# Audit register reconciliation, 15 October 2026

Completed nine-finding Part A slice in PR #335, proposed child
`qa-audit-register-part-a`. The original
[`qa-audit-closeout` brief](../superpowers/specs/2026-10-05-qa-audit-closeout.md)
retains the remaining Part A gaps, final recapture and full audit acceptance as
parent follow-up work. Root owns roadmap reconciliation and final readiness/merge.
Inspected current implementation/guards at master `5d8611b7`, and the existing
PC2/PC3/PC4/PC8 JPEGs. These historical captures are not a new TestFlight or
physical-device qualification.

Nine findings have both a relevant guard and a matching inspected capture:
F20, F22, F23, F24, F27, F39, F40, F41 and F43. Their register entries now
record both repository-relative paths. The existing register test enforces
those paths; its rules are unchanged. F39's name-fit test uses the fixed tile
font and available width, with no larger-text dependency.

The original brief proposed closing fourteen findings from a table of file
names. Inspection found five limits that prevent doing that:

| Finding | Why it remains open |
|---|---|
| F03 | The shared headline guard covers Watch too, but the recorded capture proves phone Home only. Watch Home capture is pending. |
| F13 | The inbox-list capture does not show the individual multi-skill reveal pages. Record a guard and capture for the reported card behavior. |
| F14 | Sequence tests cover separate skill/Power pages, but the listed after-image shows the inbox list rather than that sequence. |
| F17 | Whole XP is shown, but the same Home capture still truncates the workout title. The compound finding is not fully resolved. |
| F25 | The skill-history capture still shows two complete cards and a partial third. A line-limit guard alone does not prove the row-density complaint fixed. |

F18 stays open: the grid capture still has an unlabelled progress bar. F21's
visible next-level label is present, but a specific visible-text guard is
still needed. F31's runtime fragment art exists on master; a matching casket
capture is still needed. F32 records the owner's 4 October decision to park
the fragment-purpose/naming work; subsequent art selections are a separate
decision. F29 remains unchanged.

The PC0 checkboxes now reflect the existing QA activity flag test, register
test and capture runbook. The full-suite checkbox and final audit guard are
left pending. No test is added that would fail merely because the remaining
siblings have not landed.

The floating shell, connection, Energy, skill-history and other siblings must
provide their own matching guards/captures. Once their changes are merged,
Part B repeats the complete capture set at one inspected commit. Simulator
proof, physical-device acceptance and live release remain separate states.

Verification: the existing `AppAuditRegisterTests` suite passed all 11 tests
on 15 October. The filtered run compiled the current package; it did not run
the complete application suite or produce new captures. Repository-relative
guard/capture paths and the changed Markdown link were checked separately.
