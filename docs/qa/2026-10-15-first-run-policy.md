# First-run policy extraction

This slice preserves the reusable launch/connection/permission policies from historical PR #283 while the rejected welcome presentation and artwork remain deferred. It imports no welcome screen, copy plates, accessibility code or launch activation. Already-connected upgrades are left uninterrupted, an unconnected skip goes to Ready, decided alerts are skipped, and a read-only connection offers only the locally supported sleep source.

The reusable Health helper unions the selected clients into one request. Empty selections and unavailable Health make no request; errors propagate without retrying or enabling a source. The existing workout client now exposes its unchanged conditional read-type set for the union, including heart-rate, age and cycling-power rules. The helper is not wired into the app launch.

Policy regression tests observed missing-type RED, then12 tests in2 suites passed. The native permission test observed missing-authorizer RED; the implementation and four unit tests now compile in the combined phone/Watch test build. Execution of those four isolated tests is pending. Exact source hashes and boundaries are in `2026-10-15-first-run-policy-source.json`; raw build/test logs remain in external node Scratch. No physical device or real permission sheet has been used.

The complete first-run UI, approved artwork integration, fresh-install presentation and physical Health/notifications/Keychain acceptance remain with the parent goal. No player-visible behaviour changes in this extraction, so no release note is added.
