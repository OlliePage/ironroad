# Lane `pushsignin`: notifications follow the sign-in (sign-in step 12)

Node: `pl-auth`. No migration expected. Design, adopted today and binding: `docs/superpowers/specs/2026-12-22-sign-in-design.md`. Where the design and this brief differ, the design wins; where the source has moved since the design was written, follow the source and report it. Read section 3 ("Ended" and the paragraph after it), section 6's rows on push registrations, and step 12.

When a sign-in starts or ends, every notification registration of that player is switched off in the same transaction, with the reason `signed_out` (the reason column exists since v80). The newest registration of a device's token wins across all accounts, so one player's notices can never reach the next player's phone. A second account on the same phone can register even when the first once had a level-up alert: today that fails on a foreign key and leaves the first account's registration on. Prove that with the real store first.
With sign-in switched off, nothing changes for today's devices.
