# Iron Road lamp ritual implementation handoff

**3 October 2026 · iPhone and Apple Watch · Supporting specification for the concept renders**

Implement the lamp ritual as a native interaction: choose a quantity and skill, preview the gain, hold to rub, then show the confirmed reward. Keep the existing lamp rules, account isolation and durable recovery. The iPhone already spends lamps safely; this work replaces its list-and-confirmation presentation and adds a Watch entry point through the iPhone.

This document accompanies the [overview board](lamp-ritual-board.png) and [render gallery](index.html). It specifies the intended interactions and identifies the code and assets to build them. The PNGs are visual references, not screen backgrounds or evidence that the feature exists. The current request commissions this handoff, not implementation or deployment.

## 1. Start here

| Resource | Location |
|---|---|
| Render package and this handoff | `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/lamp-ritual-design/renders/` |
| Working local gallery | `http://localhost:63129/` while its preview server is running |
| Original render brief | `/Users/olliepage/SynologyDrive/2024_home/5. agents/ironroad/2026-10-03-lamp-ritual-render-brief.md` |
| Approved interaction storyboard | `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/lamp-ritual-design/.superpowers/brainstorm/16639-1791017077/content/lamp-ritual-flow.html` |
| Repository inspected | `/Users/olliepage/Developer/ironroad` |
| Inspected commit | `1aca6919beddea79854b4e63f7b5d29fd84d818f` |
| Exact generation prompts, asset hashes and assembly notes | [PROVENANCE.md](PROVENANCE.md), [source/asset-manifest.json](source/asset-manifest.json), [source/generation-prompts.json](source/generation-prompts.json) |

Repository paths below are relative to that inspected repository, unless an absolute path is given. Recheck the working branch before implementation. Read `HANDOVER.md`, `AGENTS.md`, `docs/art/visual-standard.md`, `design/style/approved-visuals.json` and `docs/product/2026-09-09-watch-visual-contract.md`. Existing accounting and recovery guarantees take precedence over decorative details in the renders.

## 2. iPhone interactions

### Inventory opens the ritual

Use the real Inventory screen, preserving its navigation, resource strip and slot positions. Tapping the lamp opens its item menu; **Rub** opens a full-screen lamp destination. Do not spend on menu selection or entry. **Done** returns to Inventory, the parent destination, without pushing another Inventory instance.

Reference: [frame 1](lamp-ritual-iphone-1-inventory.png). The render shows a Lesser Lamp stack of three. Use the actual grade and held count. There are four grades, and this flow must support all of them.

**Menu discrepancy:** the render brief says Rub / Examine / Drop; current `PhoneBagItemMenu.lampRows` provides Rub / Examine / Cancel. [ASSUMPTION] Preserve the current lamp menu for this implementation. Adding destructive lamp dropping requires a separate agreed behaviour and supported endpoint; do not wire the artwork's Drop label to an equipment-drop action.

### Choose quantity and skill

Reference: [frame 2](lamp-ritual-iphone-2-choose.png).

- Put the selected lamp above the grid, occupying roughly the upper third, with a restrained warm halo. Its original pixels remain unchanged.
- Show quantity chips ×1, ×2 and ×3 when available. Select ×1 on first entry. Disable unavailable quantities; never silently spend a different quantity.
- [ASSUMPTION] For stacks above three, add a compact “More” quantity control so the redesign retains the existing range of 1 through `min(held, 1_000)`. The render is a three-lamp example, not a new maximum.
- Head the grid “Where should the light go?” and, for quantity one, “Gold shows how far one lamp carries each skill”. Adapt the second line when more lamps are selected.
- Use three columns at the reference phone size. Scroll through all fifteen skills. Each tile shows the real icon, name, level, current progress in green and predicted contribution in bright gold. Show **LEVEL UP** when the preview crosses a level.
- Selecting a tile opens the bottom drawer without spending. Outline that tile in gold and dim the others. Selecting another tile or quantity before submission replaces the preview and resets any hold progress.
- Preserve `LampSpendPresentation.levelsAreLive`: show a loading state until a successful skills read started after entry. A stale cache must not enable spending. On read failure, show “Try again”.

