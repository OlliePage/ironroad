# Ironroad on iPad: the drawings

**Direction settled by Ollie on 26 December 2026: an iPad is a complete Ironroad, alone or beside an iPhone.** Roadmap: `sh-ipad-native`. The design they belong to is
[2026-12-26-ipad-native-design.md](../../../docs/superpowers/specs/2026-12-26-ipad-native-design.md).

The main pages as they were built, photographed in the simulator with sample data on 27 December 2026:

![The main pages](main-pages.jpg)

The drawings they were built from, 119 pages with working links between them, are on a private canvas:
[Ironroad on iPad](https://claude.ai/artifact/YPBx41tFjRGRr81hDqJduX). This folder holds what they were drawn from, so one can be changed
and drawn again.

| File | What it is |
|---|---|
| `pages/` | One file per drawing: its words, figures and layout |
| `kit.css` | The shared look: lettering, colours, rail, page, cards, rows |
| `build.py` | Puts the rail, title and figures round a page, and warns about broken links or markup |
| `snap2.swift` | Draws the pages to pictures and checks for words that are cut off |
| `layout.json`, `publish.py` | Which page goes where on the canvas |
| `GateWide.jpg` | The gate with side walls built from its own stones, for a wide screen. The only new picture |

The other pictures are the app's own art, resized, so they are not copied here. `build.py` looks for them in
`canvas/project/img/`, named after the app's asset. `build.py` and `publish.py` read the pages from a folder called `frag/`: copy `pages/` there first.

- **The game's font only shows properly in WebKit**, so the canvas holds pictures of the pages, not live text.
- **Levels, XP, dates and names are samples.** They agree with each other, but not always with the real level table.
- **These are not the approved look for fights or characters.** `design/style/` stays the authority.
