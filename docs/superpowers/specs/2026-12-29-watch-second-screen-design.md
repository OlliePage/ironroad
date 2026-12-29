# The Watch as a second screen in a row or a ride

29 December 2026. Node `sh-train-watch-second-screen`.

**Why.** Ollie rowed with the race on the iPhone. The Watch opened by itself and showed a heart rate and nothing else: "I feel like it was
half-baked". It should be "additive but complementary, to be a second screen". That page is what `WatchBesideLift` draws when no message has
come from the iPhone, so the race never arrived; the river that was built (`WatchRow`) was never seen. It also repeated the iPhone.

**Decided by Ollie.** Of two drawings, "Let's do B as I like how it's the full canvas". Of wrist down: "that looks quite basic. I think we can make
it prettier even if it is more subdued". It was redrawn as the same river at night and sent before it was built.

**The page.** The river, or the road of a ride, fills the screen. Over it: the heart and its zone, then whoever is raced and the gap. The line round
the edge is how much of the row is done. Distance and pace stay on the iPhone; the page of figures is still a turn of the crown away.

- Past the ghost, or passed by it: the gap and the words fill the sky for three seconds, green or amber, with the tap there was already.
- A level reached: its skill, its number and the fireworks, for as long as they last.
- Nothing heard from the iPhone yet: the river, rowing, with "Finding your race". Never a bare heart rate.
- Paused, and the iPhone lost: the same river, darker, with the word for it.
- Wrist down: night. Everything is in the same place, still and dim, under a moon. The heart and the gap show only while watchOS draws every
  second. When it draws once a minute they would be old, so the minutes and the distance stand there.

**The link, three ways considered.** Mend only Apple's shared workout session: its fault cannot be seen without a real pair, and Apple's pages do not
say that it may stand beside the iPhone's own session. Replace it with WatchConnectivity: that loses what works for a lift. **Chosen: keep it, and
add WatchConnectivity behind it.** A Watch that has heard nothing for 3 seconds, or nothing of a race for 8, asks that way, and both sides then use it.

**Not in this.** Wrist down for a lift or a run. The ghost of an iPad's row: its messages have no race in them, so its river has no ghost yet.

**Not known until tried.** Why Apple's session carried nothing on 29 December, and that the second way does on a real iPhone and Watch.

## Next: an iPad and a Watch with no iPhone

Ollie, 29 December 2026: "The iPhone shouldn't be the critical path here. It should be that I could go to the gym with my iPad and my Apple Watch
and it would work just in the same way."

**Today it does not.** `PadBesideLink` needs the player's iPhone within Bluetooth reach and its switch "Heart rate on your iPad", which is off
until it is turned on. With the iPhone at home the iPad has no heart rate and the Watch shows nothing.

**The way that is open.** Apple's shared workout session and WatchConnectivity both belong to the paired iPhone. Bluetooth does not: a Watch may look
for and join a device (`CBCentralManager`, watchOS 2), but may not advertise itself, and an iPad may advertise (`CBPeripheralManager`). So the iPad
is found and the Watch joins it, which is the other way round from the iPad and the iPhone now. The messages and their seal stay. The Watch needs
the player's key. The iPad then tells the race too, for the same page. No switch to find.

**The limit.** Nothing found lets an iPad open an app on a Watch. The player opens Ironroad on the Watch, and it joins by itself.
With the iPhone near, that can go on opening it.

**As built, 29 December 2026** (`PadBesideLinks`, `WatchPadWire`, `NearbyWatchKey`). The first page of a workout on the iPad makes the key, iCloud
Keychain takes it to the iPhone, and the iPhone hands it to the Watch with the rest of its connection. So the iPhone is needed once, at home, and
only a player with both an iPad and a Watch is ever asked for Bluetooth. The way through the iPhone stays, because it can open Ironroad on the
Watch. When a Watch has joined by itself the iPhone is refused. A Watch that has not joined an iPad is not called disconnected.

**Only real devices can prove it.** Simulators have no Bluetooth.

## Next: whether the Watch is there

Ollie, 29 December 2026, shown an icon in the corner of the race and one in the heart's place, wanted neither: "I don't like the watch to be always
there, taking up valuable space when the workout is happening." So:

- **Setting up:** a Watch by START says that yours is connected and will join in. With no Watch there is nothing.
- **Going:** nothing. "It just magically works".
- **Gone (flat, out of reach):** a pill for a few seconds, a Watch with a cross through it and "Apple Watch disconnected". Then it leaves too.

Before START the iPhone can know that a Watch is paired and has Ironroad, but not that it is charged or on a wrist. A Watch that never answers
after START therefore gets the same pill.
