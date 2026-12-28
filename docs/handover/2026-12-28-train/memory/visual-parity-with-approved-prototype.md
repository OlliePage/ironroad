---
name: visual-parity-with-approved-prototype
description: "Judge native UI builds side by side against the approved prototype artifact, not against the design doc's text"
metadata:
  node_type: memory
  type: feedback
  originSessionId: 5ac33805-b0f4-49e6-9950-b588e5e154b0
  modified: 2026-09-28T15:04:36.526Z
---

On 2026-09-28 Ollie rejected the native diary celebration screens as "very different designs from what was agreed". The agreed design was the playable prototype artifact (https://claude.ai/artifact/XNQG7XAGFKhPkZ3M9eNiU3). The build used smooth circles, SF-style icons and rounded pill buttons where the prototype had pixel medallions, pixel sprites and stone bevel tiles. I had passed it by checking DESIGN.md's feature list.

**Why:** a text checklist lets a build pass while it looks nothing like the agreed picture, and Ollie judges by the picture.

**How to apply:** for any UI built from an approved prototype or canvas, require the builder to render reference frames from the prototype itself (headless Chrome at the device size) and deliver side-by-side comparison images. Review those pairs before showing Ollie anything. Port the prototype's CSS tokens, fonts and sprite recipes literally. Related: [[plan-prs-get-built-not-merged]].
