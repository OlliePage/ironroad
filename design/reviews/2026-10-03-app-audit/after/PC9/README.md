# Connection setup: simulator proof, 15 October 2026

Five unedited simulator PNGs. The manifest records each test, source, original attachment, dimensions and SHA-256. Fixtures contain fictional credentials and use no server read.

- `connection-keyless.png`: status and setup code first, Developer settings closed; original source `1e52c14b`.
- `connection-bundled.png`: normal Connect saves the test world without opening Developer settings; original source `1e52c14b`.
- `developer-key-field.png`: focused plain key field and keyboard without a strong-password prompt; original source `1e52c14b`. F10 shell keyboard compression remains separate work.
- `connection-twenty-waiting.png`: twenty historical outcomes wait behind the banner while Connection stays visible. Source `b77b184d`; all 80 native and 10 focused UI tests passed. The test then opens the inbox only by explicit bell tap.
- `replacement-confirmation.png`: both Replace and Cancel are visible, with the code input offscreen. Test-only capture change `91507689`; the affected replacement UI test passed again. App source is byte-identical to `b77b184d`.

The first replacement image showed a truncated fictional code and has been replaced under the capture runbook. Its original hash, source, result bundle and attachment remain recorded as superseded provenance in the manifest; the original external result bundle is preserved.

These are Debug simulator checks. Physical TestFlight, Keychain, Health and APNs acceptance, integrated same-commit audit captures, the canvas and final PC9/register closure remain separate required release/audit work. See `docs/qa/2026-10-15-connection-setup-paste-status.md`.
