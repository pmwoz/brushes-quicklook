# Finder thumbnail

Finder icon view and column view show a brush file as a white card. The card holds its
first brush tips and a format badge: blue `ABR` for Photoshop, orange
`BRUSH` or `BRUSHSET` for Procreate, and purple `KPP`, `MYB`, `BUNDLE`, `GBR`
or `GIH` for Krita. Small icons swap the badge for a coloured strip. A Krita
preset with no drawable tip shows its own picture. Other files with no drawable
tip, and files too large or too slow to load, show a brush glyph. Unreadable
files show a warning glyph.

## Sub-features

- `thumb-grid` shows a 2×2 grid of the first four drawable tips at 64 pt and up.
- `thumb-single` shows one tip when the file has one to three drawable tips, or at any size below 64 pt.
- `thumb-badge` shows the format pill at 64 pt and up. The pill is at least 13 pt tall, so its text is at least 7 pt, and it stays 4 pt from the card's sides.
- `thumb-small-tip` keeps small tips crisp by never scaling past 2 pt per source pixel, as the preview does.
- `thumb-strip` replaces the pill with a coloured strip along the bottom edge below 64 pt.
- `thumb-preset` shows a one-brush Krita file's preset picture, with rounded corners, when it has no drawable tip. A tip always comes first.
- `thumb-no-tips` shows a brush glyph for a file that parses with no drawable tip, a file above 512 MB, or a file that loads no brush within 5 s.
- `thumb-unreadable` shows a warning glyph for a file that cannot be read or parsed.

## How to get to it (user POV)

- Open a folder of brush files in Finder, icon view, and change the icon size.
- Column view and the Get Info window show the same thumbnail.

## Driving it with bql

Preconditions:

- Baseline preconditions from the index.

- **Single tip, badge.** Run `bql thumb $F/root_brush.brush $F/ordered_set.brushset $F/sampled_tip.abr --size 256 --size 64`.
  Each PNG shows one dark grey tip and the matching badge. `ordered_set` has two
  tips, so it still shows one. At 64 pt the `BRUSHSET` pill switches to a
  narrower font to keep its 4 pt margins.
- **Strip.** Run `bql thumb $F/ordered_set.brushset --size 48`. The 48×48 PNG shows
  the tip with an orange strip along the bottom and no text.
- **No tips.** Run `bql thumb $F/missing_shape.brush $F/wellformed_v6_min.abr $F/bad_shapes.brushset --size 256`.
  Each PNG shows a grey brush glyph above the badge. The 600 MB file from the
  Too large recipe in [error-states.md](./error-states.md) shows the same glyph.
- **Unreadable.** Run `bql thumb $F/v2_rle_overflow.abr $F/deep_metadata.brushset $F/unsupported_version.kpp $F/no_manifest.bundle --size 256`.
  Each PNG shows a grey warning triangle above the badge.
- **Zero-area tip skipped.** Run `bql thumb $F/zero_area_tip.abr`, which renders
  256 and 48 pt. Both PNGs show the drawable tip, not a glyph. The 48 pt one is
  the check. Below 64 pt the extension asks brushkit for one tip, so a zero-area
  tip in that slot would leave the glyph.
- **Krita.** Run `bql thumb $F/auto_v2.kpp $F/small_bundle.bundle $F/gray_gbr.gbr $F/short_hose.gih $F/pen.myb --size 256`.
  The first four PNGs show the purple badge. `auto_v2` shows a soft dot, and
  `small_bundle` and `gray_gbr` show a pixel or two. `short_hose` shows only
  the badge: its tips have the grey values 1 and 2 of 255, too faint to see.
  The same holds for `rgba_gbr`, whose one pixel has alpha 4. No `.gih`
  fixture has a visible tip. `pen.myb` shows the brush glyph above `MYB`,
  because a `.myb` read on its own has no picture.
- **Preset picture.** Run `bql thumb $F/no_tip.kpp $F/linked_v5.kpp --size 256`.
  Each seed's picture is one pixel, so each PNG shows a dot above the `KPP`
  badge, not a glyph. A real `.kpp` whose tip is missing shows Krita's picture
  of the preset with rounded corners.
- **Grid.** No corpus file has four drawable tips. Run
  `bql thumb "$BQL_REAL_FILES" --size 256` and pick a file with four or more
  drawable tips that load within 5 s. The PNG shows a 2×2 grid in file order.
- **Proof.** The PNGs under `thumb/<size>pt@1x/` in the evidence folder, opened and compared with the states above.

## Gotchas

- `--size` is in points. `--scale 2` doubles the pixels but keeps the layout.
  The 64 pt threshold is in points, so `--size 48 --scale 2` still gets a strip.
- Plain `qlmanage -t` without `-x` hangs. `bql thumb` always passes `-x`.
- Finder keeps its own thumbnail cache. A Finder window can show an old
  thumbnail after an install even when `bql thumb` shows the new one. Trust
  `bql thumb` for the extension's output.
- A generic document icon in the PNG means the extension was not used. Run `bql doctor`.
- A directory named `*.bundle` is a macOS bundle. It keeps the system's bundle
  icon, and `bql thumb` skips it because it is not a file. Only a zip file
  named `*.bundle` is a Krita bundle.
