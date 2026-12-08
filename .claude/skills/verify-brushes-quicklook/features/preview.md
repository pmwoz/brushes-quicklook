# Space-bar preview

Pressing space on a brush file in Finder opens a panel that lists every brush
in the file in file order. A file with one fully loaded brush shows one large
tip beside the format chip, its name and its size. Every other file, including
one with no brushes, shows a header with the format chip, a title and
sometimes a line below it, then a grid of tip cells with the brush name and
source size.

## Sub-features

- `preview-grid` shows an adaptive grid of cells that gains columns as the panel widens.
- `preview-header-named` uses the set name as the title when it differs from the file name without its extension, with the count below.
- `preview-header-count` uses the count as the title when the set has no name of its own or its name equals the file name. The line below appears only when a brush has no preview.
- `preview-format-chip` shows the format as a chip, `ABR`, `BRUSH`, `BRUSHSET`, `KPP`, `MYB`, `BUNDLE`, `GBR` or `GIH`, in the header and in the single-brush layout. The chip's tooltip is the format name.
- `preview-preset-picture` shows a Krita preset's own picture in the well, captioned `Preset thumbnail`, when the preset has no drawable tip. Such a cell does not count as without preview. Hovering the well shows why there is no tip.
- `preview-single` shows one large tip with the format chip, the name and the size for a one-brush file. The tip well is at most 380 pt and shrinks with the panel, and the tip and the text are centred as one group.
- `preview-set-line` adds `Set: <name>` below the size when a one-brush set has a name that differs from the brush name.
- `preview-size` shows `W × H px` when the source size is known and `Size unknown` otherwise. A preset picture shows `Preset thumbnail` instead.
- `preview-small-tip` keeps small tips crisp by never scaling past 2 pt per source pixel.
- `preview-order` keeps brushes in file order, not sorted by name.

## How to get to it (user POV)

- Select a brush file in Finder and press space.
- Right-click a brush file in Finder and choose Quick Look.

## Driving it with bql

Preconditions:

- Baseline preconditions from the index.
- For `bql finder`: Accessibility and Automation for Finder are granted, no Quick Look panel is open, and the user is not typing.

- **Named set, order.** Run `bql preview $F/ordered_set.brushset`. The PNG shows
  the `BRUSHSET` chip, the title `Ordered`, the line `2 brushes`, and the
  cells `B` then `A`, each `16 × 8 px`.
- **Count title.** Run `bql preview $F/no_metadata.brushset`. The PNG shows the
  `BRUSHSET` chip and the title `2 brushes`, with no line below.
- **Single brush.** Run `bql preview $F/root_brush.brush $F/sampled_tip.abr`. Each PNG
  shows one large tip well with the format chip, the name and `16 × 8 px` beside it.
- **Size unknown.** Run `bql preview $F/missing_shape.brush`. The single-brush
  layout shows the dashed well and `Size unknown` beside it.
- **Krita bundle.** Run `bql preview $F/small_bundle.bundle`. The PNG shows the
  `BUNDLE` chip, the title `Seed`, the line `3 brushes`, two tip cells `Linked`
  and `Auto`, and a `Pen` cell with the preset's one-pixel picture captioned
  `Preset thumbnail`.
- **Krita preset.** Run `bql preview $F/no_tip.kpp $F/auto_v2.kpp $F/short_hose.gih`.
  Each shows the single-brush layout. `no_tip` is the preset `Deform`, with its
  one-pixel picture in the well and `Preset thumbnail` beside it. `auto_v2`
  shows a soft round tip and `20 × 20 px`. `short_hose` shows `Hose` and
  `1 × 2 px`, but its tip is too faint to see.
- **Small tip.** Run `bql preview $F/small_tip.abr`. The `4 × 4 px` tip stays a
  small square in the large well. It is not stretched to fill it.
- **Finder path.** Run `bql finder $F/ordered_set.brushset`. The PNG is Finder's
  panel, with no `[DEBUG]` title, and has the same content as the qlmanage run.
- **Large sets.** Run `bql preview "$BQL_REAL_FILES" --settle 5` for real multi-brush files.
  The grid fills several columns and the count matches the file.
- **Proof.** The PNGs under `preview/` in the evidence folder, and
  `extension.binary` under `/Applications/BrushesQuickLook.app` for each result.

## Gotchas

- The qlmanage window title carries `[DEBUG]`. That comes from qlmanage, not the extension.
- The qlmanage window may open on a second display. Capture by window id still works.
- The capture is taken `--settle` seconds after the window appears. A PNG that
  shows a spinner above "Loading brushes…" means the settle time was too short, not that the preview failed.
- Finder's panel shows an "Open with" button for the default app for the file
  type on that Mac. BrushesQuickLook is an Alternate handler, so the button
  names another app when one claims the type. It is not part of the extension.
- `bql` cannot resize the panel, so `preview-grid` gaining columns is a manual
  check: resize Finder's panel on a real multi-brush file.
- No corpus file has a one-brush set with its own name, so `preview-set-line`
  has no fixture.
- The ABR fixtures `wellformed_v6_min`, `wellformed_v6_patt` and `patt_*` hold
  only patterns. They show the `ABR` chip, the title `0 brushes` and no cells.
