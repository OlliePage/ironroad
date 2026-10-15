# Rounded v4 verification records

Source SHA: `8b7c7c081cb6b5da27d0b1b64c6f9f365fcfd02327ea06117a1df6bf8618808a`.
The [complete geometry receipt](../geometry-checks.json) records the independent
90-test run and its exact domains. `geometry-pytest.log` is the unmodified
captured output. Neither source selection nor these checks is user art approval.
Raw pytest logs retain their original trailing blank lines; they are not
whitespace-normalised after capture.

`qa-before-asset-diff-scope-correction.py` preserves the additional diagnostic
before its scope was corrected. [The rationale](asset-difference-scope-correction.md)
explains why runtime growth must compare against the current rest mesh, not a
different historical asset. Current absolute mesh health, actual growth and
collision rules were not relaxed; cross-version measurements remain in the
receipt. The snapshot is historical evidence, not the current test entrypoint.

`legacy-body-gates.log` and its JUnit XML record the separate original imported
body measurement subset: 56 passed, 13 central-loop skips and 30 explicit
deselections. `fast-source.log` and its JUnit XML record 493 passing fast
source/tool/gallery checks. These counts describe tests, not additive visual
or production acceptance coverage. See the muscle-growth report for exclusions
and remaining production, garment, motion and live-integration work.
