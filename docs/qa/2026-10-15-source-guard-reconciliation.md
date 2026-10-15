# Setup source-guard reconciliation, 15 October 2026

The merged setup removed the iOS pointer and caps, but left two stale allowlist rows (three obsolete hits). The strict scan rejects those rows. This change removes them, removes the redundant Skills-widget cap (its fonts already use fixed sizes) and its row, and uses the existing fixed house chevron for the Developer disclosure. Rotation keeps closed/down and open/up.

Three legacy fixed-size guards remain in Watch root, Watch notification long look and iOS notification extension. Their descendants still use semantic fonts; deleting those caps alone would enable larger-text layouts and conflict with the owner's fixed-layout requirement. Independent review rejected that broader deletion. Remaining semantic/default fonts must migrate to explicit fixed equivalents before those three guards/rows can be removed; full policy compliance is not claimed here. This follow-up remains with the unfinished audit goal.

The scanner, identifier exemption, matcher and stale-entry regression tests remain strict. No VoiceOver pointer, dynamic layout variant or removed feature is restored. Default widget fonts are unchanged. This is source/guard maintenance; no release or physical-device qualification is claimed.

## Verification

The integrated host gate `scripts/test.sh --build-system native --jobs 2` passed: 4,052 tests in 472 suites, including the strict no-accessibility, player-typography, release-note and scanner-regression checks. Raw output and the exit receipt remain in external node scratch `qa-accessibility-exception-removal/host-full.log` and `host-result.json`. Swift frontend parsing of both changed app files passed, and `tools/art/validate_art.py` passed. The reused chevron expression also compiled in PR #331's native generic app/test build; no widget layout change is claimed from device observation. The final comment correction changes no executable code. Independent narrowed-diff review found no runtime blocker after preserving the three legacy caps.

The initial isolated scanner-harness attempts did not compile (`Testing` module unavailable at the attempted standalone framework path); they are not counted as tests. The full package gate above is the successful verification.
