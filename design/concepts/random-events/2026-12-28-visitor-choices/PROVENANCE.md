# Where these pictures came from

- **Tool:** Apple Image Playground on macOS 27, built in and free, style "Any Style",
  with no reference picture. No paid service was used.
- **Made:** 28 December 2026, and the Stoker on 29 December, on Ollie's Mac. The words given to it are in the
  `.prompt.txt` beside each picture.
- **Size:** copied from the app's window at 1024 × 1024 and trimmed to 980 × 980 to lose
  its rounded corners. The Roadwarden's paintings are 1024 × 1536 in layers; these are
  square, flat and single.
- **Two rewards were made without it.** `tools/art/visitor_keepsakes.py` cuts the scarf
  out of the llama's painting and draws the wreath, in files alone.
- **In the app:** all five visitors here and all four rewards, exported by
  `tools/art/visitor_art.py`. `exports.json` lists each
  file it wrote, with its hash. The ring and the sash had their plain backgrounds cut away.
- **Elsewhere:** the Stoker's Gauntlets are in `design/items/composed-v1/`.
- **Checked by eye:** `checks/bag.png` shows the five keepsakes on the bag's own tiles
  beside other items; `checks/frames.png` shows the paintings in every frame that uses them.

## What the files say of themselves

- **The first copies had no label.** They were copied from the app's window, so they never held whatever Apple writes
  into its own file. That original is still in Image Playground's own gallery and has not been compared. This was our
  way of taking them, not the cutting or the scaling.
- **What Apple says it adds** (support page 149520, 14 December 2026): a hidden watermark from macOS 27.2 and signed
  metadata from 27.3, besides ordinary press metadata, which it does not describe. This Mac ran 27.0. Whether these
  pictures hold a hidden mark cannot be seen from here, so nothing here says that they do or do not.
- **Nothing visible was cut off.** The 22 pixels trimmed from each edge held only painting and the window's round corners.
- **Now each file has our own label**, put in on 29 December 2026 without changing a pixel: IPTC's Digital Source Type
  (`trainedAlgorithmicMedia`, or `compositeSynthetic` for the scarf and the sheets, which are put together from pieces)
  and the credit "Made with Apple Image Playground". `tools/art/visitor_art.py` hands it on to the app's files and stops
  at a picture that has none. The wreath has no label, because our own script drew it.
- **Not checked:** whether the label is still there inside a built app. Xcode packs these files into one of its own, and
  that very likely keeps the picture and drops the words.
- **From now on** take a picture out with Share, as a file, keep that file as it came, and work from a copy.

## Apple's terms

Read on 29 December 2026 in this Mac's own licence for macOS 27 (EA2005, 11 July 2026), clause 6E. Apple claims no
ownership and sets no limit there on selling, forbids taking off labels that mark a picture as made by AI, and forbids
training another model with it. "Any Style" is one of Apple's own styles, so OpenAI's terms do not come into it.
What is settled and what is open is in `tools/content/rights.json`. **Open: selling the game.** That is Ollie's
question, for somebody who knows the law. This is our reading, not advice from a lawyer.
