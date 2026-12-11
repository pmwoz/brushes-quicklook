# Brushes Quick Look

Brush previews in Finder. A small macOS app that installs two Quick Look
extensions for Photoshop `.abr`, Procreate `.brush` and `.brushset`, and Krita
`.kpp`, `.myb`, `.bundle`, `.gbr` and `.gih` files: thumbnails in icon view and
a space-bar preview showing every brush tip in the file, without opening
Photoshop, Procreate or Krita.

Status: the space-bar preview shows the brush grid. Finder thumbnails show
brush tips with a format badge.

## What the thumbnail shows

A 2×2 grid of the first four available tips with a format badge, blue for
Photoshop, orange for Procreate and purple for Krita. Fewer than four tips or
icons smaller than 64 points on either side show a single tip. Below 64 points a colour strip
along the bottom edge replaces the badge. The badge text is never smaller than
7 points. Tips are decoded at the icon's pixel size, up to 1024 px, so a 512
point icon on a Retina display stays sharp. Small tips are not enlarged past 2
points per source pixel.
A Krita preset with no available tip shows its own picture instead.
Other files with no available tips show a brush glyph. Files above 512 MB, or files
with no tip loaded within 5 seconds, also show a brush glyph because the
thumbnail cannot tell whether they are damaged. Files that fail to load for any other reason show a warning glyph.

## What the preview shows

A grid of brush tip shapes that adds columns as the panel widens. A file with
a single brush shows one large tip instead, which shrinks with the panel.

- A header with the format chip and the set's own name, with the brush count
  below it. A set with no name of its own shows the brush count as the title.

- Name, tip bitmap and original raster dimensions when known. Computed tips
  and unreadable raster headers show an unknown size.
- Brushes in file order with a total count, including brushes that have no
  usable preview.
- A "No preview" cell that says why in plain words, never a silently skipped
  brush.
- A Krita preset with no drawable tip, such as a deform or MyPaint preset or
  one whose tip is missing from the file, shows the picture Krita stores for
  the preset, captioned "Preset thumbnail", instead of a "No preview" cell. The
  picture shows a stroke, not the tip.
- A file that takes longer than 10 seconds shows the brushes loaded by then.
  A line under the grid counts the brushes that were not loaded, and the
  header counts them as brushes without preview. A file with no brush loaded
  within 10 seconds shows an error.
- Small tips are not enlarged past 2 points per source pixel.

Not in scope: converting, editing or simulating strokes. This is a viewer.

## How it is built

- `App/` is the host application. macOS registers Quick Look extensions only
  from an app bundle, so the app carries them. Its setup window explains the
  one step, turning the extensions on, with a button that opens the Quick Look
  extensions in System Settings. The app also opens brush files through File >
  Open or a drop on that window and shows the same grid as the preview. It
  ranks below any app that claims these types and opens them on double-click
  only when no other app does.
- `Preview/` is the `QLPreviewingController` extension for the space-bar
  preview.
- `Viewer/` loads a brush file and draws the grid, the single-brush layout and
  the error view. The preview extension and the app both compile it.
