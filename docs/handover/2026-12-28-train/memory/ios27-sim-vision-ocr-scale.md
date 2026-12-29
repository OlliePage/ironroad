---
name: ios27-sim-vision-ocr-scale
description: "Vision text recognition in the iOS 27 simulator misreads by image size; Ironroad's test reader mixes a 1x and a 3x reading per line (PRs #320/#321, 4 Oct 2026)"
metadata:
  node_type: memory
  type: project
  originSessionId: efb068de-49da-4461-a629-74d268784a17
  modified: 2026-10-04T22:59:30.470Z
---

On the iOS 27.0 simulator (Xcode 27.0) Vision's accurate recogniser misreads correct SwiftUI renders according to image pixel size: from 1.5x up it merges words ("levelis now 30") and reads pixel-font stat tiles as upside-down text ("52+ 8i <li"); at 1x small print (<15 pt) fails ("visiton"). Vision on the macOS host reads the same PNGs correctly, so tests cannot be judged by re-reading attachments on the Mac. Confidence is 1.00 even on garbage, so it cannot arbitrate. Revision 2 vs 3 and orientation hints change nothing.

**Why:** cost an evening of measurement; reading both scales and concatenating doubled text and broke the tests that count rows.

**How to apply:** `recognizedWindowLines` in `app/tests/iOS/PhoneWorkoutPresentationTests.swift` is the shared reader (1x per line, screen-scale swapped in only for small lines whose box fits inside). New OCR tests should go through `WorkoutViewHost`/`PhoneOutcomeTestHost`, not a fresh `VNRecognizeTextRequest`. If OCR tests fail after an Xcode/simulator update, look at the attached screenshot first: so far the app has rendered correctly every time. Related: [[uitest-shared-mac-load]], [[new-mac-mini-m5]].
