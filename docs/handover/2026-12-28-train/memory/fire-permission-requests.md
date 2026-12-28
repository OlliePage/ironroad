---
name: fire-permission-requests
description: "When a tool needs a permission, send the request and use it; never skip the check because it would ask"
metadata:
  node_type: memory
  type: feedback
  originSessionId: fc2c7bc0-5c1f-4d66-b6c7-4ffc1e6fb0fd
  modified: 2026-12-28T12:18:25.939Z
---

On 28 December 2026 a check on a new iPad simulator was skipped because access to it had not been granted. Ollie: "I've
approved all permissions, and you shouldn't be skipping things if they need permission... just fire the notice for me to
approve it."

**Why:** the work came back less checked than it could have been, for a prompt Ollie would have accepted in a second.

**How to apply:** ask for the permission straight away (for a simulator, `attach` with its id), carry on with other work while
it waits, then go back and do the thing. If the app says it did not ask because another request came just before, try again
shortly. The rules on what must be asked in words first (money, deleting, wider access) still stand.
Each new simulator has a new id and so asks again: see [[one-simulator-per-builder]].