**Ordering discrepancy:** the illustrative grid moves Quads into its first row. `Skill.allCases` explicitly defines canonical phone-grid order: Chest, Back, Shoulders, Biceps, Triceps, Forearms, Quads, Hamstrings, Glutes, Calves, Core, Endurance, Conditioning, Flexibility, Prayer. [ASSUMPTION] Keep that order on iPhone; use the render for tile treatment and density, not a silent change to the familiar ordering.

### Preview and hold

Reference: [frame 3](lamp-ritual-iphone-3-hold.png).

The drawer shows the selected skill, previewed XP, whether a level will be reached, a larger progress bar and **Hold to rub**. For the supplied illustrative fixture, the copy is “One Lesser Lamp: +412 XP, enough to reach level 28”. Generate real copy from the selected grade, quantity and computed outcome.

[ASSUMPTION] Use a one-second hold, matching the storyboard's approximate timing. Measure elapsed time with a monotonic clock. Fill the button continuously; the reference captures about 60%. Tilt the lamp slightly and strengthen its surrounding halo, without recolouring the source art. Use restrained haptic feedback that builds towards completion; stopping early must stop its scheduled feedback.

Release early, move the finger outside the control's accepted bounds, navigate away, lose scene activity, change account, change selection, or invalidate the preview: cancel the unsubmitted hold, reset the fill and spend nothing. At the threshold, atomically enter a submitting state and invoke the coordinator exactly once. A simultaneous release, duplicate gesture callback or repeated tap cannot trigger another request.

Once submission begins, the gesture cannot undo it. Lock quantity and skill for that request. Closing the view may stop presentation, but must retain the coordinator and pending intent. Returning to the app must recover the same request.

### Await confirmation, reveal, then result

Reference: [frame 4](lamp-ritual-iphone-4-light.png) and [frame 5](lamp-ritual-iphone-5-result.png).

After the hold completes, show a pending state while the server result is unknown. A gentle halo is permissible; confirmed XP, a full reward bar, success haptics and a level-up announcement must wait for a validated successful response and durable local settlement.

[ASSUMPTION] Once confirmed, run an approximately two-second reveal: white-gold illumination with amber falloff, slow rays and motes travelling from the lamp into an enlarged selected-skill tile. Count to the **returned** XP, not the preview. A tap skips the remaining presentation to the same confirmed result; it does not cancel or repeat the spend.

If a level was gained, reuse the app's established level-up language and presentation treatment before settling on the result. `PhoneLevelUpSequence` currently belongs to workout outcomes and documents banner/notification presentation, not an arbitrary full-screen level dialog. Share or adapt its presentation primitives for a lamp response; do not manufacture a workout receipt, change its seen state or introduce an extra acknowledgement merely to play a fanfare.

The result uses the actual skill and `levelAfter`, followed by returned XP and current post-spend progress. Use **Rub another (N left)** only when fresh stock and skill data permit another spend. It returns to the chooser with the same grade; [ASSUMPTION] reset quantity to one and retain the skill selection if it remains eligible. **Back to inventory** dismisses to the existing Inventory screen. With zero stock, omit Rub another. If refresh fails after a confirmed spend, retain the confirmed result and offer refresh; do not label that successful spend a failure.

### Small gains and failures are separate states

Reference: [frame 6](lamp-ritual-iphone-6-edge.png). This is a design comparison containing both a small success and an error example. **Do not display both for one transaction in the real app.**

For a small successful gain, retain the same result structure and visible gold contribution. The fixture shows 33% current green progress plus 2% gold, ending at 35%, as the original storyboard explicitly specified. Real values come from the calculation. Do not exaggerate the bar's numeric proportion to make a tiny gain visible; use a glow/edge marker and accessible text.

