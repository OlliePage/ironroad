# Reward candidate preservation, 15 October 2026

PR #153 held the September potion and fragment candidates. The five selected pictures already reached master: Iron Frame C, Ash Icon A and Moor Palette A in `66dfa9b0` (AD-040), Preservation A and Bonus XP C in `769d1fd5` (current adoption AD-041). This change preserves the useful alternatives and their exact prompts while keeping those decisions settled.

[Fragments](../../../design/concepts/items/2026-09-24-reward-fragments-v1/README.md) and [potions](../../../design/concepts/items/2026-09-24-reward-potions-v2/README.md) retain 41 original files from `e32669fe` (30,031,551 bytes). The [provenance receipt](provenance.json) records each original hash and all five exact selected-candidate/master hash matches. Original manifests, pixels, prompts and receipts remain unchanged. Current-status banners and READMEs identify historical selection requests; original README text is retained alongside them.

The original approved-potion pack and old HANDOVER/decision-log edits are not imported. Master carries the current approved pack and runtime exports. Retired inspiration boards remain retired. The source branch/commit for #153 is retained, including material outside this reward-candidate scope. Closing the duplicate PR does not delete its history or approve its remaining concepts.

No code, catalogue, app imageset, approved reference or item behaviour changes. This preserves source lineage; it does not supply new native/device proof. Existing production adoption evidence remains authoritative.

Validation: all 15 image/prompt pairs match their original manifests, all five selected masters match their candidates, 39 unchanged/original-readme file hashes match the source commit, and all 169 local gallery links resolve. The two HTML pages differ only by their current-status banner. The repository art validator and whitespace check pass. No executable source changed, so native tests were not repeated for this preservation change.

## PDF metadata follow-up

The original comparison PDF is ASCII-encoded, so Git initially treated its cross-reference records as text and reported their required trailing spaces during a downstream staged merge. The earlier unstaged whitespace check did not cover that newly added file. The source-preservation follow-up declares `*.pdf binary` in `.gitattributes`, verifies the staged diff and keeps the PDF bytes unchanged (`529de13adc3d149363c806e2be5d62edde19b0c39185d653a9b43962b02d5056`). Removing those spaces would damage byte offsets and original-source provenance. This is file classification, with no PDF rewrite or runtime change.
