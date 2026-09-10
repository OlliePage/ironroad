# Closed world and connected phone shell

Ollie accepted this concept on 10 September 2026 and requested implementation
for the upcoming release. The text-free locked gate covers the unfinished world.
The slim bronze frame joins the tabs to the art and stops flush with both tab
rows. Safe areas remain plain. No heavy corners, extended pillars or text plaque.

![Approved shell](approved-shell.png)

Production background: `Apps/iOS/WorldMapAssets.xcassets/WorldClosedGate.imageset/WorldClosedGate.png`.
Exported with built-in imagegen from the approved screen. Prompt: reproduce only
the central gate artwork, retaining the doors, masonry, banners, crest, braziers
and steps; remove all phone UI, navigation, text and outer rails; fill a portrait
image edge to edge. Generated output `exec-95b8a9ee-e73c-4378-8e78-d4ff350486c1.png`.

The gate has no visual message, unlock cost or action. VoiceOver describes its
unavailable-world state. The Map tab returns to the gate; all other panels retain
their existing navigation/state. The old map/fight surface remains available only
through explicit DEBUG world-preview arguments for development tests.

This change does not implement Kinetics minting or alter workout progression.
