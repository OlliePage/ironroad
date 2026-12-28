---
name: many-builders-at-once
description: Ollie wants many sub-agents building independent pieces at once and a steady stream of updates; never work one piece at a time
metadata:
  type: feedback
---

On 28 December 2026 (14:20) Ollie said: "I'm not happy with the progress, at the speed of progress. Can you think about how you can spin out sub-agents to work independently and really cover more ground, because there's not enough updates coming through?"

**Why:** the lead was building one slice at a time, wrote nothing else while a check or a release ran, and kept a self-made cap of two app builders. On 28 September Ollie had already declined such a cap.

**How to apply:** keep one builder on every piece whose files are independent; writing never waits for the Mac. Only builds take turns (`Scratch/ironroad/builders/turn.py`, rules in `RULES.md` beside it). Release each piece when it is ready, and start the next builder as soon as one finishes. The limits that remain: 30 minutes of tests a day per branch, about 40 GB free on the internal disk, one release at a time. See [[train-in-ironroad-build]], [[testing-never-eats-the-day]], [[spare-build-macs]].