Distinguish errors by what is known:

| Condition | Presentation and action |
|---|---|
| Nothing was submitted | The brief's “The light didn't reach the road. Your lamp is safe; try again.” is appropriate when the app knows no spend began. |
| Server proves no mutation, such as insufficient stock or a capped skill | Show the existing refusal explanation, refresh bag and skills, then allow a new choice. |
| Request was sent and its result is unknown | Use “The earlier rub is not confirmed. Check its result before rubbing more lamps.” Offer **Check result**, resending the immutable saved request. Never promise that the lamp remains unspent. |
| Recovery storage cannot be read or written | Block new spends, retain recovery data and offer **Try loading recovery**. Do not clear the file to make the UI appear usable. |
| Confirmed response is a duplicate replay | Present the returned outcome as an earlier rub being confirmed. Never reduce stock locally a second time or replay an already-seen celebration as a new reward. |

Keep Inventory's separate **Check unfinished lamp spend** route accessible even when no lamps remain.

## 3. Apple Watch interactions

The Watch keeps its own native navigation and safe areas. The 410 × 502 PNGs are reference canvases; obtain actual device geometry from watchOS rather than forcing the compositor's 205 × 251 drawing coordinates onto every device.

| Frame | Interaction |
|---|---|
| [W1 Choose](lamp-ritual-watch-W1-choose.png) | Tap a lamp stack in Inventory to open the ritual. Show its grade and held count, lamp art, one large skill card, predicted XP and progress. Turn the Digital Crown to change skill; provide accessible previous/next actions as an alternative. The storyboard puts skills that would level up first; keep stable canonical order within each group. Dots indicate position without implying there are only seven skills. |
| [W2 Hold](lamp-ritual-watch-W2-hold.png) | Hold the button, show **Rubbing…**, fill it and increase the halo. Freeze crown selection during the hold. Early release cancels before submission. [ASSUMPTION] Watch spends one lamp per deliberate hold; batch selection remains on iPhone for this version. |
| [W3 Reward](lamp-ritual-watch-W3-light.png) | After the iPhone confirms the spend, show the returned XP and actual reached level. Animate the skill ring from green current progress through the gold contribution. **Rub another** returns to W1 after refreshed eligibility; hide it when exhausted or unresolved. If no level was gained, use gain copy without “reached level”. |
| [W4 Phone unavailable](lamp-ritual-watch-W4-unreachable.png) | Before any request is dispatched, show a drawn phone glyph, “Bring your iPhone closer.”, “Your lamp is safe and hasn't been rubbed.” and **Try again**. Retry checks connectivity and returns to the chooser; it must not silently spend. |

**W4 is not the timeout screen.** Once the Watch has sent an operation, a missing reply may conceal a committed spend. Show a pending/check-result state until that operation is reconciled. Do not convert an uncertain relay error into “hasn't been rubbed”.

### New relay work required

Watch lamp art and counts already exist, but lamp taps do not currently start a spend. `WatchInventoryScreen` selects an owned equipment item's ID; a lamp is a canonical bag stack, not an owned equipment item. Add a lamp-specific destination while preserving the current drag/move handling and account-change resets.

`ConnectionSettings` already has a WatchConnectivity request/reply relay for equipment discovery actions. It is a useful transport example, **not an existing lamp relay** and not sufficient durable recovery by itself. Add a typed, versioned lamp request/result path through the phone's lamp coordinator; the app write key stays on iPhone.

Required relay properties:

