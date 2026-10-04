# avatar

The avatar's Reduce Motion variants. Removed on 4 October 2026 (node `sh-remove-accessibility`); stored in
`AvatarReduceMotion.swift.txt`. Line numbers are those before the removal, at the merge commit `bc8c1cf9`.
Walking, transitions and the animated frames stay.

| Piece | What it did for the player | Original | Removed in | Screen |
|---|---|---|---|---|
| `AvatarDirector.reduceMotion` guard in `legChanged` | Skipped the walk between map nodes and went straight to the idle. | `Apps/Shared/Avatar/AvatarDirector.swift:81-85` | c75475d0 | World map, avatar marker |
| `AvatarDirector.reduceMotion` branch in `idleDays` | Skipped the camp-state transition chain. | `Apps/Shared/Avatar/AvatarDirector.swift:136-141` | c75475d0 | World map, avatar marker |
| `AvatarAnimator.tick` guard | Held frame 0 instead of animating. | `Apps/Shared/Avatar/AvatarSpriteView.swift:148-151` | c75475d0 | Avatar sprite everywhere |
| `PhoneRootScreen` setting push | Copied the system setting into the director. | `Apps/iOS/PhoneRootScreen.swift:709, 712-714, 1349` | c75475d0 | iPhone root |

Tests removed: `reduceMotionSkipsWalkAndChain` (`AvatarDirectorTests`) and `reduceMotionHoldsFrameZero`
(`AvatarAnimatorTests`).

## Avatar lab (Task 4)

Stored in `AvatarProofAccessibility.swift.txt`. Line numbers are those before the removal, at commit `058928c8`.

| Piece | What it did for the player | Original | Removed in | Screen |
|---|---|---|---|---|
| Viewport label | "Live technical avatar, <treatment> camera" on the 3D view. | `Apps/iOS/AvatarProof/AvatarProofRenderer.swift:343, 349` | 68401f24 | Avatar lab (DEBUG) |
| Reduce Motion plumbing | `shouldAnimate(active:reduceMotion:)`, the renderer's `reduceMotion` state and the lab's still-pose flag and caption. | `Apps/iOS/AvatarProof/AvatarProofConfiguration.swift:58-59`, `AvatarProofRenderer.swift:81-188, 339-348`, `AvatarRuntimeProofScreen.swift:8-14, 31, 61, 92` | 68401f24 | Avatar lab (DEBUG) |
| "Turn camera around" label | Named the icon-only button. | `Apps/iOS/AvatarProof/AvatarRuntimeProofScreen.swift:59` | 68401f24 | Avatar lab (DEBUG) |

Test changed: `lifecycleAndAccessibilityOverridePlayback` became `lifecycleOverridesPlayback` (the reduce case went).
