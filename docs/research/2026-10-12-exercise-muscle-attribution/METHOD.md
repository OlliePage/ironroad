# Method for the Ironroad exercise muscle-attribution audit

Owner requirement (Ollie, 12 Oct 2026): every exercise's split of XP across muscles must be evidence-based and cite where it came from.

## Skills and anatomy mapping
Lifting skills (use exactly these names): chest, back, shoulders, biceps, triceps, forearms, quads, hamstrings, glutes, calves, core.
- erector spinae, latissimus dorsi, trapezius, rhomboids, teres → back
- rectus abdominis, obliques, transverse abdominis → core
- all deltoid heads → shoulders; pectoralis major/minor → chest
- gluteus maximus/medius/minimus → glutes; biceps femoris, semitendinosus, semimembranosus → hamstrings
- brachioradialis, wrist flexors/extensors, grip → forearms; gastrocnemius, soleus → calves
- adductors, abductors other than glutes, neck muscles, hip flexors (iliopsoas) map to NO skill: name them in notes; they cannot receive XP.

## Shares
- main muscles: each receives 100% of a set's XP. Normally one or two. Up to three only when measured activations of the candidates are statistically indistinguishable (e.g. conventional deadlift: erector spinae 70-76, gluteus maximus 66, biceps femoris 60 %MVIC with SDs about 20-25 → back, glutes, hamstrings all main).
- supporting muscles: each receives 33%. Clearly active synergists (roughly ≥30-40% MVIC, documented growth, or an unavoidable anatomical role such as grip on hanging/pulling movements).
- leave out low-activation stabilisers; list them in notes.
- a skill appears at most once per row (never sum several back regions).

## Evidence, in order of preference
1. systematic reviews / meta-analyses; 2. peer-reviewed EMG (%MVIC) studies of that exercise; 3. hypertrophy/muscle-thickness training studies; 4. biomechanics textbooks or peer-reviewed biomechanics papers.
Each row has a `basis`:
- `direct`: a cited study measured this exercise (or an equipment variant of the same movement).
- `analogy`: no study of this exercise; the row borrows the evidence of the closest measured movement. Name that movement in the rationale and cite its study. Explain why the analogy holds (same joint actions, same loading).
- `anatomy`: no measurement anywhere close; the split follows the joint actions and prime movers from a cited anatomy/biomechanics source.
Confidence: high (direct, consistent studies), medium (direct but small/inconsistent, or strong analogy), low (weak analogy or anatomy only).

## Citation rules (learned from the first batch: several citations were wrong)
- Only cite what you actually opened (abstract or full text) in this session. Record authors, year, exact title, journal, and a canonical URL (https://doi.org/<doi> preferred, else PubMed/PMC). No proxy URLs, no "www.pubmed".
- Never write author lists from memory. Never cite a site's home page as a placeholder (no bare ExRx.net).
- Quote the numbers you rely on; if the source does not measure a muscle you assign, say so in `verification` rather than implying it did.
- A citation may be reused across rows when it covers them.

## Output (per batch)
`batch-NN.result.json`: array of objects
{"movementKey": "...", "templateIDs": ["..."], "title": "...", "main": [...], "supporting": [...], "basis": "direct|analogy|anatomy", "confidence": "high|medium|low", "citations": [{"authors": "...", "year": 2021, "title": "...", "source": "...", "url": "...", "verified": true}], "rationale": "one or two sentences", "notes": "stabilisers left out, unmapped muscles, disagreements", "verification": "what each cited source actually supports"}
plus `batch-NN.result.md` with one short section per movement and a summary table.
Movements whose every template is a timed/isometric hold are still included. If a template is not a strength exercise at all (e.g. stretching, mobility, a sport), set main and supporting to [] and explain in notes; it will score nothing.
