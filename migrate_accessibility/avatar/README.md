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
