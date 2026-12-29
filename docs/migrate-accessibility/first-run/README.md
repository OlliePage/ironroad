# first-run

VoiceOver work from draft PR #283 ("a first run without a dead end, and screens that tell the truth")
that was not carried onto master when its non-welcome parts were split out on 4 October 2026 (node
`sh-first-run-truth-core`). Stored in `FirstRunCoreSpokenText.swift.txt`. The welcome's own
accessibility stays on #283's branch.

| Piece | What it did for the player | Original (#283) | Left out in | Screen |
|---|---|---|---|---|
| Energy card summary | Spoke the balance, band, the next-workout forecast only when the server's policy makes one, and the latest Energy change. | `Apps/iOS/PhoneEnergyCard.swift`, commit 68633c9a | sh-first-run-truth-core | Home, Energy card |
| Energy detail balance | Spoke the balance and band, with the forecast when there is one. | `Apps/iOS/PhoneEnergyDetailScreen.swift`, commit 68633c9a | sh-first-run-truth-core | Energy detail |
| Connect prompt | Hid the padlock, made "NOT CONNECTED" a heading and kept the prompt one container. | `Apps/iOS/PhoneConnectPrompt.swift`, commit 0362ab2c | sh-first-run-truth-core | Every unconnected screen |
| Locked Map tab hint | Said "Locked. The road is not open yet." on the Map tab instead of two conflicting hints. | `Apps/iOS/PhoneRootScreen.swift` (`PhoneFrameNavigationBar`), commit 724e6a1f | sh-first-run-truth-core | Shell navigation |
