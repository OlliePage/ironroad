# Ironroad art decision log

Every decision that changes what the player sees, or how art is made, gets a
row here at the moment it is taken (art pipeline contract §2.6). `origin` is
`USER` when Ollie decided it and `AI` when a session proposed it. An `AI`
row is `proposed` until Ollie accepts it, and no session may treat a
`proposed` row as a requirement. Statuses: `in build`, `proposed`,
`rejected`, `superseded by AD-nnn`, `anchor`. Ids are sequential and never
reused. `tools/art/validate_art.py` checks the table's shape (T-ART-03).

| Id | Date | Decision | Origin | Status | Evidence |
|---|---|---|---|---|---|
| AD-001 | 2026-09-02 | The map is a place, not a diagram: tilted three-quarter bird's eye over continuous terrain, painted pixel art, dark palette. The plates in `design/world/` are the world's style anchors. | USER | anchor | `design/world/README.md` |
| AD-002 | 2026-09-03 | The character contract is decide-once: 26-joint skeleton at registry rest positions, 17 regions, five keys, growth bands, canonical space. Art must fit it; it does not bend to art. | USER | in build | `docs/character/character-contract.md` |
| AD-003 | 2026-09-04 | D1 render path: the Python rasteriser (`ironroad_bake`), deterministic, not Blender, for the sprite bake. | AI | in build | `docs/superpowers/specs/2026-09-04-avatar-demo-path-design.md` |
| AD-004 | 2026-09-04 | D2 fidelity: journey view 64 px/m, equipment view 160 px/m, no finger or face rig. | AI | in build | same design doc |
| AD-005 | 2026-09-04 | D4 palette: linen #BFB88C, gambeson #9E9475, iron #8C8F94, strap and skin endpoints, aura gold #F2C94C. | AI | proposed | same design doc; to be replaced by the character anchor's palette |
| AD-006 | 2026-09-04 | D3 art source: none in the demo run; the procedural mannequin stands in for the body. | AI | rejected | Ollie, 2026-09-05: "you're happy with this, are you?" |
| AD-007 | 2026-09-05 | Re-sculpt the body inside the procedural generator (implicit-surface anatomy in `body.py`). | AI | superseded by AD-009 | uncommitted work in `tools/character/ironroad_character/body.py` |
| AD-008 | 2026-09-05 | Adopt the six-stage art pipeline: concept by image model with a human choosing, geometry as scripts, integration in a separate session, in-game camera as referee, blind scored critique with the rubric written first, and this log with USER/AI origins. | USER | in build | `docs/art/art-pipeline-contract.md`, `docs/research/2026-09-05-ai-art-workflows.md` |
| AD-009 | 2026-09-05 | Geometry is authored as Blender Python scripts driven through Blender MCP; concept images are generated with the Codex image skill to the target style. | USER | in build | contract §3.1, §3.2 |
| AD-010 | 2026-09-06 | Character style anchor: **C painterly**, chosen by Ollie from the concept candidates in `design/concepts/character/` (grill decision 11). | USER | accepted | `design/concepts/character/2026-09-05-style-c-painterly.png`; `docs/product/2026-09-06-grill-session-decisions.md` decision 11 |
| AD-011 | 2026-09-06 | Live RealityKit render on the phone from the same assets, under two treatments on one geometry: the open world's perspective follow-camera with hourly light and cloth, and the fight's orthographic, flat, heavily outlined card. The bake is kept for stills (grill decisions 13, 37). | USER | accepted | `docs/product/2026-09-06-grill-session-decisions.md` decisions 13, 37; `docs/character/character-contract.md` §13.24 |
| AD-012 | 2026-09-06 | Creatures are two hand-drawn frames each — idle and wound-up — over a rough 3D blockout matched to the fight camera's perspective, proportion and line weight, rather than full animation (grill decision 36). | USER | accepted | `docs/product/2026-09-06-grill-session-decisions.md` decision 36 |

