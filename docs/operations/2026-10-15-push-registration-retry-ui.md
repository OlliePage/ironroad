# Reachable notification Retry — 15 October 2026

A healthy launch could leave the local installation marked Registered even after
the server lost its row. Both Settings screens hid Retry in that state. The
manual action is now visible when Apple permits alerts and registration is
registered or retryable; Watch also preserves its missing-configuration path.
Waiting, syncing, disabled, unavailable and denied/undecided states remain outside
manual repair. The existing coordinator recheck restores a missing row once per
explicit attempt, does not duplicate a healthy row, retains a later Retry during a
held probe, and rejects an old connection reply.

Implementation source is `c232e521020b9312c76ef04999c79059a270aa95`. PR334 setup
source `b77b184dd0ad94f57305d6e982ba80acf8707fe9` was merged normally before
verification. Current master `3ffc49f17f00651e16984d8a5436568cf3636403` was then
merged at `53a14c4b376e3e0f4b187b179ae28144f706a296`; every App file and the focused
coordinator/UI test files remained byte-identical. The post-merge generic
build-for-testing passed with arm64, two jobs and explicit SSD paths.

## Evidence

| Gate | Result |
|---|---|
| Phone native + actual Settings UI | 27/27 tests, 28 parameterised executions; no failures/skips |
| Watch native coordinator/state matrix | 41/41 tests, 43 parameterised executions; no failures/skips |
| Corrected Phone UI RED | Denied passes; both registered cases fail exactly at missing Retry |
| Watch render | Actual Settings shows Allowed, Registered and visible Retry registration |
| Integration | Normal merges, current app bytes preserved, generic compile passed |
| Local hygiene | Brand, release-log shape/notes, added-line accessibility and whitespace checks passed |

The initial Phone UI status query was corrected from standalone strings to the
actual combined LabeledContent labels. That first UI failure is kept as a harness
issue, separately from valid native and corrected UI RED. A first multiarch build
was interrupted after omitting arm64; the corrected destination-driven build is
the compile evidence. The full package gate is controller-owned after the UI
batch, rather than repeated for unchanged package behaviour here.

[Machine-readable receipt](2026-10-15-push-registration-retry-ui-verification.json)
records exact hashes, external raw results, device identities and storage.
[Phone healthy Retry](captures/2026-10-15-push-registration-retry/phone-healthy-retry.png),
[Phone missing-row repair](captures/2026-10-15-push-registration-retry/phone-restored-retry.png),
and [Watch registered Retry](captures/2026-10-15-push-registration-retry/watch-registered-retry.png)
are committed, inspected simulator captures from isolated fictional fixtures.

## Limits and resources

The Watch simulator tap was not observed: Device Hub returned stale-element
errors and did not expose the Watch Retry control for action. Its native action
tests, actual Button-to-coordinator source trace and render are complementary
proof; the capture is not a successful gesture claim. The separate Phone UI
tests did operate the real Settings button. Fixtures use memory registration,
fictitious credentials and fake transports/Apple interfaces; they do not qualify
Apple/APNs delivery. No production query, status endpoint, schema or disabled-
reason diagnosis was added. Physical iPhone/Watch, the next real workout's APNs
delivery, TestFlight and deployment remain separate acceptance work.

The task-owned 26.5 pair is shut down and retained for controller acceptance and
cleanup, with 2.61 GiB Phone and 1.42 GiB Watch data measured. The original foreign
Device Hub window/filter was preserved; only a new run-owned window was selected
and closed. CoreSimulator denied a direct external screenshot write, so its
201,486-byte Watch capture used supported temporary internal staging, verified by
hash after transfer to the SSD and removed. External build/package/results stay
under the existing node Scratch root. The controller owns roadmap publication,
node release, push checkpoint, independent review and merge.

## Final current-base checkpoint

The source-guard fix #397 was normally integrated at `28e31a10d8b24a0ac8ae70982067524fd973b093` from master `8cd391ef82a4223fbf6df55a429a164334d8cdea`. The only changed file in the earlier UI receipt's 16-source hash set is SettingsScreen's existing house-chevron substitution, outside the notification action. All other 15 source hashes and all three capture hashes were independently verified. The entire Watch app and focused Phone/Watch/UI test source remain byte-identical to the successful runtime checkpoint. No future Watch tap or physical delivery is inferred.

The final generic iOS Simulator arm64 build-for-testing passed on that integrated source (`post-policy-build.log`, exit receipt in external node scratch). Package sources/tests/manifests match master exactly; the integrated 4,052-test / 472-suite host gate for #397 therefore covers the inherited package and strict scans. The later spec scope and evidence updates change no executable code. The broad diagnosis/status/physical acceptance remains in the paused parent; only `nt-registration-retry-ui` is completed here.
