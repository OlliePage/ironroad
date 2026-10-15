# Connection setup — simulator proof, 15 October 2026

Four original, unedited PNG attachments from the passing focused UI tests on code commit `1e52c14b`. The manifest records source test, attachment, dimensions and SHA-256. Fixtures are isolated and contain fictional credentials; no server read is used.

- `connection-keyless.png`: status and setup code first, Developer settings closed.
- `connection-bundled.png`: the normal world choice saved the test-world connection without opening Developer settings.
- `replacement-confirmation.png`: the previous connection stays saved while replacement awaits consent; the UI test scrolls to Cancel, cancels, and later confirms.
- `developer-key-field.png`: the plain, privacy-sensitive key field has keyboard focus without a strong-password prompt. The existing shell keyboard compression remains work for `sh-shell-floating-bar`; this capture does not prove F10 fixed.

These are Debug simulator checks, not TestFlight or physical-device acceptance. They do not close the full PC9 audit or supply its twenty-result inbox capture. See `docs/qa/2026-10-15-connection-setup-paste-status.md`.
