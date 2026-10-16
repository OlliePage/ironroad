# QA and capture lifecycle

These are source adapters, not an installed-runtime or native-device qualification.
The common runtime must first be reviewed, installed and selected through its internal
verifier. Its C1 inventory must contain Ironroad and a validated lifecycle budget policy.
Capture entry points currently hold before allocation pending bounded optional export;
their prepared private-worker routes are not yet usable. The launcher accepts an assessment JSON containing `internal_additional` and
`external_additional` assessed/cushioned bytes; policy supplies project and evidence caps.
No environment variable, arbitrary Foundry checkout, SSD `PYTHONPATH`, or local budget
constant can replace those gates.

All eight public entry points route through `tools/qa/lifecycle_adapter.py`. It replaces its public PID
with an isolated, no-site Python process, resolves the internal verifier from the OS account
home, authenticates the release, and keeps allocation, execution and finalization within
`authenticated_imports`. Each owning `.teardown.json` records resources before creation.
There is no execution-wide lock or numerical runner limit; the common measured-capacity
reservation and resource leases decide admission.

The public APIs are `run_private(argv_factory, *, runtime, device_type, budget)` and
`run_borrowed(argv_factory, *, udid, mutation_scope, lease_seconds, budget)`. The callback
receives the actual verified UUID. Private capture workers independently authenticate
runtime imports and prove their PID/birth, live owner, exact run-root identity and private
device against that receipt before any effect. They receive the run's registered `tmp`,
`work` and `cache` directories. Raw capture output is disposable `work/capture`,
never a required-evidence tree. Caller app/artwork inputs remain
protected. Device selection and output flags from the old command line are replaced by
the assigned UUID and registered output. Capture destinations that reject SSD IO fail;
registered temporary internal staging is a future capability, not an implicit fallback.

| Entry | Current source route and remaining gate |
|---|---|
| Notification surfaces | Shared entry; direct create/delete removed. New per-run DerivedData/results argument mapping. Native Xcode producer policy still required before allocation. |
| Workout phone | Shared entry; new per-run DerivedData/results mapping. Native Xcode producer policy required; caller prebuilt DerivedData is never adopted or mutated by public entry. |
| Fight acceptance | Shared shell entry; no first-booted selection or swallowed exit. Held before allocation until native build product/tree policy is qualified. |
| Watch master | Private device, explicit read-only app input, signed app verification, bounded capture evidence. Optional-export source gate; installed C1/C3 and native C4 qualification pending. |
| Kinetic forge | Private device; explicit `--private-app` signed input; one assigned UUID per compact/regular run. Per-run disposable staging/raw/final captures; optional-export source gate. Optional-export source gate and the same installed/native gates. |
| Diary app/casket | Private device and explicit `--private-app`; staging under owning TMPDIR. Reference/browser/compose/overlay modes and Pillow comparisons are held for separate producer/interpreter enrollment. |
| Bonus weekend | Private device, explicit app input, per-run temporary images and bounded captures. Optional-export source gate and the same installed/native gates. |
| New-best candidate | Private device, explicit app/art input; injection stays within the owned device; bounded capture evidence. Optional-export source gate and the same installed/native gates. |

Each public launcher takes `--runtime`, `--device-type`, `--assessment`, followed by
its existing payload arguments. Kinetic/diary require `--private-app`; watch, bonus and
new-best retain `--app`. No source test here demonstrates simulator creation, app loading,
recording, external IO access, gestures, visuals, Watch pairing, or product acceptance.

Borrowed entry-point execution is refused before allocation: these native scripts install
apps, use keychain/container writes, pass fixture launch arguments, or use screenshot/video
helpers outside the core's qualified borrowed mutation grammar. A lease alone never grants
those effects. The low-level borrowed API permits only one exact `boot`, `shutdown`,
`launch` or `terminate` command through `manager.mutate_device`, which rechecks scope,
lease, callers and identity immediately before mutation. It never runs an opaque borrowed
script and never acquires deletion ownership.

The inspected scripts produce mutable DerivedData/test products and xcresult bundles.
No native artifact was generated or inspected here, so a required symlink layout is
not established. The generic ordinary-tree profile has not qualified this producer grammar. The notification,
workout and fight public routes therefore hold before execution. Their future build/test
producer must write exclusively to newly registered DerivedData, source-package, module
cache and result paths; it must not adopt caller prebuilt DerivedData. Native-result
extraction must first inspect the installed `xcresulttool` help. Full bundles, apps and
build trees are disposable; bounded useful summaries/errors are evidence.

The common finalizer preserves the first command exit or cancellation while recording
cleanup/evidence failures separately. A zero command exit plus a cleanup hold returns
failure. It stops owned process groups before exporting bounded evidence and deleting
owned disposable resources. Capture images, raw movies and staging remain disposable until a reviewed post-stop
optional-export path can retain a bounded completed selection. All capture entries hold
before allocation while that capability is missing; the existing core log prefix/metadata
is the only default bounded evidence path. Oversized optional
logs do not justify keeping an entire device/build tree. The core's bounded stdout capture
provides original-size/hash/omission metadata; the adapter does not truncate or relabel it.

## Generic ad hoc templates

`tools/qa/lifecycle_templates.py` produces argv for the common `run`, `device-run`,
`borrow-run` and additive `pytest-run` CLI. A trusted isolated caller passes that argv to
the internal verifier's `verified_command(release, argv)`, then executes the resulting
list without shell joining. The runtime itself authenticates its selection again.

