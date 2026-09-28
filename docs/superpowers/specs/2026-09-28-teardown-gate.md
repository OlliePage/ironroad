# Teardown before a roadmap item counts as done

Build resources should be accounted for before a node is marked merged or live.
Per-node teardown remains an explicit action. Unattended deletion is disabled:
age and open-file checks do not establish ownership, acceptance, preservation
holds or failure retention.

## Per-node teardown

`claim.py <id> --teardown` operates on
`MacOffload/Development/Scratch/ironroad/<id>/` and
`MacOffload/Development/Worktrees/ironroad/<id>/` on the approved SSD.
It verifies the mounted UUID and writability, validates the node id, and refuses
symlinks in either path or its parents before using the resolved target.

Scratch candidates are directories named `DerivedData`, `dd`, `derived`,
`derived-data`, `.build`, `spm`, `spm-packages`, `SourcePackages`, `build` or `cache`,
up to depth three. A worktree permits only top-level `.build/` and `DerivedData/`
directories that Git confirms are ignored. These are declared regenerable output
locations; unique evidence must stay outside them. Logs, credentials, database
copies and evidence in other locations must be preserved.

Before touching worktree build output, a shared preflight checks the whole
checkout for process use, dirty/untracked contents, registration, locks, nested
worktrees, protected ignored paths and containment in fetched `origin/master`.
Any failed or untrusted check holds both worktree build output and the node's
external Scratch output; removal uses the same predicate. An absent worktree
still permits explicit node Scratch cleanup with the per-path process checks.
Build deletion checks process use before sizing and again immediately before
removal. A failed, partial, warning-bearing or implausibly small process snapshot
is untrusted and counts as in use. Any skipped or failed build deletion prevents
removal of the enclosing worktree.

Worktree removal also checks process use across the entire checkout, including
tracked source, and repeats the check immediately before removal. It refuses the
current checkout, dirty/untracked contents, nested worktrees and any ignored
entry other than the exact top-level ignored build directories above. Ignored
status uses NUL-delimited paths; `qa/cache/`, a file named `cache`, and symlinked
build directories do not qualify. HEAD must be contained in freshly fetched
`origin/master`. Removal uses `git worktree remove` without `--force`.

Successful or held teardown appends a dated evidence line and rebuilds the roadmap.
The merged/live release gate refuses remaining build output and a remaining
non-current worktree. `--keep-resources "reason"` records a nonempty exception,
only for merged/live. `--teardown` and `--release` cannot be combined.

## Report-only sweep

`teardown.py sweep --dry-run [--root PATH]` inventories build-output names older
than 48 hours under Scratch, to depth four. It verifies SSD identity, confines
the root to Scratch, excludes `fleet-qa`, and never traverses Worktrees.
Staleness considers both mtime and ctime. Open or unverified candidates are
reported separately. All other candidates are reported as held, with zero bytes
freed. It deletes nothing and writes no deletion receipt.

Calling `sweep` without `--dry-run` fails before scanning or writing. There is no
override for unattended deletion. An integrated existing owner/acceptance/hold/
retention proof contract is required before destructive sweeping can return;
this change does not introduce another global registry. Unresolved failures and
protected evidence must remain held regardless of age.

`install-schedule` remains a separate primary-checkout operator action. Its plist
runs `sweep --dry-run` daily at 04:30. No schedule is installed by tests, review,
merge or roadmap release. `uninstall-schedule` removes the installation.

## Verification and remaining scope

Regression tests use small disposable Git repositories and explicit SSD temp
paths. They reproduce process-check bypasses, symlink target removal, ignored
basename misclassification, nested worktree deletion, and absent sweep retention
proof. The full roadmap Python suite covers the claim/release integration.

This is a bounded command-time guard, not a lease system: another process can
start between the final check and filesystem removal. Callers must establish
ownership and quiesce their task before explicit teardown. General scratch
retention, automatic cleanup, production resources and simulator cleanup remain
outside this change. See `docs/operations/2026-09-28-teardown-review.md` for the
review and storage receipt.
