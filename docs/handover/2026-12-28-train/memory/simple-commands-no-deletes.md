---
name: simple-commands-no-deletes
description: Keep shell commands short and single-purpose; never bury rm (or any deletion) inside a chained command
metadata:
  node_type: memory
  type: feedback
  originSessionId: 7ce9b43d-6c4b-4e5e-a0e2-e1eff91cf918
  modified: 2026-09-22T20:44:22.397Z
---

Run one short, readable shell command per step, and never chain a deletion (`rm`, even of one
generated file) into a longer command. Prefer the file editor (Read/Edit/Write) for code and
file replacement, and generate outputs to a scratch path rather than deleting the target first.

**Why:** On 2026-09-22 Ollie rejected a command that chained a Python edit, a grep, an `rm` of the
generated calibration report and a `swift run`: "too complicated and it contained rm -rf which is
dangerous". He can't vet a long chain at a glance.

**How to apply:** split multi-step work into separate tool calls; replace files via Write/Edit;
if a tool refuses to overwrite, write to the scratchpad and copy contents in with Write.
