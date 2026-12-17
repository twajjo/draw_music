# Parts and arrangements (Phase 9)

The design decided on 2026-10-23 is in `plans/draw-music-plan.md`
(Decisions: "Key and instrumentation set a version apart"; Architecture:
the arrangements table and `Part`). This plan re-checks it against the
code (2026-11-28), adds the answers to the open questions, and breaks it
into small PRs.

## What the design asks for (unchanged)

- A version is set apart by its key *and* its parts. A **part** is one
  instrument line: a name, a GM instrument and a staff layout. Most
  versions have one part; several are allowed (flute and piano).
- Parts are in score order, top to bottom. The arrangement's name ("for
  flute and piano") is built from the part names.
- Engraving: a brace joins one instrument's staves; a bracket and the
  system's left barline join the parts; barlines run through each part's
  staves and break between parts; part names at the start of each line.
- Library: Composition → Key → **Arrangement** → Version. An arrangement
  is unique per key by its instrumentation (instruments and staff layouts
  in order; part names left out). Versions are numbered per arrangement.
  A migration gives each existing version a one-part grand-staff
  arrangement from its instrument, keeping its number.
- Generation: a saved version's key and parts are fixed. Changing either
  saves only as a new version (under the matching arrangement, created if
  missing) or a new composition. Renaming a part, and every other change,
  saves in place.
- Playback: one instrument per part. MIDI: one track per part, both ways.

## Decided (2026-11-28)

- **Concert pitch only.** Every part is written as it sounds, in the
  piece's one key. Transposing instruments (B♭ clarinet, horn in F) are
  not written at their own pitch.
- **Staff layouts:** grand (braced treble and bass), treble, bass, treble
  8vb (guitar, tenor voice), alto clef (viola), tenor clef, and a
  **percussion** staff (unpitched, GM drum sounds). Percussion is its own
  milestone, last.
- **Part names:** the full name on the first line of music, a short name
  (Fl.) on later lines. Each part has both.
- **Playback per part:** mute and solo, volume, and "Hear as" per part,
  wanted, but after the parts themselves work (a later milestone); until
  then each part simply plays on its own instrument.

## Re-checked against the code (2026-11-28)

- **The grand staff is assumed widely:** `Note.staff`/`Rest.staff` are
  `:treble | :bass` in 24 server modules (editing, fillers, gaps,
  engraving, geometry, placing, MIDI) and 4 browser modules (staff
  positions, placing). A staff becomes **(part, staff)**; a one-part grand
  score must keep working at every step.
- **The version's instrument** (`versions.instrument`, the header's "For
  <instrument>", Score settings' instrument, the transport's "Set as
  version Instrument") becomes the parts' instruments; the header shows the
  arrangement's name.
- **Since the design:** drafts (a draft holds the session: parts go with
  the score), measure locks (by measure ids: unaffected), MIDI entry (the
  middle-C split is the grand staff's: with several parts, keys go to the
  part chosen in the MIDI menu, or the first keyboard part).
- **Web layout:** new web modules go under `editor_support/`, `score/`,
  `import/`.

## Milestones and PRs

Each PR keeps a one-part grand score working exactly as today.

**A. Library**
1. `composition_arrangements` (key, parts as embedded `Part`s, the
   instrumentation signature) and versions' `arrangement_id`; the data
   migration (one grand part per version from its instrument, numbers
   kept). Versions numbered per arrangement.
2. `save_in_arrangement/5` (replacing `save_in_key/4`), the delete rules,
   and the composition list grouped key → arrangement → versions.

**B. Domain**
3. `DrawMusic.Music.Part` (id, name, short name, instrument, layout) and
   `Score.parts` (one grand part by default); the staves a layout has.
4. `part_id` on notes and rests (the one part by default); a staff is
   `{part, staff}`; `Timeline`, `Fillers`, `Gaps`, `Spans` per staff.
5. `Editing` per staff: placing, moving between a part's own staves,
   insert/delete time, clipboard, range limits per layout.

