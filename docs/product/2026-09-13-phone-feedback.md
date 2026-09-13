# iPhone feedback — 13 September 2026

Ollie requested these changes after using the installed workout release. This
amends the previous tab-panel and forge presentation contracts. The closed gate,
retained tabs, canonical workout scoring and 4,000 XP Kinetics rate remain in use.

| Feedback | Result |
| --- | --- |
| 1. Enjoy forging at the player's own pace | Slower tally, an indefinitely looping forge, then coin collection. Forge, Collect and Continue advance only on a tap. Skip and the accessible static receipt remain available. |
| 2. Remove unwanted workouts | SwiftUI List swipe reveals Delete. The authenticated server transaction excludes the workout, corrects progression and retains a tombstone so sync cannot restore it. Failure keeps the row for retry. |
| 3. Currency belongs in Inventory | Kinetics leaves Skills and is available through Inventory's coin pouch. |
| 4. Remove bloated provider copy | Skills has no integration explanation; Log and Home use provider-neutral introductory copy. |
| 5. Remove the countdown/progress box | The separate skill progress card is removed. |
| 6. Bring training history forward | Individual training entries replace the Earned/Granted/Total XP summary card directly under the level. Set details remain one tap away. |
| 7. Remove the floating brown navigation bar | Detail navigation uses a plain Back control within the translucent panel. |
| 8. Remove the tab close X | A selected tab toggles its panel; accessibility escape remains. Settings retains explicit save/cancel for edits. |
| 9. Reduce the skill hero | The skill icon's tile is 56 points instead of 132 points. |
| 10. Move last-update diagnostics | Read timestamps are available through Settings → Workout diagnostics. |
| 11. Stop refresh jitter | Refresh labels no longer enter/leave Skills. Diagnostics have their own Settings destination; transient notification/sleep labels reserve their line count. The Skills grid sizes to the remaining panel height. |
| 12. Show Map as locked | In the closed-gate release, Map is grey and disabled; the development world and fight Bag keep their existing behaviour. |
| 13. Mirror the Watch resource island | HP, combat level, Energy and Kinetics sit above the lower tabs, using the Watch icons and canonical readings. Unknown values show a dash. Kinetics is the current Watch replacement for Move Points. |
| 14. Move source status out of the Log | The source status card is in Settings → Workout diagnostics. |

## Removal contract

`DELETE /workouts/:workoutID` requires the existing app-write credential and
resolves the current user through the existing resolver. A repeated successful
delete returns 204; a workout outside that user returns 404. It never calls the
source app's delete API. The row disappears only after server confirmation.

The existing deletion projection removes eligible XP, updates the causal suffix,
levels, Kinetics and unopened drops, and preserves opened rewards and played
world state. Existing source/deletion audit contracts remain readable: the
internal `hevy_delete` reason is retained for compatibility and the audit cause
key `user-remove:<id>` distinguishes an explicit Ironroad removal. New correction
copy says “A log entry was removed.” The whole transaction rolls back if replay
cannot safely reproduce the remaining history. No schema migration or scoring
formula change is required.

An in-flight older phone read cannot restore a successfully removed row or its
cache. Completion requests a post-arrival refresh of the shared models, including
when another refresh was already running. Changing connection identity retires
an older response. Audit receipts remain immutable.

## Delivery boundary

The implementation and tests are on `codex/phone-feedback`. Verification is
recorded in `design/reviews/2026-09-13-phone-feedback/README.md`. Deployment and
installation must follow the normal release process: the compatible server must
be available before the phone can use its new Delete action.

Roadmap: `sh-phone-feedback`, `nt-forge-manual-pacing`, `sh-workout-exclusion`.
The roadmap's Pages mirror is publishable from this session. The Claude Artifact
publishing tool is unavailable, so its separate live artifact cannot be updated.