For pytest, select the qualified payload venv explicitly and supply assessed `max_entries`,
`max_depth` and `scan_seconds`. Arguments after `--` are pytest arguments only. Do not
substitute `run -- pytest`, `make test`, or a script alias and claim the pytest producer
profile: generic command and native tree grammars remain separately qualified. Tests in
this PR inject a fake core explicitly; they neither install the verifier nor use an SSD
checkout as a production trust anchor.

## Inventory and hosted scope

The maintained native runner search also finds `scripts/test.sh` (Swift),
`scripts/rehearse-sqlite-migrations.sh` (Swift build), and
`scripts/linux-migration-gate.sh` (Linux/container build). They are not enrolled by this
capture-adapter PR; each requires its producer/storage/process capabilities and project
budget before runtime qualification. Generic Python tests use `pytest-run`, not raw
pytest guidance for production lifecycle coverage. The outer synthetic fixture harness is
separately owned and reconciled by its allocation receipt.

`.github/workflows/ci.yml` is manual-only and currently has macOS and Linux hosted jobs.
It uses `$RUNNER_TEMP` for Xcode products, hosted HOME caches, preinstalled borrowed
simulators, Docker and legacy cleanup. This is **unqualified hosted coverage**, not proof
of the local SSD contract. A hosted adapter needs explicit volume/platform admission,
process identity, borrowed-device mutation/caller checks and container ownership. Do not
silently bypass local SSD checks on a hosted runner or delete its preinstalled simulators.
No hosted run or configuration activation was performed by this change.

Roadmap node: `pl-run-lifecycle`. Source fixture evidence may move it to branch; merged,
live, device acceptance and installation remain separate. Claim preview publication is
pending because this session has no Artifact publisher and controller requested no push.

## Concrete B4/C4 follow-up

The notification/workout/fight checks in `entry()` are hardcoded source refusals;
there is no hidden opt-out flag. They are not cleared merely by installing C1/C3.
C4 must first observe a bounded real native producer run, including actual tree entry
types/count/depth and helper/clone behavior, using a reviewed owning fixture contract.
If its output fits the existing ordinary-tree policy, no new grammar is required.
If a required link is observed, record its exact emitted shape/target and qualify the
narrowest shared profile; do not infer it from the word “framework”.

The follow-up source change must replace those three refusals with explicit per-run
build/test argv, bind newly registered DerivedData/packages/cache/results to that producer,
keep the existing caller app/source inputs read-only, preserve the original failure and
export a bounded useful xcresult summary after writers stop. Notification/workout currently
have only destination argument mapping; their owned build-for-testing preparation is still
to be implemented. Fight currently has only the lifecycle shell gate; its former local
server/check/test behavior must be reinstated inside the admitted worker, with exact UUID,
registered paths and original test exit. Parent/controller owns this follow-up before
claiming the three native checks are both enforced and usable.

## Review round 1: cancellation and optional evidence boundary

The outer Python shim now uses `os.execv`, so PID-targeted cancellation reaches the owner.
Before `RunContext.begin`, `_admitted_run` installs scoped process-wide deferring handlers,
then masks SIGINT/SIGTERM on the main thread. Deferring handlers also cover process-directed
signals delivered to an existing unmasked thread. It enters the core context before restoring
the incoming mask, translates deferred/pending cancellation into the original signal result,
and finalizes any successfully returned context on every exit. Caller masks and handlers are
restored after cleanup. This admission bridge is main-thread only; it does not claim that the
shared CLI's separate handoff gap has been fixed.

Known command exceptions and signals are normalized inside the entered scope, before the
pinned core can cache a generic exception exit. First recorded failures and cleanup holds
survive repeated idempotent finish calls. Tests use exact pinned context/finalizer snippets
from Foundry `0c3cfa10363d64e19fee3497b89ab4a227db753b` inside an explicit fake authority
boundary, plus bounded real sleeping-process tests. They do not execute an installed release.

Diary payload validation now parses both separated and equals options before allocation,
with abbreviations disabled in both the adapter parser and underlying subparsers. Unsupported
Pillow comparisons are refused even with equals or shortened spellings.

The current core cannot select optional capture evidence after it has stopped all writers.
Registering the entire capture directory as required evidence is therefore removed. The
capture gate is a concrete source prerequisite, not a configurable bypass. Proposed shared
API for review (not implemented or assumed available):

`RunContext.register_optional_evidence(source_resource_id, relative_paths, *, completion_marker,
max_total_bytes, max_file_bytes, max_entries, max_hash_bytes, scan_seconds) -> declaration_id`.

It would register intent before the producer and accept only explicit relative paths beneath
an already-owned disposable resource, with limits capped by validated policy. Finalization
must first stop/verify writers and callers, validate the complete marker and exact source
identities, then preserve only the bounded completed selection. Oversize, incomplete or
unreadable optional files produce bounded omission diagnostics and remain disposable;
metadata must distinguish original size, retained bytes, full hash when actually computed,
and omitted/unhashed state. It must not execute arbitrary callbacks, adopt borrowed data,
copy entire trees, increase caps or reopen a terminal receipt. Exact current reproduction
holds remain the separate explicit owner/reason/resource/review-time mechanism.

Controller owns review/implementation of that shared primitive, followed by B4 selection and
completion-marker wiring and C4 cancellation/overflow qualification, before removing this
capture gate. Existing bounded LOG_PREFIX/LOG_COMPLETE metadata is left intact. Native
notification/workout/fight preparation and broader enrollment remain the earlier follow-up.
