---
name: qa-rig-live-proof-captures
description: "How merged roadmap items get promoted to live with simulator captures; QA-rig shortcuts (setup-code paste, lift sampler) and the limits found on 14 Oct 2026"
metadata:
  node_type: memory
  type: project
  originSessionId: 2a09bf0b-ce92-4027-bc66-bd36ee8c5865
  modified: 2026-10-14T10:15:55.476Z
---

On 14 Oct 2026 (PR #387) merged items were promoted to `live` using reviewed simulator captures of code identical to the shipped TestFlight build. The captures are in `design/reviews/2026-10-14-live-proof/`, and its README lists what is still held and why. Ollie accepted this standard. A capture counts only when the item's own summary can be checked yes/no against the picture.

**Why:** most of the merged backlog had only unit tests behind it. Promoting on tests alone would misstate the product.

**How to apply:**
- Connect the app to the QA rig in one step: `tools/connection/setup_code.py --env tools/qa/data/qa.env --url https://localhost:8443 | tr -d '\n' | xcrun simctl pbcopy <udid>`, then tap Paste on Settings > Connection. iOS shows an "Allow Paste" prompt, and you must tap Allow.
- To get any exercise into Log > Lifts, write an uncommitted fixture holding one set per template, keep it out of `tools/qa/fixtures` once done, and `ironroad-qa send` it. Relaunch the app afterwards so Lifts refreshes.
- The rig cannot honestly show Energy debits (the rig's fast replays leave Energy at 0), the pause toggling off, or fights (closed in the shipped app).
- `claim.py --teardown` only clears `Scratch/ironroad/<node-id>`, so name the foundry run after the node id.

Related: [[simulator-review-screenshots]], [[one-simulator-per-builder]], [[roadmap-claim-gotchas]].
