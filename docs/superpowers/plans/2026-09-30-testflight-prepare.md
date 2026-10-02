# Internal TestFlight preparation

Accepted scope: owner-only local archive/export preparation. No upload or release
in this task. Use Xcode account/automatic signing, no new credential/dependency.

1. Add stdlib tests for generic Release archive, internal-only local export,
   explicit immutable version stamps, six-bundle identity/version checks,
   production signatures/capabilities, secret/test rejection and SSD failures.
   Run and capture failures before adding implementation.
2. Add `scripts/prepare_testflight.py`: verify external volume/free capacity,
   fetch merged master, create isolated detached source, archive to external run,
   audit structure, export locally, inspect exported IPA, audit distribution
   entitlements and save phase/failure receipts. Keep direct updater unchanged.
3. Document one-line operator entrypoint, explicit build-number choice checked
   against ASC, signing/account prerequisites and separate Organizer upload of
   the same immutable archive with Internal Only and build-number management off.
4. Run new tests and existing updater suite, review independently, release roadmap
   to branch evidence and open PR. Actual archive, Apple acceptance, token routing
   and device data retention remain unverified until owner rollout.

Archive and distribution signing are distinct: automatic archive signing may
use development entitlements. Require production APS on the exported product,
where distribution re-signing has completed, and preserve intended Release plist
metadata throughout. Reject missing/mismatched identity or capability at either
stage. Never apply the local updater's device allowlist gate to distribution.
