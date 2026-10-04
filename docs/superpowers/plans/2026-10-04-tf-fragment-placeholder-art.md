# Fragments get real artwork, not a cardboard box

Status: proposed, plan only. The picture itself needs a choice from Ollie before any code can ship; no implementation or device verification is claimed.
App: Iron Road, App Store Connect app 6817876444, bundle `uk.co.ollie.ironroad`; inspected source: `master` at `d6588b896` (4 October 2026).
Roadmap node: `it-fragment-art`.
Related: audit finding F31 in `docs/product/2026-10-03-app-audit-register.json` (same cause, still open); candidates saved on open draft PR #153; nothing on master fixes it.

## Symptom and intended behaviour

The tester says the image placeholder needs artwork. In the bag detail, "Moor Palette Fragment" is drawn as a flat bronze cardboard box. A fragment should show its own picture, in the approved equipment style, in the bag grid, the item detail and the Watch inventory.

## Evidence

Submission marker: `testflight:local-apple:6817876444:AOJ1FS-Tj3z1TzwhcfEjs0s`.
Evidence content hash: `1bfa48d20be2b2e1eb2f584d52be24166c59368fda9715acb1821e39632fa2bc` (SHA-256 of the canonical JSON of the submission's attributes and attachment hashes, as computed by the testflight-feedback collector).
Reported 1 October 2026, iPhone on iOS 27.0.1. Comment: "Poor image placeholder needs art work". The screenshot is the Bag item detail for Moor Palette Fragment (quantity 1) showing the bronze box. The raw report and screenshot stay in the owner's private evidence folder and are not committed.

## Investigation

- `Apps/Shared/ItemArtwork.swift:73-76`: when `ItemArtworkAsset.name(for:imageExists:)` finds no picture, `ItemArtwork` draws the SF Symbol `shippingbox.fill` in bronze. That is the box in the screenshot.
- `Sources/IronroadCore/ItemCatalog.swift:72-75`: `fragment(...)` gives every fragment `assetName: "Item_<id>"`, so the names it looks for are `Item_fragment_iron_frame`, `Item_fragment_ash_icons`, `Item_fragment_moor_palette` (ids at lines 153-155).
- `Apps/Shared/SkillAssets.xcassets/Items/` holds only the seven armoury `Item_*` sets and four lamp icon sets. No fragment picture exists, so all three fragments fall back. The audit register already records this as F31.
- The artwork exists only as candidates: nine 1254 px RGBA sources (three per fragment, with exact prompts, hashes and alpha manifest) under `design/concepts/items/2026-09-24-reward-fragments-v1/` on draft PR #153 (branch `codex/asset-inspiration`, not on master). `docs/product/2026-09-24-owner-answers.md:341` and that branch's `review-notes.md` state none is selected or approved, and that no image may be regenerated before a specific selection or revision direction.
- Scope note: every other catalogue item without a picture (the three draughts, cosmetics, and the other consumables) falls back the same way. This plan covers fragments, the reported item; the guard test below makes the wider gap visible.

## Why this is plan-only

The artwork is AI-generated and selection is Ollie's decision (AD-038 candidates unselected). Choosing for him, or generating new images, would break the recorded hold. Wiring code to pictures that do not exist would ship the same box.

## Change steps

1. Ollie selects one candidate per fragment (A, B or C for Iron Frame, Ash Icon, Moor Palette) or gives revision direction. Record the choice as a new decision-log row in `docs/art/decision-log.md` and `design/style/approved-visuals.json`.
2. Land PR #153's candidate folder on master (or cherry-pick only the three chosen sources plus their manifest entries) so the masters and prompts are preserved.
3. Export each chosen 1254 px master into `Apps/Shared/SkillAssets.xcassets/Items/Item_fragment_<id>.imageset/` with `Contents.json` and @1x/@2x/@3x PNGs, following the lamp icon sets. Keep transparency and check edges at slot size.
4. No Swift change is needed for the phone: `ItemArtworkAsset.name` already resolves `Item_fragment_*` through the catalogue. Check the Watch inventory (`Apps/watchOS/WatchEquipmentScreens.swift:326`, which names `shippingbox.fill` for items without art) and add the same asset name there.
5. Add a catalogue guard in `AppsTests/Shared`: for each `ItemKind.fragment` item, `ItemArtworkAsset.name(for:imageExists:)` with the real asset catalogue returns non-nil. It fails today. Extend the same test to the other kinds as their art lands, with an explicit allow-list of kinds still awaiting art so the gap cannot grow silently.
6. Add one line to `Apps/Shared/releases.json`: "Fragments now have their own artwork."

## Acceptance

- The new guard test fails on current master and passes after step 3.
- `./scripts/test.sh` passes, as do the iPhone and Watch builds.
- Simulator screenshots of the Bag detail for all three fragments and the inventory grid, attached to the pull request; none shows the bronze box.
- `python3 tools/art/validate_art.py` passes.

## Open questions

- Which candidate for each of the three fragments, or what revision direction? (Ollie's decision; the candidates are in the PR #153 gallery.)
- Should the remaining art-less items (draughts, cosmetics) be scheduled as the next art pass? Suggested: yes, one node per kind, once the guard test lists them.
