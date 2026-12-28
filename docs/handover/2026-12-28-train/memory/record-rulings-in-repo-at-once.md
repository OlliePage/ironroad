---
name: record-rulings-in-repo-at-once
description: "Ollie's design choices must land in the repo (spec, decision log, concept README, draft PR) the same session he makes them, never only in chat or a vault note"
metadata:
  node_type: memory
  type: feedback
  originSessionId: 0caedb7d-e2d5-448a-a0d0-7479916b6494
  modified: 2026-10-04T21:02:22.250Z
---

On 4 Oct 2026 Ollie asked whether his concept-art choices from the session had been lost. They lived only in chat and a vault handover: master's celebrations spec still listed every question as open, AD-039 said "owner selection pending", and eight drawings he had seen existed only in local scratch. He then asked that every unfinished piece sit on a draft PR "with all the context they need to complete it, and the designs that were approved", with the concept art pushed.

**Why:** chat and scratch vanish with the session; a later agent reads the repo and would re-ask or rebuild rejected designs.

**How to apply:** when Ollie rules on a concept, in the same session update the spec, add a decision-log row, mark each frame's verdict in the concept folder README, push every image he has seen (with its `.prompt.txt`), and make sure a draft PR exists whose description embeds the approved art and lists what remains. Related: [[plan-prs-get-built-not-merged]].
