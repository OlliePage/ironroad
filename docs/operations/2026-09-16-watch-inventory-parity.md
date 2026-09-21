# Watch inventory shape and arrangement

The screenshot's coin cell used a separate 48-point frame while surrounding
cells grew to 64 points at larger text sizes. Currency, equipment and empty
slots now share one 48/64-point frame, background and border.

Drag an occupied Watch slot directly to move it, or drop onto another item to
swap. Dropping outside a slot cancels. Hold an item and choose **Move item** to
scroll before tapping a destination, including an occupied one. VoiceOver has
pickup, placement and cancellation actions. Tap equipment to inspect it; coins
remain in the bag. Refresh is an explicit button so it does not compete with
arrangement. Empty-slot swipes and the Digital Crown retain scrolling.

Both apps must be updated for two-way arrangement delivery. Each saves changes
locally and sends the latest layout using WatchConnectivity's application
context and immediate messages. Higher logical revisions win; simultaneous
same-revision edits favour iPhone. Messages from another account or connection
generation are rejected. Watch layouts are stored separately for each companion
generation. Older companion payloads still decode, but older iPhone software
cannot receive Watch moves.

The Watch preserves items outside its partial inventory read, including
phone-only bag entries, and shows a reserved item icon for them. Known equipped
items and a known zero wallet are hidden in the view without deleting their
canonical placement during a move. The phone adopts companion order directly;
failed equipment or skill reads cannot prune it. A persisted receipt-time
barrier also prevents older successful reads from pruning a newly received
layout; opening Inventory refreshes equipment and skills to establish newer facts. This changes presentation
order only, not equipment ownership, balances or rewards.

## Verification and qualification

- Shared Swift suite: **2,344 tests passed in 278 suites**. Includes ordering,
  legacy payloads, account/epoch envelope checks, move/swap persistence and
  preservation of hidden or unread items. The partial-read regression first
  failed because `includeMissing` did not exist, then passed.
- Watch application and native test bundle: build-for-testing succeeded against
  watchOS Simulator. Added native geometry checks for currency stages, equipment,
  empty slots and both sizes, plus replay, restart and epoch tests. These native
  tests have **not executed** in this run.
- iPhone source: direct Swift 6 typecheck against the iOS Simulator SDK passes.
  This is not a full iPhone Xcode build or a native test run.
- Full iPhone Xcode gate is blocked: Xcode reports that the iOS 26.5 destination
  component is not installed. Forcing a target build is not a substitute and
  fails with conflicting companion product destinations.
- Native Watch rendering and touch tests are blocked: `simctl --set` cannot
  create a device under the SSD; CoreSimulatorService reports EPERM creating
  its `data/Library/Caches`. There was no internal simulator fallback.
- Independent code review found and corrected gesture masking and failed-refresh
  pruning. Physical drag/scroll arbitration, VoiceOver, appearance at Ollie's
  text size and paired-device sync remain acceptance checks. No app was installed.

Two existing Swift 6 compilation failures were corrected to run these checks:
the public PauseRules default uses the same literal 28-day duration instead of a
private constant, and the asynchronous sleep reader awaits its MainActor-owned
preference. Neither changes progression rules or the preference value.

## Remaining native acceptance

Use paired updated builds and a fixture account: check equal slot borders at
large text, direct moves and occupied swaps, outside-drop cancellation, equipment
inspection, selected-item scrolling to the last row, VoiceOver placement,
restart persistence and offline/reconnect delivery. Confirm no item quantities or
equipment state changes. These checks have not been substituted by source tests.

## Storage receipt

Owner: Codex/watch-inventory-parity, 2026-09-16. SSD UUID
`74D12A56-7E2E-3D69-8DC7-16D8FA0AA851` was verified mounted and writable.
Initial free space: 807 GiB external, 36 GiB internal. Task storage budget:
8 GiB externally; measured task artifacts below remain under that budget.

All paths are under `/Volumes/2TB SSD_Storage/MacOffload/Development/`:

| Purpose | Path | Measured size |
| --- | --- | --- |
| Source and durable receipt | `Worktrees/ironroad/watch-inventory-parity` | 446 MiB |
| Shared build, dependencies and cache | `Cache/swift/watch-inventory-parity` | 3.1 GiB |
| Xcode outputs and failed isolated device set | `Cache/Xcode/watch-inventory-parity` | 697 MiB |
| Logs, direct typecheck modules and runner | `Scratch/ironroad/watch-inventory-parity` | 118 MiB |

Both disposable cache directories have supported Time Machine exclusions.
No production data or live agent state was copied. Swift provenance test fixtures
were tracked and removed by their tests. The simulator service deleted its
failed device. Rebuildable outputs are retained for the unresolved native checks;
review by 2026-09-30, with this branch's owner responsible for cleanup once those
checks are resolved. Keep this small receipt and result logs at least 90 days.
Internal free space later measured 30 GiB (external: 798 GiB). Existing internal DerivedData (1.6 GiB)
and SwiftPM cache (427 MiB) predate this run; default CoreSimulator remained
44 KiB. Concurrent work prevents attributing total disk movement to this task.
All task build destinations above were explicitly set externally.

The roadmap claim was published to master and its Pages mirror. The Claude
Artifact tool is unavailable in this session, so its separate mirror was not
updated. Build and test logs are in the scratch directory above.
