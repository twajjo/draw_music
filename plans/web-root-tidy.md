# Tidy the `draw_music_web` root

The root of `lib/draw_music_web` should hold only Phoenix's own files and
the auth code, as a generated Phoenix app does. Modules written for
DrawMusic go in folders by subject, the way `lib/draw_music` is organised
(`music/`, `engraving/`, `library/`): structs live beside the code that
uses them.

Decided 2026-11-25, by subject rather than types/helpers.

## Stays in the root

`endpoint.ex`, `router.ex`, `telemetry.ex`, `gettext.ex`, `user_auth.ex`,
and the plugs `health_check.ex` and `samples_static.ex`. Also the existing
folders `components/`, `controllers/` and `live/`.

## Moves

Each module is renamed to match its folder. Every PR is a move only: the
renames and their references, nothing else.

1. **`help/`**: `Shortcut` → `Help.Shortcut`, `Shortcuts` (and
   `shortcuts/`) → `Help.Shortcuts` (`Help.Shortcuts.Placing`, ...),
   `Credit` → `Help.Credit`.
2. **`score/`**: `ScoreSvg` → `Score.Svg`, `ScoreExport` → `Score.Export`,
   `ScorePiece` → `Score.Piece`, `PlaybackPayload` →
   `Score.PlaybackPayload`, `InstrumentSource` → `Score.InstrumentSource`.
3. **`editor_support/`, the palette and placing**: `Armed` →
   `EditorSupport.Armed`, `EditorPalette` → `EditorSupport.Arming`,
   `EditorPlacement` → `EditorSupport.Placing`, `PlacementTarget` →
   `EditorSupport.PlacementTarget`, `EditorGeometry` (and
   `editor_geometry/`) → `EditorSupport.Geometry`
   (`EditorSupport.Geometry.ArmedPayload`, ...).
4. **`editor_support/`, the rest**: `EditorCommands` →
   `EditorSupport.Commands`, `EditorSettings` → `EditorSupport.Settings`,
   `EditorSaving` → `EditorSupport.Saving`, `ContextMenu` →
   `EditorSupport.ContextMenu`, `TempoForm` → `EditorSupport.TempoForm`,
   `TempoTarget` → `EditorSupport.TempoTarget`, `ReadingAid` and
   `ReadingAids` → `EditorSupport.ReadingAid(s)`, `VersionLookup` →
   `EditorSupport.VersionLookup`.
5. **`import/`**: `ImportPanel` → `Import.Panel`.

(`EditorSupport`, not `Editor`: the editor's LiveComponents already use
`DrawMusicWeb.Editor.*` in `live/editor/`.)

The plans and memories that name a moved module are updated in the same
PR as the move.

## From now on

A new DrawMusic-specific web module goes into the folder for its subject
(a new subject gets a new folder), never in the root.

## Status

- **PR 1, `help/` (done, #86):** `Help.Shortcut`, `Help.Shortcuts` (and its
  three area modules) and `Help.Credit`; the shortcuts test moved to
  `test/draw_music_web/help/`. Test files follow their modules' folders.
- **PR 2, `score/` (done, #87):** `Score.Svg`, `Score.Export`,
  `Score.Piece`, `Score.PlaybackPayload`, `Score.InstrumentSource`; their
  tests moved to `test/draw_music_web/score/`. Files alias each moved
  module by its last name (`alias DrawMusicWeb.Score.Svg`), never the
  namespace: `Score` alone is the music score (`DrawMusic.Music.Score`)
  across the editor. `Score.Export`'s font path gained a `../`.
- **PR 3, `editor_support/`, the palette and placing (done, #88):**
  `EditorSupport.Armed`, `.Arming` (was `EditorPalette`), `.Placing` (was
  `EditorPlacement`), `.PlacementTarget`, `.Geometry` and
  `.Geometry.ArmedPayload` and the other payloads; their tests moved to
  `test/draw_music_web/editor_support/`. `Arming` and `Placing`, not
  `Palette` and `Placement`: leaf aliases would clash with the palette
  component (`Editor.Palette`, the `Palette.*` function components) and
  `DrawMusic.Music.Placement`.
- **PR 4, `editor_support/`, the rest (done, #89):** `EditorSupport.Commands`,
  `.Settings`, `.Saving`, `.ContextMenu`, `.TempoForm`, `.TempoTarget`,
  `.ReadingAid`, `.ReadingAids`, `.VersionLookup`, as planned; their tests
  moved to `test/draw_music_web/editor_support/`.
- **PR 5, `import/` (in review):** `Import.Panel` (the router's `on_mount`
  and the layout's attrs name it in full). The root now holds only
  Phoenix's files, the plugs and `user_auth.ex`.
