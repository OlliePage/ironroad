# Explicit notification Retry — 15 October 2026

PR #311 continuation, node `nt-push-registration-recovery` **active**.
The [original plan](../superpowers/plans/2026-10-04-push-registration-recovery.md)
remains open beyond this bounded coordinator slice. The later
[Settings integration verification](2026-10-15-push-registration-retry-ui-verification.json)
completes the reachable manual action described below; it supersedes the earlier
UI hold, while preserving the separate diagnostics and physical/APNs limits.

## Behaviour

An explicit Retry on iPhone or Watch asks the existing server time-zone probe
again, even when a healthy launch already settled the local registration.
A missing/disabled server row permits one re-registration using the current
Apple token. A healthy server reply does not register a duplicate. Each
explicit attempt has one recovery budget; repeated 404 replies cannot create
a registration loop. Ordinary foreground refreshes retain the existing
once-per-launch automatic probe/recovery bounds.

The pending explicit flag is consumed before awaiting the server call. A tap
while an older probe is held therefore remains pending for the next serialized
pass. Phone captures its existing connection identity and Watch its existing
generation; a held reply from a previous connection is discarded before it
can clear the current local registration or record the old probe as success.

No endpoint, database migration, status payload, notification permission prompt
or production query was added. The existing notification write route and
installation actor remain authoritative.

## Verification

Real coordinator/API-fake regressions were written before production edits.
Phone RED ran 23 tests and Watch RED ran 40 tests; only the four added functions
failed (13 expected issues per platform). These cover healthy/lost rows after
a healthy launch, bounded repeated 404s, Retry during an older held probe and
an old-account rejection held across a connection switch. Healthy/lost is a
parameterised case.

The corrected destination-driven generic build-for-testing passed. An initial
`-sdk iphonesimulator` override incorrectly selected that SDK for embedded
Watch targets and caused duplicate products; removing that invocation override
fixed the build setup. This setup error is separate from behavioural RED.

Phone GREEN passed all **23 tests** (24 parameterised executions); Watch GREEN
passed all **40 tests** (42 parameterised executions). Both native runs exited
0 on the dedicated iPhone 17 Pro/iOS 26.5 and Apple Watch Series 11/watchOS
26.5 simulators. The [verification receipt](2026-10-15-push-registration-retry-verification.json)
records exact source hashes, device identities and external result locations.
No complete-feedback, physical-device, APNs-delivery, TestFlight or deployment
qualification is claimed by a successful compile or a coordinator test.

## Remaining work

- **Settings integration completed later on 15 October:** Phone and Watch now
  offer Retry while locally registered and Apple delivery is permitted. They
  keep waiting/syncing/disabled/unavailable and denied/undecided states out of
  manual repair. The latest #334 setup source was merged normally first.
  Phone passed 24 native coordinator tests and three actual Settings UI tests;
  Watch passed 41 native tests and its actual Settings render shows Retry.
  The Watch simulator tap was not observed. The linked later receipt has exact
  source hashes, RED/GREEN results and committed captures.
- The original disable trigger is still unconfirmed. Disabled-reason storage,
  token-free registration status GET, environment/revision diagnosis and their
  migration rehearsal remain in the original plan.
- Physical iPhone/Watch registration readback and the next real workout's APNs
  delivery remain unobserved. The node stays active after this partial proof.

## Resources and evidence

External output, packages, stdout and xcresults are under
`/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/nt-push-registration-recovery`.
`PhoneDerived` and `packages` are Time Machine excluded. Builds use two jobs
and no shared checkout or global temporary-directory setting is changed.
The parent-controlled dedicated Watch/companion simulator pair from PR #326
is the only runtime target; no other task's simulator was used. Final result,
source hashes, measured output and internal simulator sizes are recorded in
the linked verification receipt. DerivedData measured 38 GiB and packages
757 MiB; internal dedicated simulator data measured 1.5 GiB Watch and 2.5 GiB
Phone. Internal free space was 93 GiB and external free space 979 GiB. Both
owned simulators were shut down after GREEN. The parent then removed the
run-owned devices through supported `simctl` and verified their exact paths
absent; external xcresults remain. Exact cleanup bytes/timestamps are in the
verification receipt and its linked run storage receipt. The
entire SSD and Worktrees parent already report Time Machine excluded, so
backup coverage remains a pre-existing hold. This task added no worktree
exclusion; only disposable build/package paths were explicitly excluded.
