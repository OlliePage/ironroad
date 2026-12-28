---
name: parallel-builders-shared-scratchpad
description: Workflow subagents share the session scratchpad; same-named files overwrite each other
metadata:
  node_type: memory
  type: feedback
  originSessionId: fc2c7bc0-5c1f-4d66-b6c7-4ffc1e6fb0fd
  modified: 2026-12-27T16:00:04.013Z
---

Subagents in a workflow share the lead's session scratchpad. On 27 Dec 2026 a builder saved its own `pr.md` there and the lead then sent that text to the wrong pull request.

**Why:** nothing warns when a file of the same name is replaced.
**How to apply:** tell every builder to keep temporary files, PR text included, in its own node Scratch folder; keep the lead's in a `lead/` subfolder; read a body file before `gh pr edit`. GitHub keeps old bodies in `userContentEdits` (GraphQL). See [[subagent-cwd-roadmap-guard]].