| AD-013 | 2026-09-09 | Watch art must match the eleven supplied concepts in calibre; adopt the reviewed screen adaptations and preserve original references in a visual master, with real production assets and native-screen proof required for completion. | USER | in build | `docs/product/2026-09-09-watch-visual-contract.md`; `design/concepts/watch/watch-master.html` |

| AD-014 | 2026-09-09 | Watch review 02: replace parchment with dark gold icon-led level-ups; use a full-body equipment paper doll whose held mace matches the worn item; slim four-stat HP/Combat/Energy/Move island; 28-space inventory; Settings owns Hevy/Fly.io, iPhone sync and Dev/Prod notice. Supersedes conflicting revision 01 visuals. | USER | in build | `design/concepts/watch/2026-09-09-review-02/README.md`; `docs/product/2026-09-09-watch-visual-contract.md` |
| AD-015 | 2026-09-09 | Proposed Watch paper-doll illustration holding the existing Ironbound Barbell mace, plus a HUD heart, generated from Ollie's selected review references. Master uses the dark-field character edit; the checkerboard draft is lineage only. No production character source or native asset acceptance is implied. | AI | proposed | `design/concepts/watch/art/2026-09-09-paper-doll-mace.png`; `design/concepts/watch/art/2026-09-09-hit-points-heart.png`; exact prompts beside both |

| AD-016 | 2026-09-09 | Ollie approves the revision 02 Watch master and says “looks amazing. lets build it”. Reproduce its selected layout and illustration direction in native watchOS, with actual asset exports and simulator evidence. Native render acceptance is still judged on the delivered captures. | USER | in build | `design/concepts/watch/watch-master.html`; `design/reviews/2026-09-09-watch-native-master/` |
| AD-017 | 2026-09-09 | Proposed unarmed variant of the approved Watch paper doll: same character and clothing, held mace removed. The native resolver selects it only for a confirmed empty weapon state; unavailable reads never imply unequipped. | AI | proposed | `design/concepts/watch/art/2026-09-09-paper-doll-unarmed.png`; exact prompt beside the image |
| AD-018 | 2026-09-09 | Ollie accepts the current native Watch presentation as “good enough, lets continue” after reviewing the refreshed native captures. Continue integration with the 40 pt Recovery moon, 32 pt Move Points map and aligned resource cards. This accepts this increment's look; it does not claim training-driven body growth, physical Watch checks or a new numerical rubric score. | USER | in build | `design/reviews/2026-09-09-watch-native-master/acceptance.md`; `design/reviews/2026-09-09-watch-native-master/index.html` |

| AD-019 | 2026-09-10 | The hero carries Kinetics in a small waist coin bag, visible in close-up art and on the tunic avatar. Every outfit throughout the journey retains a recognisable waist pouch or integrated equivalent for coins stored, traded intact or burned. Accepted lore/art direction; existing assets are not yet updated. | USER | in build | `design/concepts/kinetics/README.md` — The hero carries the metal |

The companion art brief, `research/art/ironroad-art-brief.md`, and its three
prompts (the fight screen, the open world and the character) are the
concept-stage inputs behind AD-010 through AD-012.

| AD-020 | 2026-09-10 | Ollie accepts the text-free locked gate and slim connected iPhone frame for the upcoming release. Shared navigation rails join the artwork, with edges flush to both tab rows and plain safe areas; no heavy corner blocks or extended pillars. | USER | in build | `design/concepts/closed-gate/README.md`; `design/concepts/closed-gate/approved-shell.png` |

| AD-021 | 2026-09-10 | Implement the accepted Kinetics forge celebration: skill XP counts upward, stored effort pours into the anvil mould, hammer strikes forge glowing K coins and coins join the bank. Use the fixed 4,000 XP conversion and the same coin on phone and Watch. | USER | in build | `design/concepts/kinetics/runtime/README.md`; `design/reviews/2026-09-10-kinetics/review-notes.md` |
