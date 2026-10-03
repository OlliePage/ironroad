# Bundled fonts

Every font file in this folder has a section below with its `File:`, its
`Status:` and its `Licence:`. `BundledFontLicenceTests`
(`Tests/IronroadCoreTests`) fails when a font file has no such section, so a
face cannot be added without its licence written down.

The app has one house face (audit 3 October 2026, R1): every player screen
sets its words in RuneScape UF through `IronroadStyle.gameFont` and the
named styles `IronroadStyle.font(_:)`.

## RuneScape UF

File: `runescape_uf.ttf`
Status: the house face, used by every player screen and by the widget and
notification extensions.
Licence: cleared by the owner (Ollie) for use in distributed builds on
3 October 2026 (audit finding F50). The terms the file carries are recorded
below unchanged.

`runescape_uf.ttf` is the RuneScape UF bitmap typeface listed by Nathan P on
<https://www.dafont.com/runescape-uf.font>. This unmodified file was downloaded
on 1 September 2026. SHA-256:
`4fd8115952dac02eb3b32a340e7c47c6388b1017669442ed80f9c4aae2dbf25c`.

### Licence history

The distribution metadata is inconsistent:

- DaFont labels the download “Public domain / GPL / OFL”.
- The font's embedded name table says “Copyright nayfan 2010” and “Creative
  Commons Attribution No Derivatives”, linking to
  <https://creativecommons.org/licenses/by-nd/3.0/>.
- Its OpenType embedding flag is Preview & Print (`0x0004`).

The downloaded archive contains no separate licence file. Until 3 October 2026
this note said the font was for the local prototype only and must not be
submitted in a build for public distribution. On that date the owner cleared
it for use in distributed builds. The file stays unmodified, as the
No Derivatives term requires.

## Pixelify Sans

File: `PixelifySans.ttf`
Status: retired on 3 October 2026. No code uses or registers it: the diary
celebration now uses the house face, because in Pixelify Sans 5 read as S and
0 as 8 (audit findings F37 and F38). The file is still listed in the
committed Xcode project, so it stays in the iPhone app bundle until the project
is next regenerated without it.
Licence: SIL Open Font License 1.1, which permits bundling in an app; the
licence text ships beside it as `PixelifySans-OFL.txt`.

`PixelifySans.ttf` is Pixelify Sans by the Pixelify Sans Project Authors
(<https://github.com/eifetx/Pixelify-Sans>), the variable font
`ofl/pixelifysans/PixelifySans[wght].ttf` from the Google Fonts repository
(<https://github.com/google/fonts>), downloaded unmodified on 28 September
2026. SHA-256:
`9ba86cd010a4de309d263ceff8e8044092c9db7efda869620cb9ff1c4389e8a5`.
