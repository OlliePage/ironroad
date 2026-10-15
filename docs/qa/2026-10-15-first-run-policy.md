# First-run policy extraction

This slice preserves the reusable launch/connection/permission policies from historical PR #283 while the rejected welcome presentation and artwork remain deferred. It imports no welcome screen, copy plates, accessibility code or launch activation. Already-connected upgrades are left uninterrupted, an unconnected skip goes to Ready, decided alerts are skipped, and a read-only connection offers only the locally supported sleep source.

The reusable Health helper unions the selected clients into one request. Empty selections and unavailable Health make no request; errors propagate without retrying or enabling a source. The existing workout client now exposes its unchanged conditional read-type set for the union, including heart-rate, age and cycling-power rules. The helper is not wired into the app launch.

Policy regression tests observed missing-type RED, then12 tests in2 suites passed. The native permission test observed missing-authorizer RED; the implementation and four unit tests now compile in the combined phone/Watch test build. All four isolated native unit tests passed with zero failures or skips after current-main integration. The unit host uses --ironroad-ui-smoke and an injected authorization callback, so it cannot open a real Health permission sheet. Exact source hashes and boundaries are in `2026-10-15-first-run-policy-source.json`; raw build/test logs remain in external node Scratch. No physical device or real permission sheet has been used.

The complete first-run UI, approved artwork integration, fresh-install presentation and physical Health/notifications/Keychain acceptance remain with the parent goal. No player-visible behaviour changes in this extraction, so no release note is added.

The tested native code is `12d953be`; subsequent changes only checkpoint metadata. Raw result `ironroad-first-run-20261015T122401Z.xcresult` and per-file SHA-256 records are preserved externally after copy verification and removal of the owned internal staging. The simulator was verified Shutdown and returned to the Visitors owner. Independent final review is pending.
