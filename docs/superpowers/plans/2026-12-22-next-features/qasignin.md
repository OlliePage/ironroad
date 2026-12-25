# Lane `qasignin`: the test server can be signed in to (sign-in step 8)

Node: `pl-auth`. No migration. Design, adopted today and binding: `docs/superpowers/specs/2026-12-22-sign-in-design.md`. Where the design and this brief differ, the design wins; where the source has moved since the design was written, follow the source and report it. Read section 11 ("The test server") and step 8, and `docs/operations/dev-server.md`.

A stand-in for Apple in `IronroadQA` that signs notes only for made-up people whose identifier begins `test.`, with a key made at start-up and never saved, behind the webhook secret like the other `/dev` routes, and Apple's real keys accepted beside it. The account commands offered from the test program too, from one shared library. An HTTP client for Apple's one address. The real clock for a note's expiry even when the test clock has moved. Then the two-player run the design describes: Health activities, Energy, items and queued notifications for two made-up players, proving that nothing crosses.
It must be impossible for the stand-in, its key or its route to be part of the production program: add a test that fails if it ever is.
