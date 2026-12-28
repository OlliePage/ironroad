---
name: simulator-review-screenshots
description: "Review screenshots: simctl cannot write to the SSD; inventory review mode may show an empty bag"
metadata:
  node_type: memory
  type: project
  originSessionId: 711fd5a2-29d0-4c23-8d0b-253cdc31c466
  modified: 2026-09-23T13:55:37.410Z
---

- `xcrun simctl io <udid> screenshot <path>` fails with "Operation not permitted" on the SSD (`/Volumes/2TB_SSD_Storage`). Write to the session scratchpad and copy it into `design/reviews/`.
- With `--ironroad-ui-smoke --ironroad-inventory-review --ironroad-demo-inventory` the bag opened empty on 23 Sep 2026 because `bagReady` stayed false; temporarily force it for the review argument in `PhoneRootScreen`, then revert. Unverified against current code.
