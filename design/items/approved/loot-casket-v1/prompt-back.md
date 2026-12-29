Use the approved canonical loot-casket art to finish the reward-light integration.

Ollie approved the matching pair in the art chat and confirmed this is the canonical way loot should be presented. Keep the same wood grain, hanging brass buckle, ironwork, camera and body registration in every state. The open and lidless images share an identical body; the earlier lidless versions with a central rivet are superseded.

The complete package is here:
/Volumes/2TB_SSD_Storage/MacOffload/Archives/ironroad/art/2026-09-28-lit-casket/canonical-loot-casket-v1

Read README.md, APPROVAL.md and manifest.json first. Verify the hashes. Use these full-resolution, 1254 x 1254 transparent masters:
- masters/RoadwardenCasketOpenLit.png
- masters/RoadwardenCasketBaseLit.png

The exports folder contains 64, 96, 128, 192, 256, 384, 512, 768 and 1024 px derivatives for future uses. Every size preserves the full square canvas; do not trim transparent margins or resize the two states separately. Take each derivative from the masters, never from a smaller export. These are pixel dimensions, not point sizes or automatic @2x/@3x assignments.

Read the repository's current HANDOVER.md and AGENTS.md, work in an isolated SSD worktree, and claim the appropriate roadmap node before implementation. Record this owner approval in docs/art/decision-log.md using the next available decision ID, and add the selected masters, exact prompt/provenance files and checksums to the repository's approved asset records. Keep rejected and superseded candidates out of runtime assets. The SSD package records approval, but the repository decision log has not yet been updated by the art chat.

The supplied art brief says the reward-light effect already resolves RoadwardenCasketOpenLit and RoadwardenCasketBaseLit when present. Verify that against your current branch: those identifiers were not found under app/sources/iOS in the art chat's checkout, so do not assume the integration exists everywhere. Add the approved PNGs as matching image sets in app/sources/iOS/RoadwardenAssets.xcassets and connect the resolver if your branch still needs it.

Check the existing separate lid and closed-casket assets against this master. The old lidless sprite had a different silhouette and hardware, so the new base must not be assumed to align with the old animation. Use the approved master as authority for any required matching lid/closed-state work. No new closed-state or separate-lid artwork was delivered in this package.

Keep the opening full of white-gold light, with amber falloff, a soft alpha glow and light bouncing onto the lid's inner face. Preserve the darker lower exterior. Do not introduce coins, objects, a dark background rectangle or an empty-looking interior.

Run python3 tools/art/validate_art.py and the repository's relevant local checks, then verify the real opening animation, lid pivot, scale and glow compositing at phone and Watch sizes wherever used. Include Reduce Motion behaviour if the effect animates. Add the required player-facing release note, update the roadmap with actual evidence, and open a PR with screenshots. Visual approval is complete; integration, animation and device acceptance still need evidence. Do not merge or deploy as part of this handoff.