- `Thumbnail/` is the `QLThumbnailProvider` extension for Finder icons.
- `ffi/` is a thin Rust crate with an `extern "C"` surface that exposes the
  parsing and tip rendering from the [`brushkit`](https://github.com/pmwoz/brushkit)
  crates to Swift. It builds as a universal static library that the app and
  the two extensions link.

Format parsing lives in `brushkit`. Parsing bugs go there.

Known limits inherited from the parser: some Photoshop tip kinds are not yet
supported and show as unavailable, and Procreate brushes without their own
`Shape.png` have no preview. A `.kpp` saved outside a bundle often links a tip
that only Krita ships, and Krita's SVG, Photoshop and text tips are not drawn.
Such presets show their own picture. A `.myb` read on its own has no picture,
so it gets a "No preview" cell and a brush glyph in Finder. The parser returns at most 256 MiB of tip bitmaps
for one preview. That fits at least 4,096 tips at the preview's maximum tip
size of 256 × 256 px, and more when tips are smaller. Once a tip does not fit,
that brush and every later brush whose tip needs decoding get a "No preview"
cell that reads "This file has too many brushes to preview them all." Large
tips take longer to decode, so a file whose tips are larger than about
2,048 px reaches the 10 second limit before this one.

## Building

Requires Xcode, `rustup` and `xcodegen`. `rustup` from rustup.rs or from
Homebrew both work. With Homebrew, add `$(brew --prefix rustup)/bin` to
`PATH` to run the `cargo` commands below. `rust-toolchain.toml` pins the Rust
version, the `clippy` component and both macOS targets. `rustup` installs them
on the first `cargo` run, so a local build and CI use the same Rust. A Rust
update is a change to that file.

```
xcodegen generate
xcodebuild -project BrushesQuickLook.xcodeproj -scheme BrushesQuickLook -configuration Debug -derivedDataPath build.noindex build
```

The app icon source is the 1024 px `icon_512x512@2x.png` in
`App/Assets.xcassets/AppIcon.appiconset`. The smaller sizes are `sips -z`
downscales of it.

After the Release build, CI checks the app with
`.claude/skills/verify-brushes-quicklook/bql check-build <app>`. CI runs the
same steps on GitHub's `macos-26` image.

Run `.claude/skills/verify-brushes-quicklook/bql install` to build and check
Release, replace `/Applications/BrushesQuickLook.app`, and register the app and
both extensions. It first unregisters every other copy of the app that
LaunchServices knows, including the one `xcodebuild` registers for its own
build product, so System Settings lists the app once. It asks the running app
to quit and fails if the app is still running 10 s later. Build products live
in `build.noindex`, which Spotlight skips, so an unregistered build is not
registered again by indexing. Registering the app ends its running extension
processes. Last, it runs the checks of `bql doctor` and fails on any problem,
for example a live extension process that still runs a binary other than the
installed one. `bql install --main` builds `origin/main` in a temporary
worktree and installs that instead.

Tests:

`ffi/tests/corpus` mirrors brushkit's fuzz seed corpus and is replayed by `cargo test`.
`scripts/check-corpus.sh` checks the mirror against the pinned brushkit tag.
`.claude/skills/verify-brushes-quicklook/bql` drives the installed extensions
the way a user does. `bql hostile` renders the thumbnail and the preview of
every corpus file, and of the files in `$BQL_REAL_FILES` when it is set, and
opens each one in the host app. It fails on a new crash report, a crash-report
wait that hits its 120 s cap, a file it could not exercise or too many preview
retries. `bql app` launches the installed app and checks its windows, File menu and title bar.
CI installs the Release build and runs `bql app` and the corpus sweep. The job summary shows the sweep's
verdict, its file, crash, unexercised and retry counts, and a capped wait.
`bql --help` lists the other commands.

```
cargo test --manifest-path ffi/Cargo.toml
xcodebuild -project BrushesQuickLook.xcodeproj -scheme BrushesPreviewTests -derivedDataPath build.noindex test
```

## Installing a release

There is no release yet. `docs/release.md` lists the steps to publish one. Until
then, build and install from source with `bql install`, described under
Building. If Finder still shows generic icons, enable the extensions under
System Settings > General > Login Items & Extensions > Quick Look. On macOS 14
they are under System Settings > Privacy & Security > Extensions > Quick Look.

## Decisions

- **Native Swift + Rust static library in the extension.** Confirmed by a
  throwaway spike (issue #1). A universal `staticlib` with an `extern "C"`
  surface links into a sandboxed, hardened-runtime `QLPreviewingController`
  extension and renders a 441-brush `.abr` in under 300 ms. Peak memory for
  that file was 577 MB because tips were decoded at full size; the preview
  crate decodes to the cell size instead.
- **The host app imports the UTTypes.** Without it, the brush extensions
  resolve to dynamic UTIs and Quick Look never routes them to the extension.
  The exact declarations are in issue #1 and, for the Krita formats, in
  `project.yml`. macOS also uses `.bundle` for bundle directories. The Krita
  type conforms to `public.data`, so a zip file named `.bundle` gets it and a
  directory keeps the system's bundle type and icon.
- **Errors show inside the preview.** A file that cannot be previewed shows an error
  view inside the preview with a plain message. For a damaged file the
  parser's text is under Details. No blank window, no crash.
- **Previews are limited to 512 MB and 10 seconds.** Files above the size
  ceiling are refused before parsing. The ceiling is checked on the opened file
  and on the bytes read, so a symlink or a file that grows cannot pass it.
  Reading into memory instead of mapping removes the SIGBUS path when a file
  shrinks while open. The parser checks the time before each brush and stops
  at the limit, so loading does not run on in the background. Work that runs
  more than a second past the limit, such as one very large tip or a slow
  disk, is abandoned and its result discarded.

## License

MIT. See `LICENSE`.

The app links Rust crates under their own licenses. `ThirdPartyLicenses.txt`
holds their license texts and ships in the app's `Contents/Resources`.
`scripts/bump-brushkit.sh` regenerates it. Any other change to `ffi/Cargo.lock`
needs a rerun of `scripts/third-party-licenses.py`, and CI fails until the file
matches.