**C. Engraving**
6. Systems stacked from the parts' staves; clefs for every layout
   (treble 8vb, alto, tenor); barlines broken between parts.
7. The bracket, braces per part, and part names (full, then short).
8. The SVG export with parts.

**D. Editor**
9. Geometry and the browser: staff positions per (part, staff); placing
   and dragging on the staff under the pointer.
10. The parts dialog: add, remove, reorder, rename, re-instrument; the
    generation rule in the save menu; the header's arrangement name.
11. MIDI entry into a chosen part (the MIDI menu).
    Then, its own project (asked 2026-12-11): real-time MIDI recording
    with a metronome (count-in, notes land where they fall in time).

**E. Playback and MIDI**
12. One instrument per part in the transport.
13. MIDI export: format 1, a track per part (program change, track name).
14. MIDI import: a track per part; two same-program tracks on treble and
    bass ranges merge into one grand part.

**F. Later in this phase**
15. Playback per part: mute and solo, volume, "Hear as" per part.
16. Percussion: the percussion staff, unpitched noteheads, GM drum map,
    placing and playback.
17. The cheat sheet and a user-guide topic.

## Questions for later PRs

- The full list of instruments offered for parts, and their default
  layouts and short names (likely from the GM list the transport already
  has).
- Whether moving notes between parts (not just between a part's own
  staves) is wanted, and how.

## Status

- **PR 1, arrangements (done, #107):** `DrawMusic.Music.Part` (an embedded
  schema: name, short name, instrument, layout; `grand/1`, `signature/1`)
  and `DrawMusic.Library.Arrangement` (key, parts, signature; unique per
  key by signature). Versions belong to an arrangement: the migration gives
  every existing version one from its key and instrument (a grand part
  named after the instrument), keeping numbers; new versions, and a saved
  instrument change, go into their instrument's arrangement. Numbering is
  still per key, and `save_in_key/4` unchanged, until PR 2.
- **Decided (2026-11-28): numbering per arrangement, with a slug in the
  address.** Numbers restart in each arrangement. An arrangement's `slug`
  is made from its parts' names when it is made (unique in its key, -2 on
  a clash) and never changes; the one-part grand piano arrangement has
  none and keeps the short address `/compositions/:id/:key/v/:number`;
  others are at `/compositions/:id/:key/:slug/v/:number`. A short address
  from before still finds a version whose number is the only one in its
  key. PR 2 is split: 2a (this) and 2b.
- **PR 2a, numbers and addresses (done, #108):** a migration adds the slug
  (backfilled from the part names) and makes numbers unique per
  arrangement; `get_version_by_number!/5`, the arrangement routes,
  `version_path/3` given a version; new versions numbered in their
  arrangement, and a moved version given its next number there.
- **Decided (2026-11-30):** an arrangement's name is shown only where it
  tells versions apart: a key with just one arrangement looks as it did
  before arrangements; a key with several shows each one's name (list:
  "C major · Flute · v1"; picker: a sub-heading per arrangement under its
  key). Deleting an arrangement's last version removes the arrangement,
  then an empty key; the composition's very last version still can't go.
  A removed arrangement's slug may be given out again.
