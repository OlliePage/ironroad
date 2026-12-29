# Bundled fonts

Every font file in this folder has a section below with its `File:`, its
`Status:` and its `Licence:`. `BundledFontLicenceTests`
(`game/tests/IronroadCoreTests`) fails when a font file has no such section, so a
face cannot be added without its licence written down.

The app has one house face (app audit, 3 October 2026, root R1): every player
screen sets its words in RuneScape UF through `IronroadStyle.gameFont` and the
named styles `IronroadStyle.font(_:size:)` and `.ironroadText(_:)`. The diary
celebration's second pixel family, Pixelify Sans, was removed with its licence
file on 4 October 2026, because in it 5 read as S and 0 as 8 (audit F37, F38).

## RuneScape UF

File: `runescape_uf.ttf`
Status: the house face, used by every player screen on iPhone and Watch and by
the widget and notification extensions.
Licence: cleared by the owner for public distribution (Ollie, 3–4 October
2026, audit finding F50). The terms the file itself carries are recorded below
unchanged.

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
submitted in a build for public distribution. On 3–4 October 2026 the owner
cleared it for public distribution.

### The credit

The embedded terms ask for the maker's name. Settings gives it in one line under the build number, on iPhone and
iPad: `SettingsCopy.fontCredit`. Keep it for as long as this file ships.

### The file is never modified

The embedded terms are No Derivatives, so the file stays byte-for-byte as
downloaded: no glyph edits, no subsetting, no renaming. Where a glyph reads
badly the app works around it in code instead. The thousands-separator comma
is the case in point: in this face it is a plain 2 × 4 pixel block on the
baseline, the same shape as a full stop drawn taller, so "16,435" read as
"16.435". `IronroadStyle.numberText` draws each grouping comma as a small
pixel comma with a tail instead (see `HouseComma` in `IronroadStyle.swift`).
