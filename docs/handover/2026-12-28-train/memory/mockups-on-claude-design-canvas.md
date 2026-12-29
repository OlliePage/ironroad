---
name: mockups-on-claude-design-canvas
description: "Ironroad mock-ups go on a Claude Design canvas built from the app's own pieces, never freehand screenshots"
metadata:
  node_type: memory
  type: feedback
  originSessionId: b6380084-3395-4091-93f8-7baa1897e49d
  modified: 2026-12-28T12:59:08.538Z
---

Draw Ironroad mock-ups as artboards on a Claude Design canvas, extending the existing canvas for that feature (a new page beside the approved boards), not as PNG pictures.

**Why:** On 28 December 2026 Ollie rejected four atrophy pictures: "it looks like you just freehanded it without really considering how the rest of the app looks". Flat panels and an invented slide-up sheet did not match the app.

**How to apply:** Reuse the real frame, gate art, lift pictures and rust stones; port `stoneSurface` and `skillTileSurface` from `app/sources/Shared/IronroadStyle.swift` as textures; open pages in place inside the frame, not as sheets. Compare each board side by side with a real capture before sending. Give one playable board. The atrophy canvas is https://claude.ai/artifact/KJyJvkYcoHbkfATKKBxsas. See [[visual-parity-with-approved-prototype]] and [[art-quality-gate-before-sending]].
