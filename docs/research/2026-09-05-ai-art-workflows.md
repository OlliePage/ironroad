# How people are making game art with Claude (research, 2026-09-05)

Ollie asked for this after the avatar demo path shipped with a mannequin body:
what do the people who are actually shipping AI-made game art do, and what
should Ironroad copy. Sources are linked at the end; the reddit thread itself
is blocked from fetching, so its content is Ollie's paste plus a third-party
write-up.

## The pattern that keeps recurring

Every working pipeline separates **look**, **geometry** and **integration**,
and lets a human sign off on look with their eyes.

1. **Look is decided by an image model with a human choosing.** The fishing
   game's author (r/ClaudeAI, "Week 3 of making my fishing game entirely with
   AI", u/RUSuper, 2026-08-18) generates concept art, structure mockups and
   UI backgrounds in ChatGPT / OpenAI Playground and iterates "until *you*
   say you love it"; "without a human eye AI will just make stuff not fit
   together". Mike Veerman's retro-sprite games do the same with Gemini
   Imagen / Veo. Nobody lets the code model decide the look.
2. **Geometry is written as code, not generated as a mesh.** The fishing
   game tried Hyper3D Rodin and abandoned it ("complicated meshes, lots of
   cleanup"), then ran a dedicated Blender session that writes models as
   scripts through Blender MCP: "the script is the source, so proportions
   stay editable and a family stays a family", and camera distance makes
   low-poly enough. World of Claudecraft, the browser MMO "vibe-coded with
   Claude", ships **no AI-generated images at all**: `scripts/assets/` holds
   procedural factories that export deterministic GLBs (props per region,
   foliage, battleground maps), icons are a layered painter, and the rest is
   CC0 kits (KayKit, Quaternius, Kenney) plus commissioned cosmetics.
3. **A separate session integrates**, and a dispatcher session hands work
   between sessions (placement, waterline, scale, wiring each their own).
4. **Screenshots from the in-game camera are the referee.** The fishing
   game's islands looked fine from above and were "flat sandy pancakes" in
   game; nothing counts until it is rendered from the real camera and looked
   at by a person.
5. **Criticism with scores, written before the change.** Twelve attributes
   scored out of ten, shipped at 8+, one critic reviewing `A.webp`/`B.webp`
   without knowing which is newer. "That's what stops 'I changed loads, so
   it must be better'."
6. **A decision log tagged USER or AI**, with a "still in build?" column, so
   a suggestion nobody accepted cannot resurface as a requirement. The
   author's submarine did exactly that.

For 2D sprites the published Claude Code skills converge on the same shape:
one **anchor image** for identity, **one strip per action** rather than a
whole sheet at once (`aldegad/sprite-gen`'s "component rows"), chroma-key
backgrounds with soft-alpha unmixing, a **backbone lattice** measured across
the whole animation so pixel blocks stay the same size frame to frame, a
resolution hierarchy (32 px locks silhouette, 64 adds detail, 128 adds
highlights; larger sizes may not change the silhouette), deterministic
cleanup scripts, motion audits, and a manifest of frame rectangles the engine
samples "so it never guesses a grid". Cyclic locomotion from image models is
"experimental unless motion QA actually passes"; video models (Veo) with
frame extraction keep temporal consistency better than per-frame images.

## What this means for Ironroad

Ironroad already has the hard part these projects lack: a contract that fixes
the skeleton, keys, slots and clips, a deterministic bake to sprite atlases,
and the app reading them. What it lacks is exactly step 1 and a proper step 2.

- **Step 1, look.** Generate the character's concept art in the target
  style (the pixel-art map figure and the turnaround reference disagree with
  each other; the concept pass decides which world the character lives in).
  The machine has the Codex CLI logged in, so `$imagegen` (gpt-image-2 on the
  ChatGPT plan, no API key) is available through a Claude Code skill; the
  first images to make are a front/side/back turnaround sheet at the journey
  camera's 20° elevation, in the map's palette, for the base body and each
  garment.
- **Step 2, geometry as script.** Move the body and garments to Blender
  driven through blender-mcp, with the script as the source: the contract's
  26-joint armature at the registry positions, a lofted or sculpted body,
  vertex groups for the 17 regions, shape keys for the three keys and two
  corners, textures painted from the concept art, exported as the §11.3
  source `.glb`. The sculpted-body loader (P2) and the conformance suite are
  the acceptance test, unchanged. CC0 kits (Quaternius's Universal Base
  Characters have a humanoid rig and glTF) are a legitimate starting mesh if
  re-rigged to the registry skeleton in the same script.
- **Steps 4 to 6 are already half there**: the bake renders from the real
  journey and equipment cameras, the punch card records decisions, and the
  design doc marks D1–D4 as Fable's provisional calls. Add the blind A/B
  critic with a written rubric before the next look pass, and a USER/AI tag
  on every decision row.

## What the research says not to do

- Do not ask an image model for a whole sprite sheet; do not regenerate a
  character per frame.
- Do not accept generated meshes (Rodin, Meshy) without budgeting cleanup;
  Meshy's auto-rig will not put joints at the contract's positions.
- Do not judge geometry from the editor camera.
- Do not let the code model both propose and approve a look.

## Sources

- Fishing game thread (Ollie's paste) and the write-up: https://explainx.ai/blog/r-claudeai-fishing-game-godot-blender-mcp-week-3-august-2026
- World of Claudecraft: https://github.com/levy-street/world-of-claudecraft (README, `scripts/assets/`)
- Sprite pipelines: https://github.com/aldegad/sprite-gen, https://github.com/jay6697117/game-skills/blob/main/.claude/skills/game-character-sprites/SKILL.md, https://skillsllm.com/skill/ai-game-art-pipeline-skill
- Retro sprites with Imagen/Veo: https://mikeveerman.be/blog/github-2026-01-17-claude-after-dark/
- Blender MCP: https://github.com/ahujasid/blender-mcp, https://blendermcp.org/setup/claude
- Image generation without an API key: https://github.com/yazelin/codex-imagegen-skill, https://codex.danielvaughan.com/2026/04/27/codex-cli-image-generation-gpt-image-2-visual-development-workflows/
- 3D generators compared: https://www.meshy.ai/blog/best-ai-tools-for-3d-game-assets, https://www.meshy.ai/compare/meshy-vs-rodin
- CC0 rigged characters: https://quaternius.com/packs/universalbasecharacters.html, https://github.com/KayKit-Game-Assets/KayKit-Character-Pack-Adventures-1.0
