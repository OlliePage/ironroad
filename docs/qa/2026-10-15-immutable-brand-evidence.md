# Immutable historical report classification

The branding preflight failed after PR #401 preserved an original XML test
report. The old compiler path inside that report belongs to historical evidence,
whose original bytes and failures must remain available. The failure was observed
on both celebration and skill-history integration checks before compilation.

The scanner classifies exactly one regular file by its full path and SHA-256:
`design/authoring/2026-09-09-rounded-muscles-v4/validation/legacy-body-gates.xml`,
`68e39e75cce9cb416623b25731ecc03a9e284ebb23d8d1b2f732f076c3834de5`.
The rounded-v4 preservation manifest independently records those source bytes.
Changed bytes and symlinks fail. Filenames remain checked; there is no directory
exception. Current copy and adjacent files retain the normal policy.

Verification on 15 October 2026: the two new tests first failed because the
classification API did not exist; all nine brand-gate tests then passed. Controls
cover exact path and bytes, adjacent-file rejection, checksum drift, symlinks,
current files, binary metadata and source exports. The full scanner checked
6,420 files successfully. `git diff --check` passed. No historical artifact was
rewritten, no app behavior changed and no native or physical-device test is
claimed. Full application tests resume on the affected feature branches.

Raw failure and pass logs are retained by the backlog controller under
`Development/Scratch/ironroad/pr-backlog-20261015/immutable-brand-*.log`
on the verified external SSD. This task creates no simulator or build output.