1. Persist a stable, account-scoped operation identity before first transmission. Validate grade, skill, quantity, body and scope on iPhone. Persist its association with the canonical server request before sending or acknowledging acceptance.
2. Retransmitting the Watch operation must resolve the same `lamp-<uuid>` server request after reply loss, view dismissal or process restart. A new phone UUID on every relay message defeats server idempotency.
3. Route phone and Watch starts through one coordinator so an unresolved phone spend blocks a new Watch spend, and vice versa. Extend `PhoneLampSpendBook` to accept a validated stable operation; do not call the API directly from the WCSession delegate and bypass its journal.
4. Replies distinguish not accepted, pending/unknown, known refusal and confirmed result. Include a typed accepted response and enough identity to reject stale replies. Do not return credentials, server URLs or Health data.
5. Reconcile an outstanding Watch operation before enabling a new one. Persist enough acknowledgement/result state to avoid interpreting an old retry as a new hold after the phone's pending intent has settled. Server replay is still the final authority.
6. Validate account/scope again when delivering the response. Cancel unsubmitted holds on scope change and ignore late results from another account. Refresh Watch bag/skill reads after success; its stock cannot be decremented from animation completion.
7. [ASSUMPTION] Use foreground request/reply delivery for starts. Do not queue a fresh lamp spend for silent later execution when the phone becomes reachable. Recovery is an explicit check of an already-submitted operation.

Do not create a second WCSession delegate. Integrate with the existing delegate and inject a single coordinator/handler without coupling its state lifetime to the visible screen.

## 4. Assets and layout

### Source assets to use

| Asset | Repository-relative source or exact external location | Treatment |
|---|---|---|
| Lamp masters | `Apps/iOS/RoadwardenAssets.xcassets/RoadwardenLamp<Grade>.imageset/RoadwardenLamp<Grade>.png`, where Grade is Lesser, Standard, Greater or Radiant | Original transparent 1254 px art. Trim deliberate transparent margins for layout; preserve original masters. Scale smoothly, retaining aspect ratio. |
| Watch lamp icons | `Apps/Shared/SkillAssets.xcassets/Items/RoadwardenLamp<Grade>Icon.imageset/RoadwardenLamp<Grade>Icon@3x.png` and existing scale variants | Shared catalog is the Watch source. iOS also has icon variants under `Apps/iOS/RoadwardenAssets.xcassets/`. Verify target membership and resolver before adding duplicates. |
| Fifteen skill icons | `Apps/Shared/SkillIcons.xcassets/Skill<Name>.imageset/Skill<Name>.png` | Reuse `SkillIcon`. Nearest-neighbour sampling; no smoothing or repainting. |
| Navigation and inventory | `Apps/Shared/SkillAssets.xcassets/Navigation/` and `Apps/Shared/SkillAssets.xcassets/Items/` | Keep native Inventory and its existing asset resolvers. Never crop the reference screenshot into production navigation. |
| Game font | `Apps/Shared/Fonts/runescape_uf.ttf` | Use `IronroadStyle.gameFont` for headings, quantities, numbers, badges and buttons. SF/SF Compact remain system fonts for body copy. Do not ship font files copied from macOS. |
| Reward colour authority | `design/items/approved/loot-casket-v1/masters/RoadwardenCasketOpenLit.png` and `RoadwardenCasketBaseLit.png` | White-gold centre, amber falloff, restrained darker surroundings. Reference only: do not add a casket to the lamp scene. |
| Generated stone plate | `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/lamp-ritual-design/renders/source/stone-background.png` | 851 × 1849 RGB concept source. Contains a baked perimeter rail. Inspect size/cropping on device before adoption; avoid duplicating its rail with a second native border. |
| Generated light layer | `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/lamp-ritual-design/renders/source/reward-light.png` | 851 × 1849 RGBA concept source. Static rays and motes are baked together; it is not an animation atlas. |
| Reproducible render layout | `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/lamp-ritual-design/renders/source/render.cjs` | Coordinate and compositing reference only. Translate into native components and constraints. |

The used Lesser Lamp trim is `left: 260, top: 416, width: 741, height: 444` at alpha greater than 12/255. The per-frame manifest records exact source paths, hashes and trim bounds. Do not apply this crop to other grades without inspecting their own alpha bounds.

