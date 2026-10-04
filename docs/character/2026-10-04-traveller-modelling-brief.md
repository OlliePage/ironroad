# Traveller: what we are building and why it is difficult

4 October 2026

We are building one believable, editable 3D protagonist for Iron Road. The character starts as a healthy, slender adult with level-one strength in every skill. As the player trains, the relevant muscles grow. Both the detailed 3D character and the pixel traveller must come from this same model.

The supplied reference images define the quality and character we are aiming for. The task is to turn that visual direction into a working character that could eventually be released to paying players.

The acceptance criteria are:

- **The right starting character:** a slender adult, approximately 1.8 m tall, bald, with a short dark beard, bare feet and a simple undyed linen wrap. The starting body must not look trained or muscular.
- **Convincing anatomy and likeness:** face, proportions and body structure should resemble the references from several angles. The shape must hold up without textures hiding weaknesses.
- **Independent muscle growth:** ten muscle skills, each with twenty stages across levels 1–99. Mixed training must combine correctly while preserving height, facial identity and hand shape. The developed reference guides anatomy; it is not an approved exact level-99 endpoint.
- **A coherent whole:** clothes must follow the changing body, and muscles must connect plausibly around shoulders, elbows, hips and knees. Growth must not create intersections or inflated, disconnected-looking forms.
- **One source for both finishes:** the detailed and pixel versions must depict the same character and progression.
- **A path to release:** editable source, appropriate asset rights and reproducible outputs, followed by qualified textures, animation, game export and device performance. A good still render alone is insufficient.

The difficulty is that a reference image supplies an appearance, not a complete 3D asset. It does not provide hidden surfaces, consistent geometry between views, materials that work under different lighting, or a skeleton for animation. Our generated references also differ in some proportions and muscle mass, so the written character requirements must resolve those conflicts.

Growth adds another layer. A change that looks good on its own can fail when combined with another muscle, move a hand into clothing, or distort a joint. Twenty stages across ten independent controls allow roughly ten trillion combinations. We need strong geometric rules and targeted checks of individual, mixed and extreme builds; we cannot visually inspect every combination.

Some of the difficulty has also come from our approach. We relied too heavily on custom procedural adjustments before establishing convincing anatomical forms. Those adjustments can enlarge a region without making it look like a real muscle. Texture projections then made the character appear more detailed than the underlying sculpt. Passing technical checks did not close that artistic gap.

The saved model has working independent growth and verified sample states, but remains below the reference quality. The latest refinement reuses native skin, makes local proportion corrections and compares developed anatomy from several views. Further improvement needs established character workflows: a convincing anatomical sculpt, coherent materials and detail transferred onto the growing mesh. Success requires both visual proximity and reliable deformation; neither can substitute for the other.

Supporting evidence: [current model review](../../design/reviews/2026-10-04-traveller-reference-study/README.md) and [researched workflows](../art/2026-10-04-agentic-character-workflow-research.md).