- **PR 2b is split into 2b-i and 2b-ii.**
- **Refactor (done, #110):** the arrangement helpers moved to
  `DrawMusic.Library.Arrangements`, keeping `library.ex` under 500 lines.
- **PR 2b-i, saving and deleting by arrangement (done, #111):**
  `save_in_arrangement/5` (scope, composition, key attrs, parts, version
  attrs) replaces `save_in_key/4`; the arrangement is found or made by
  its parts' signature. Its callers (a key change in the editor, a MIDI
  import as a new version) pass one grand part on the version's
  instrument until parts can be edited. `delete_version/2` cascades
  version → arrangement → key, refusing the composition's last version.
- **PR 2b-ii, the list and picker grouped by arrangement:**
  the versions already come with their arrangement, so `Key.by_arrangement/1`
  groups them (arrangements in the order they were made) and
  `Arrangement.name/1` names one from its parts ("Flute and Piano"); the
  composition row, its delete question and the version picker name an
  arrangement only in a key that has several. Milestone A is then done.
- **PR 2b-ii (done, #112).** Refactor next: the version picker moves to
  `DrawMusicWeb.VersionPicker` (`library_components.ex` was at 498 lines).
- **Refactor (done, #113).**
- **Decided (2026-11-30): the score owns the parts.** `Score.parts` holds
  the version's parts (with the ids its notes will point to, PR 4); they
  travel with the score through drafts, undo and the clipboard. The
  arrangement is found from their signature on save and keeps its own
  copy only for naming and grouping. A score saved before parts has none:
  it gets one grand part on the version's instrument when it is read or
  written, and keeps it once saved (no data migration). In PR 4 a note
  with no part id belongs to the first part.
- **PR 3, parts on the score (done, #114):**
  - `Score`: `embeds_many :parts`; `Score.with_parts/2` (score,
    instrument) gives a score without parts one grand part on that
    instrument, and leaves one with parts alone.
  - `Part.staves/1`: the staves a layout has (grand: treble and bass;
    every other layout: its one staff).
  - `Version.changeset/2` fills the score's parts from the instrument;
    until parts can be edited, a score's single grand part follows the
    version's instrument (name too).
  - `Library` fills them on read (`get_version!`, `get_latest_version!`,
    `get_version_by_number!`); the editor's blank draft gets them too.
  - `Editing.Time` (insert/delete time) keeps the score's parts when it
    rebuilds the measures.
  - Nothing reads the parts yet; behaviour is unchanged.
- **Decided (2026-11-30): every note and rest has a part.** `part_id` on
  `Note` and `Rest`; one saved before parts gets the first part's id
  wherever the score gets its parts (`Score.with_parts/2`, on read and on
  write), so no code ever sees a nil part. A staff is `{part_id, staff}`,
  and `staff` widens to every staff kind (`:treble`, `:bass`,
  `:treble_8vb`, `:alto`, `:tenor`, `:percussion`). PR 4 is split:
- **PR 4a, every event has a part (done, #115):** the `part_id` fields
  and the fill; `Placement` carries the part (`Editing.Place` gives a
  missing one the first part); `Fillers.refill/3` puts fillers in the first
  part; `DrawMusic.Music.Staves` (`of/1`, `of_event/1`, `first_part_id/1`).
- **PR 4b is split by kind of change** (it touched ~16 files whole):
- **PR 4b-i, comparing events by whole staff (done, #116):** wherever two
  notes or rests are compared, the staff is `{part_id, staff}`:
  `Entry.chord_key/1`, `Spans.overlapping_in_voice?/2`, `Ties.tieable?/2`,
  `Beaming` (a `BeamGroup` has its part), `Editing.Time.delete/4` (gaps
  closed per staff), and the filler-id key. No function's arguments change.
- **PR 4b-ii, staff arguments (done, #117):** `insert_point`,
  `insert_time`, `clear_span`, `clear_time` and `select_range` take
  `{part_id, staff}` (`select_range` without staves: all the score's).
  `Staves.of/1` of a score without parts yet is `{nil, :treble}` and
  `{nil, :bass}`. Placing in the editor uses the first part's staff;
  paste, lengthen and the tie-follow check use the event's own staff.
- **PR 4c, gaps and engraving per staff (done, #118):** `Gaps.rests/4`
  takes the score's staves (each filler rest in its staff's part, so
  `Fillers.refill/3` no longer stamps one); `Fillers.silent_bar?/2` and
  `bar_silences/1` per staff; `Measure.voice_counts/1` keyed by staff;
  `Engraving.Rests` and `Engraving.Notes` (chords, beams, stems) per
  staff, from `MeasureGeometry.staves` (kept off the JSON). The browser
  still gets staff kinds (`bar_rests`, `Column.staves`) until PR 9, and
  every staff is still drawn where its kind is on the grand staff until
  PR 6 stacks the parts. Moving notes
  between a part's own staves (`StaffCrossing`, `Pitches`) is PR 5.
- **Decided (2026-11-30): range limits wait for the parts dialog.** Every
  part keeps the piano's range (A0–C8) until PR 10, when the list of
  instruments offered for parts (and their ranges) is decided. PR 5 is
  only staff crossing within a part.
- **PR 5, notes cross only to their own part's staves (done, #119):**
  `StaffCrossing` keeps a moved note in its part: it crosses to the other
  staff only when its part has it (a grand part: treble ↔ bass); a note
  of a one-staff part stays on its staff, on ledger lines, however far it
  goes. Putting notes on a staff ("Put on the bass staff") leaves alone a
  note whose part has no such staff. Joining a chord, finding a free
  voice and clearing rests under it look at its own part's staff only.
  `Editing.Pitches` passes the score's staves (`Staves.of/1`).
- **Decided (2026-11-30): parts sit 10 staff spaces apart** (a grand
  part's treble and bass stay 8 apart), so the eye groups each part's
  staves.
- **PR 6 is split:**
- **PR 6-pre, refactor (done, #120):** `Engraving.Layout` (541 lines) splits,
  moves only: the system header (clef, key and time signatures) to
  `Engraving.Header`; staff lines, barlines and the brace to
  `Engraving.SystemFrame`.
- **PR 6a, staves stacked (done, #121):** `Engraving.StaffStack` gives each of the
  score's staves (`Staves.of/1`) its top y, top to bottom (8 spaces within
  a part, 10 between parts); `Staff`'s functions take a staff's place
  (kind and top) instead of the fixed grand staff; notes, rests, ledger
  lines, header and staff lines draw on each staff where it sits;
  barlines run through each part's staves and break between parts; the
  system's height comes from the stack. The browser keeps the grand staff
  until PR 9 (no multi-part score can be made before PR 10). As built:
  `StaffPlace` (a staff and its top) and `StaffStack` (`new/1`, `place/2`,
  `bottom/1`, `part_spans/1`); `Staff`'s functions take a place or, for
  the grand staff the browser still uses, a kind; `MeasureGeometry.stack`
  (off the JSON). `Glyph.staff` stays a kind (the browser's `data-staff`),
  so note-name reading aids on stacked staves wait for PR 9. The brace
  still spans the whole system until PR 7.
- **PR 6b, clefs for every layout (done, #122):** treble 8vb (G clef with an 8 below),
  alto and tenor (C clef on the middle or fourth line): each kind's top
  line, clef line and key-signature positions. Percussion stays in PR 16.
  As built: `Staff`'s tables (top line, clef line, key-signature shift;
  tenor sharps start on F3 as engravers write them), `Stems`' middle lines,
  `Header`'s clef glyphs (`gClef8vb`, `cClef`, added to `Smufl`).
- **Where we stopped (2026-11-30, end of day):** milestones A (library)
  and B (domain) are done, and PR 6 of C (stacked staves, clefs) is merged
  (#107–#122). **Next: PR 7**, the bracket joining all parts, a brace per
  grand part (today one brace spans the whole system), and part names
  (full name on the first system, short name after). Plan it first and
  agree the look with the user: where names sit and how much left margin
  they take. Engraving is shared by the editor and the SVG export, but no
  multi-part score can be made in the UI until PR 10, so multi-part
  results are checked by exporting a test score to SVG (a scratch script
  building a `Version` in memory and calling `Score.Export.svg/1`).
- **PR 7, the bracket, braces and part names (decided 2026-12-06 with
  the user):**
  - Names sit in the left margin, right-aligned and centred on each
    part's staves: the full name on the first system, the short name (or
    the name, if there's none) after. Each system is indented just enough
    for its names.
  - Names and the bracket appear only with 2+ parts. A one-part score
    looks as published solo music does: a grand staff keeps its brace and
    opening bar line, and a single staff has neither.
  - From left to right: names, a brace for each grand part, the bracket
    (a thick line with the `bracketTop`/`bracketBottom` hooks) joining all
    the parts, then the opening bar line.
  - As built: `SystemStart` (the system's left edge, with the brace code
    moved from `Header`/`SystemFrame`), the `PartName` item (drawn as
    serif text), `StaffStack.parts/1`, and `Header.new/4` taking the
    parts. Merged as #123.
- **PR 8, the SVG export with parts (decided 2026-12-06 with the
  user):**
  - Engraving already draws the parts. The export adds what the piece is
    scored for ("for Flute and Piano"), centred under the title and
    subtitle.
  - The line appears for every arrangement except the solo grand piano
    (the one without a slug), so a one-part violin import says "for
    Violin".
  - The download file name (SVG and MIDI) carries the arrangement too:
    `Waltz - G major - Flute and Piano - v1.svg`, since numbers restart in
    each arrangement.
  - The first `Score.Export` tests.
- **Found while checking PR 7 (not fixed yet):** in renders of the
  export, the opening tempo's metronome note overlaps the end of
  "Moderato". It may only be the local renderer's font metrics; it needs
  a check in a browser.
- **PR 9, split (agreed 2026-12-06):**
  - **9-0 (done, #125):** `priv/repo/sample_parts.exs` puts a flute,
    viola and piano score in a user's library, so the editor can be tried
    on stacked staves before the parts dialog.
  - **9a (done, #126):** inside the server, columns, bar rests and
    noteheads carry the whole staff (`{part_id, kind}`). The browser is
    still sent kinds (the geometry payload and `data-staff`), so nothing
    changes there.
  - **9b:** the browser names staves by key (`"<part id>:<kind>"`); the
    staff under the pointer is the nearest in the system; dragging crosses
    only within a part; the playhead, selection band and Overlay zones span
    the stack; events carry keys.
    - As built: `Staves.key/1` and `Staves.parse_key/1` (never makes
      atoms). The payload's `staff_top`/`top_step` maps became
      `staves: [StaffPayload{key, part, top, top_step}]`, top to bottom.
      `PlacementTarget` has a `part_id` (nil = the first part, as MIDI
      entry), and `Placing` refuses a staff the score doesn't have.
    - Still by kind: the note menu's "Put on the treble/bass staff". It
      acts within the note's own part, so it is right for the piano, but
      it should be hidden for one-staff parts (9c or PR 10).
  - **9c:** reading aids (staff letters, note names) on every staff.
    - Note names came first, as a fix (#128): the sample score crash-looped
      on `Staff.top(:alto)`. `Engraved` now carries its `staff_stack`, and
      `ReadingAids.note_names/3` places each head via `StaffStack.place/2`.
    - Staff letters: `ReadingAids.staff_letters/1` letters every staff in
      the stack by its own clef. Middle C is marked only where the staff
      writes it on a ledger line (treble, bass); on alto, tenor and treble
      8vb it is on the staff and already lettered. Help and the preference
      hint name the alto's letters too.
    - The note menu's "Put on the treble/bass staff" for one-staff parts
      is left for PR 10.
- **PR 10, the parts dialog (done, split; design
  `plans/parts-dialog-design.md`, plan `plans/parts-dialog-plan.md`):**
  - **10a (done, #130):** the instrument catalog
    (`DrawMusic.Music.Instruments`): per GM program, the usual
    orchestration range (concert pitch), default staff and short name.
  - **10b (done, #131):** notes stay within their part's range when placed,
    dragged or transposed; notes already outside it are left alone,
    rebarring included (`Rebuild.rebuild/4` compares with the old score).
    A voice fix (voices grouped by part and staff) went in on its own, #132.
  - **10c (done, #133):** `Editing.apply_parts/3` applies a new list of
    parts: added, removed (with their notes), reordered, renamed,
    re-instrumented, re-staffed. A grand part going to one staff moves the
    other staff's notes into a free voice. It is refused whole when notes
    would fall out of range or no voice is free.
  - **10d (done, #134):** a version is saved with its score's parts; a
    parts change saves only as a new version ("Save as new version").
  - **Palette strip (done, #135):** the controls both modes share sit in a
    thin strip above full-width tools; buttons never move.
  - **10e (done, #136):** the parts dialog (`Editor.PartsDialog`,
    `EditorSupport.PartsDraft`), with Apply (undoable). The instrument the
    editor shows is the first part's (`Score.instrument/1`).
  - **10f-1 (done, #137):** instruments are set only in Parts: Score
    settings and the transport lose theirs. The header reads "For" and the
    arrangement's name ("For Flute, Viola and Piano").
  - **10f-2 (done, #138):** the note menu offers "Put on the treble/bass staff" only
    for notes in a two-staff part; the cheat sheet explains Parts and the
    range rule.
  - Deferred, from the reviews: a mixed flute-and-piano selection moves
    only the piano notes, with no notice; a long "For …" header for many
    parts isn't shortened; the parts dialog's list goes stale if Undo
    happens while it's open; no focus moves into the dialog when it opens.
- **PR 11, MIDI entry into a chosen part (done, #139):** the MIDI capture
  menu's "Into part" picks the part played keys go into
  (`plans/midi-part-entry-design.md`). It starts on the first grand-staff
  part, else the first; the first keys played pin it, so adding a part
  never moves entry; removing it falls back. A two-staff part splits keys
  at middle C, a one-staff part takes them all, a rest goes on the top
  staff; a chord with a key out of range is refused whole. Deferred: Undo
  of a removal restores the choice too; same-named parts look alike in the
  select; the select stays enabled in Play mode; a browser check that
  choosing closes the dropdown.
- **Real-time MIDI recording with a metronome (done, #140–#143):** its own
  project (`plans/midi-recording-design.md`, `plans/midi-recording-plan.md`).
  Record beside MIDI capture plays a click and count-in, and a take lands
  where it was played, in the chosen part, as one undo step. Not yet tried
  with a real keyboard.
- **PR 12, one instrument per part (#144, #146, and 12b):** design
  `plans/per-part-playback-design.md`, plan `plans/per-part-playback-plan.md`.
  - 12a-1 (#144): playback events name their part; `PartSounds` is the table
    of each part's instrument. Audition sounds only its own part's chord.
  - 12a-2 (#145, which merged into #144's branch; catch-up #146): each part
    plays on its own instrument; the transport's menu is "Hear all parts as"
    ("Each part's own" by default), for listening only.
  - 12b: the placing, drag and MIDI key tones sound on their part's
    instrument.
  - Deferred, from the reviews: "Loading" can end early when another
    instrument falls back to the synth; "Loading <name>" names the first
    part's instrument; `transport.ex` is over 500 lines.
- **PR 13, MIDI export by part:** design `plans/midi-export-parts-design.md`,
  plan `plans/midi-export-parts-plan.md`. One track per part, named after
  it, with its program, on channels 1, 2, … skipping 10; both staves of a
  two-staff part on its one track. A sixteenth part shares channel 16.
- **Unisons across parts (fixed):** placing a note refused the same pitch
  at the same time in another part (`Editing.Place`'s duplicate check
  compared the staff kind, not the part's staff).
- **PR 14, MIDI import by part (#150 split the codec; 14b):** design
  `plans/midi-import-parts-design.md`, plan `plans/midi-import-parts-plan.md`.
  A plain file's tracks (and a track's channels) become parts on their
  programs; two neighbouring tracks of a grand-staff instrument, the higher
  first, become one part's two hands (which also restores the staves of
  exports made before PR 13). Past sixteen, the rest join the sixteenth.
- **PR 15, the Mixer:** design `plans/part-mixer-design.md`, plan
  `plans/part-mixer-plan.md`. Listening controls for the session, never
  saved: a Mixer popover in Play mode, a row per part with mute, solo and
  volume (15a-1: the mix in the table and engine; 15a-2: the Mixer
  itself). 15b: "Hear as" per part, with an All parts row; the
  "Hear all parts as" picker stays in view as the same setting. 15c (a
  refactor of its own): the transport's bounds and cursor move to
  `TransportBounds`, taking `transport.ex` from 572 to 511 lines (the rest
  is mostly its colocated hook). PR 15 is then complete.
