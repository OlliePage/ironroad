# Unticked diary copy follow-up

User approved one restore hint and removal of the repeated requirement detail after simulator review of PR #332.

- Row now reads “Unticked · Swipe right to restore”. Strike, completion and restore logic is unchanged.
- Existing presentation regression failed on both old behaviours, then passed. All 14 focused copy/presentation tests pass.
- iOS build passed; live Device Hub inspection confirms the new text and absence of duplicate detail.
- Capture: `design/reviews/2026-10-03-app-audit/after/PC6/strength-diaries/unticked-copy.png`, SHA-256 in the adjacent manifest.
- Review simulator D19470F3-252D-4642-B6AB-724EB15BF5A0 is retained for the user. Scratch logs remain in `ui-strength-diary/unticked-{red,green,build}.log` under the task scratch root documented in the main receipt.

Code commit: `823103e1`. This follow-up is branch-qualified; merge waits for the user's conflict resolution and verification of the resulting head.