**Importing the new art:** these two generated plates currently exist only outside the repository. An implementation PR must copy selected sources into a durable repository art location, add appropriate asset-catalog exports and target membership, and retain provenance/hashes. [ASSUMPTION] Suggested new asset names are `LampRitualStone` and `LampRitualRewardLight`; they do not exist yet. Ship only necessary sizes. Runtime must never load absolute paths from this workstation or depend on the localhost gallery.

For animated motes, build a lightweight native Canvas/particle layer or derive explicitly reviewed component assets. A single static light PNG cannot independently animate its rays and particles. For Reduce Motion, use a separate static radial illumination with no baked motes/rays; do not reuse the complete reward-light overlay and merely stop its transform.

### Native presentation guidance

Use `IronroadStyle` and the existing stone/bevel components as the baseline. Tokens: background `#141109`, cream `#F2E6C9`, muted `#A89E7E`, figure `#FFE93F`, phoneBronze `#8B6A35`, phoneBevelDark `#171109`. Green means existing progress; gold means the prospective or newly confirmed gain. Brightness, labels and selection outlines must carry the same information without colour alone.

The iPhone renders are 1206 × 2622, corresponding to the 402 × 874 pt design reference at 3×. On that reference: lamp visible width about 260 pt, three 110 pt tiles with 8 pt gaps in the render, and a 364 pt drawer. Existing Skills uses 6 pt gutters and roughly 16 pt tile labels. These are starting proportions, not fixed frames for every device. Preserve safe areas, support larger text and allow content to scroll. Use real system status bars and Dynamic Island clearance; the drawn status symbols and home indicator are mockup-only.

The render's quantity ×, middle dot and ellipsis needed font fallback, and its level star was drawn. Verify those glyphs in native UI. Use an explicit fallback or a drawn four-point star if the game font lacks them. Keep controls accessible at native minimum touch sizes even when their visible capsule is smaller.

## 5. Code to extend and guarantees to retain

| Existing seam | Implementation responsibility |
|---|---|
| `Apps/iOS/PhoneInventoryScreen.swift` | Replace the lamp sheet's presentation with the new destination. Preserve menu positioning, parent navigation and the separate recovery route. |
| `Apps/iOS/PhoneLampSpendSheet.swift` | Current quantity, freshness, preview, confirmation and recovery wiring. Replace the List/dialog with the new chooser and hold interaction; keep its data gates. |
| `Apps/iOS/PhoneLampSpendBook.swift` | Durable intent and one-spend-at-a-time owner. Add a scoped structured accepted response/event, not just `resultMessage`, for confirmed animation and Watch replies. |
| `Apps/iOS/PhoneRootScreen.swift` | Owns the book beyond the sheet. Its `onBagChanged` refreshes bag and skills concurrently. Maintain this lifetime for dismissed/pending work. |
| `Apps/Shared/Orchestration/LampSpendPresentation.swift` | Reuse `options`, `quantityRange`, `levelsAreLive` and formatting. Add pure display-state/preview data as needed. |
| `Sources/IronroadCore/Lamps.swift` | Sole source of payout and batch semantics. Do not copy the maths into SwiftUI or the Watch. |
| `Apps/Shared/SkillsAPIClient.swift` | Existing typed `spendLamps` route and refusal classification. |
| `Sources/IronroadPersistence/SQLiteLampStore.swift` | Atomic deduction, per-lamp XP awards and request-ID replay. Preserve this contract. |
| `Apps/watchOS/WatchEquipmentScreens.swift` | Add lamp navigation alongside existing equipment and clue handling. `WatchBagArt` already resolves lamp icon names. |
| `Apps/watchOS/WatchEquipmentReadModel.swift` | Contains `WatchBagReadModel` and canonical bag counts. Treat not-loaded separately from zero. |
| `Apps/Shared/ConnectionSettings.swift` | Extend existing WCSession message routing and scope validation for durable lamp operations. |
| `Apps/iOS/PhoneLevelUpSequence.swift`, `Apps/watchOS/WatchLevelUpSequence.swift`, `Apps/iOS/DiaryCelebrationHapticPlayer.swift`, `Apps/Shared/Orchestration/DiaryCelebrationHaptics.swift` | Reuse appropriate celebration presentation and haptic machinery; no new game outcome or receipt from animation. |

A small pure presentation state model should represent loading, choosing, selected, holding, submitting, recovery, revealing and result. Keep the durable operation in the coordinator; closing a view must not reset it. Expose separate transient hold progress and accepted outcome identity. All transport transitions and completion callbacks must check the current account and operation.

The accepted response must be exposed **after** current `PhoneLampSpendBook` validation and durable settlement. It currently discards the response after generating a string. Do not parse that string to discover XP or levels. The response has `xpByLamp`, `xp`, `levelBefore`, `levelAfter`, `bag` and `duplicate`, but no final total XP. Use fresh skill snapshots for the exact result bar; if the implementation needs the exact spend-time progress endpoint, explicitly extend the typed server response. Never infer it from a possibly stale preview or subtract the returned XP from a later total that may include other activity.

### Payout and progress rules

Default shares are Lesser 2%, Standard 5%, Greater 10% and Radiant 25% of the **full XP cost between the current and next levels**, rounded up. They are not a percentage of the remaining gap. `LampSpend.spend` reprices each lamp in sequence at the running level. A batch crossing a level therefore cannot be previewed by multiplying the first lamp's XP by quantity.

Compute green progress from total XP within its current level span, and the gold slice from the outcome up to that bar's end. On crossing, fill the old-level bar and show the new level's remaining progress at result. For batches crossing several levels, report the actual final level and total gain without overflowing a bar. Disable an unavailable skill/quantity combination with its reason. Level 99 cannot accept a lamp; a batch is refused as a whole if a later lamp would start at 99. A lamp that reaches 99 still pays fully.

The supplied Quads 27 → 28, +412 XP and near-empty result bar are illustration values, not validated fixtures for the current economy. Construct test data using `LevelCurve` and `LampSpend`, and use their outputs in production.

### Persistence and retry rules

The existing endpoint is `POST /bag/lamps/spend`, with `{requestID, itemID, skill, quantity}` and phone-held app-write credentials. Canonical request IDs use `lamp-<uuid>`. The server atomically deducts stock and writes one XP award per lamp. The same account/request ID and immutable body replays the original XP result before checking current stock; changing its body conflicts.

`LampSpendIntentStorage` persists before transport in app Application Support under `Ironroad/LampRecovery/<scope-digest>.json`. It uses atomic protected writes and validates version, scope and body checksum. One unresolved intent blocks all new choices. A settlement write failure keeps recovery blocked rather than permitting another spend. Preserve this behaviour and scope checks on late callbacks.

Only the client's explicitly classified no-write refusals settle as rejected. Transport loss, malformed results, unknown server errors and authentication errors are not proof of no spend. Retain the request and use `retry()`; do not generate a new request ID for **Check result**.

## 6. Accessibility and motion

- VoiceOver tile labels include skill, current level, current progress, predicted XP and any level gain. Quantity chips expose selected state. The hold action announces which skill and quantity it will spend.
- [ASSUMPTION] Provide an accessible Rub action that presents the same concrete preview and a deliberate native confirmation for users unable to sustain a hold. Do not make a timed gesture the only way to spend. It must use the same coordinator and idempotency path.
- Reduce Motion uses the [static reward reference](lamp-ritual-iphone-4-reduce-motion.png): no lamp wobble, travelling particles, rays or count-up dependency. Show confirmed XP and final progress directly. Haptics respect the user's settings and supported hardware.
- Dimming unselected tiles must not make the selected preview or active control hard to read. Reduce Transparency should produce an opaque readable drawer.
- Watch Crown navigation must coexist with scrolling and offer accessible adjustment actions. At larger text sizes, grow or scroll the card instead of shrinking essential copy beyond readability.
- Cancel decorative work on disappear/background. Account changes remove the previous account's visible outcome. None of these actions may erase an unresolved spend.

## 7. Acceptance checks

Preserve existing tests in `Tests/IronroadCoreTests/LampSpendTests.swift`, `Tests/IronroadAppOrchestrationTests/LampSpendPresentationTests.swift`, `Tests/IronroadPersistenceTests/SQLiteLampStoreTests.swift`, `Tests/IronroadServerTests/LampRouteTests.swift` and `AppsTests/iOS/PhoneLampSpendRecoveryTests.swift`.

| Area | Required evidence |
|---|---|
| Hold boundary | Early release, drag-off, backgrounding and account change send zero requests. Threshold sends exactly one, including repeated callbacks and rapid taps. |
| Preview | All 15 skills; four grades; quantity changes; stale/read-failure gates; tiny gain; level crossing; multi-level batch; insufficient stock; cap and partial-usability explanations. |
| Confirmation | Returned XP/levels override preview. Pending state never claims success. Skip affects only presentation. Fresh remaining count controls Rub another. |
| Recovery | Persist-before-send, lost response, restart, zero remaining stock, corrupt journal, settlement-write failure and account-switched late response retain existing guarantees. |
| Watch relay | Phone unavailable before send; reply loss after commit; duplicate relay delivery; both apps restarting; simultaneous phone/Watch holds; changed account; exhausted stack; no delayed fresh spend after reconnection. Retries retain identical server intent. |
| Navigation | Done/Back returns to the existing Inventory. Reopening a pending spend exposes Check result. No sibling destination stacking or accidentally reset coordinator. |
| Accessibility | VoiceOver, accessible commit alternative, large text, Reduce Motion, Reduce Transparency, unavailable haptics, Crown and finger input on the Watch. |
| Visual proof | Native phone and Watch captures covering all references plus pending/recovery states. Verify real safe areas, legibility, all grades and target sizes. Do not submit the concept PNGs as runtime proof. |

Use focused automated tests for state transitions and recovery, and native UI/device checks for hold cancellation, touch targets, haptics and Crown behaviour. The current document was produced from read-only source inspection; no app build or runtime acceptance was performed for it.

## 8. Suggested build sequence and delivery

1. Add the pure presentation state and scoped structured response to the existing phone coordinator. Prove that existing persistence/retry tests still hold.
2. Build the iPhone chooser, drawer and hold interaction around it, including loading, known refusal and unknown-result recovery states before adding celebration effects.
3. Integrate actual asset catalogs, typography and motion. Implement the static accessibility state separately from animated reward light.
4. Add the Watch destination and durable, scope-checked relay through that same coordinator. Prove duplicate delivery and lost-reply recovery before enabling Watch spending.
5. Validate the player-visible flow against native captures and the acceptance table. Refresh this handoff if the agreed assumptions or endpoint shape change.

For the implementation task, claim the appropriate roadmap node before code changes, use an isolated worktree on the verified 2 TB SSD and follow the repository's claim/release/publication rules. Build outputs and caches belong in explicit external paths. iOS recovery tests support `IRONROAD_LAMP_RECOVERY_TEST_ROOT`; set it externally rather than allowing their default temporary fixture location. Follow the installed repository verification workflow, including `tools/art/validate_art.py`, without introducing a full test suite into every commit hook.

Import selected art and its provenance into the implementation PR, add a player-facing release note in `Apps/Shared/releases.json` when the feature becomes visible, and include validation evidence. A source build, merged PR, installed app and accepted physical interaction are separate milestones. This document and the current renders make none of those release claims.
