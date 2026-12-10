# The parts dialog (PR 10) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let the user add, remove, reorder, rename, re-instrument and re-layout a version's parts in a dialog, with ranges per instrument refused and a parts change saved only as a new version.

**Architecture:** An instrument catalog gives each GM program a range, layout and short name. `Music.Ranges` checks notes against their part's range wherever edits check A0–C8 today. `Editing.Parts.apply/2` turns a new list of parts into one undoable score edit. Saving takes the parts from the score (the version's instrument follows the first part). A standalone `PartsDialog` LiveComponent reports `{:parts, parts}`.

**Tech Stack:** Elixir 1.20, Phoenix 1.8, LiveView 1.2, Ecto embeds; jj for VCS (one bookmark and PR per task group below).

**Spec:** `plans/parts-dialog-design.md`

## Global Constraints

- Concert pitch only: ranges are sounding MIDI notes.
- Out-of-range notes are refused; a re-instrument or re-layout that leaves any note out of range is refused whole, naming the count and the bars.
- A parts change applies on the working score (undoable); while `Part.signature/1` of the score's parts differs from the saved version's, plain Save is refused (menu and server).
- Renaming a part changes no signature and saves in place.
- At most 16 parts; at least one. The percussion layout is not offered.
- The `PartsDialog` is a standalone LiveComponent; its only intents are `{:parts, [Part.t()]}` and `:close`.
- Project rules: functions grouped public → `@impl` → private, alphabetical; `@spec` on every public function; structs for fixed-shape data; assigned `fn` multiline; units in names; templates in `render/1`; tests test behaviour, not Ecto round-trips; generated files untouched; `mix precommit` clean before each PR.
- Each PR about 10 files or fewer, started with `git fetch origin && jj new master@origin`.

## Review Focus

1. **Old versions with notes already outside their instrument's range** (a "flute" version saved before ranges, with a low note). Every edit must still work: an edit is refused only for notes it adds or changes out of range. → Task 2 test `"an edit leaves notes already out of range alone"`.
2. **Grand → one staff when the bass staff's notes collide with every treble voice.** Refused with `{:no_free_voice, bars}`, score unchanged. → Task 3 test.
3. **Undo after Apply** must restore the old parts *and* the removed part's notes. → Task 5 test `"undo brings back a removed part with its notes"`.
4. **Save on the draft (no version yet) after a parts change**: Save still opens Save as new composition, and the composition is saved with the score's parts. → Task 4 test.
5. **A key change after a parts change** saves the new key with the score's parts, not one grand part from the instrument. → Task 4 test.

---

## PR 10a: the instrument catalog

### Task 1: `DrawMusic.Music.Instruments`

**Files:**
- Create: `lib/draw_music/music/instrument_profile.ex` (struct)
- Create: `lib/draw_music/music/instruments.ex`
- Modify: `lib/draw_music/music/part.ex` (`Part.new/1`, `Part.grand/1` unchanged)
- Test: `test/draw_music/music/instruments_test.exs`, `test/draw_music/music/part_test.exs`
- Commit `plans/parts-dialog-design.md` and this plan with this PR.

**Interfaces:**
- Produces: `%DrawMusic.Music.InstrumentProfile{program: 0..127, lowest_midi: 21..108, highest_midi: 21..108, layout: Part.layout(), short_name: String.t() | nil}`; `Instruments.profile(0..127) :: InstrumentProfile.t()`; `Instruments.range_name(0..127) :: String.t()` (e.g. `"C4–C7"`, via `Pitch.name/2` of the lowest/highest); `Part.new(0..127) :: Part.t()` (new id, the instrument's name from `Samples.instrument!/1`, the profile's short name and layout).

Profiles (sounding MIDI; `grand` unless stated; short name `nil` unless stated):

| Programs | Range | Layout, short name |
|---|---|---|
| 0–5 pianos, e-pianos | 21–108 | grand, Pno. (4–5: E.Pno.) |
| 6 harpsichord / 7 clavinet | 29–89 / 29–88 | grand, Hpsd. / Clav. |
| 8 celesta | 60–108 | grand, Cel. |
| 9 glockenspiel / 10 music box | 79–108 / 60–108 | treble, Glock. / — |
| 11 vibraphone / 12 marimba / 13 xylophone | 53–89 / 36–96 / 65–108 | treble, Vib. / grand, Mar. / treble, Xyl. |
| 14 tubular bells / 15 dulcimer | 60–77 / 48–96 | treble, T.B. / treble |
| 16–20 organs | 24–96 | grand, Org. |
| 21 accordion / 23 tango accordion | 41–93 | grand, Acc. |
| 22 harmonica | 60–96 | treble, Hca. |
| 24–31 guitars | 40–88 | treble_8vb, Gtr. |
| 32–39 basses | 28–67 | bass, B. |
| 40 violin / 41 viola / 42 cello / 43 contrabass | 55–105 / 48–88 / 36–81 / 28–67 | treble Vln. / alto Vla. / bass Vc. / bass Cb. |
| 44 tremolo strings / 45 pizzicato strings | 28–105 / 28–96 | grand, Str. |
| 46 harp / 47 timpani | 24–103 / 38–60 | grand Hp. / bass Timp. |
| 48–51 string ensembles | 28–105 | grand, Str. |
| 52–54 choir, voice, synth voice | 40–81 | grand, Ch. |
| 56 trumpet / 59 muted trumpet | 54–86 | treble, Tpt. |
| 57 trombone / 58 tuba / 60 horn | 40–77 / 26–65 / 35–77 | bass Tbn. / bass Tba. / treble Hn. |
| 61 brass section | 34–84 | grand, Br. |
| 64 / 65 / 66 / 67 saxophones | 56–88 / 49–81 / 44–76 / 37–69 | treble S.Sx. / treble A.Sx. / treble_8vb T.Sx. / bass Bar.Sx. |
| 68 oboe / 69 English horn / 70 bassoon / 71 clarinet | 58–93 / 52–84 / 34–75 / 50–94 | treble Ob. / treble E.H. / bass Bsn. / treble Cl. |
| 72 piccolo / 73 flute / 74 recorder / 75 pan flute | 74–108 / 60–96 / 72–98 / 60–96 | treble: Picc. / Fl. / Rec. / — |
| 76 blown bottle / 77 shakuhachi / 78 whistle / 79 ocarina | 60–84 / 55–84 / 72–96 / 60–84 | treble |
| 104 sitar / 105 banjo / 106 shamisen / 107 koto | 48–77 / 48–86 / 50–79 / 55–91 | treble (105: Bjo.) |
| 108 kalimba / 109 bagpipe / 110 fiddle / 111 shanai | 60–96 / 67–81 / 55–105 / 60–84 | treble (110: Fdl.) |
| 112 tinkle bell / 114 steel drums | 72–108 / 52–88 | treble |
| everything else (55, 62–63, 80–103, 113, 115–127) | 21–108 | grand |

- [ ] **Step 1: Write the failing tests**: `"every program has a profile inside A0–C8"` (all 128: `21 <= lowest_midi < highest_midi <= 108`, layout in `Part.layouts() -- [:percussion]`); `"the usual instruments"` (73 → `{60, 96, :treble, "Fl."}`, 41 → `{48, 88, :alto, "Vla."}`, 0 → `{21, 108, :grand, "Pno."}`); `"range_name"` (73 → `"C4–C7"`); `Part.new(41)` has name `"Viola"`, short name `"Vla."`, layout `:alto`, a UUID id.
- [ ] **Step 2: Run** `mix test test/draw_music/music/instruments_test.exs test/draw_music/music/part_test.exs`; expect undefined-module failures.
- [ ] **Step 3: Implement** the struct, the table as a module attribute built at compile time (one row per range of programs), `profile/1`, `range_name/1`, `Part.new/1`.
- [ ] **Step 4: Run the tests**; expect PASS. `mix precommit` clean.
- [ ] **Step 5: Commit** (`jj describe`), bookmark `instrument-catalog`, push and open the PR after the user's OK.

## PR 10b: ranges per part

### Task 2: `DrawMusic.Music.Ranges` in edits and transposition

**Files:**
- Create: `lib/draw_music/music/ranges.ex`
- Modify: `lib/draw_music/music/editing/rebuild.ex` (`check_range`), `lib/draw_music/music/transpose.ex` (`to_key`), `lib/draw_music_web/live/editor/messages.ex`
- Test: `test/draw_music/music/ranges_test.exs`, `test/draw_music/music/editing/range_test.exs` (or the existing rebuild tests), `test/draw_music/music/transpose_test.exs`

**Interfaces:**
- Consumes: `Instruments.profile/1`.
- Produces: `Ranges.fits?([Part.t()], Note.t()) :: boolean()` (the note's part by `part_id`, else the first part; `Pitch.midi(step, alter)` within the profile, and `Pitch.playable?/2`); `Ranges.outside(Score.t()) :: [{measure_index :: non_neg_integer(), Note.t()}]`.

- [ ] **Step 1: Failing tests**: a flute part refuses placing B3 (`{:error, :out_of_range}`) and accepts C4; a viola refuses F6; transposing a flute part's C4 down a tone is `{:error, :out_of_range}`; `"an edit leaves notes already out of range alone"`: a score whose flute part already holds a B3 (built directly as structs) still accepts placing a D5 and moving another note.
- [ ] **Step 2: Run them**; expect the flute ones to fail (only A0–C8 is checked).
- [ ] **Step 3: Implement.** `Rebuild.rebuild/3` passes `score.parts` and the old score to the check: refuse only notes that don't fit *and* are new or changed (no note with the same id, part, step and alter in the old score). `Transpose.to_key/4` refuses if any note doesn't fit its part. `Messages`: `out_of_range: "That would go outside the instrument's range"`.
- [ ] **Step 4: Run** the tests and `mix precommit`; expect PASS.
- [ ] **Step 5: Commit**, bookmark `ranges-per-part`, PR after the user's OK.

## PR 10c: applying a new set of parts

### Task 3: `DrawMusic.Music.Editing.Parts.apply/2`

**Files:**
- Create: `lib/draw_music/music/editing/parts.ex`
- Modify: `lib/draw_music/music/editing.ex` (delegate `apply_parts/3` and widen `reason`)
- Test: `test/draw_music/music/editing/parts_test.exs`

**Interfaces:**
- Consumes: `Ranges.fits?/2`, `StaffCrossing.restaff_all/4`, `Fillers.refill/3`, `Staves.of/1`.
- Produces: `Editing.apply_parts(Score.t(), Context.t(), [Part.t()]) :: {:ok, Score.t()} | {:error, {:out_of_range, count :: pos_integer(), bars :: {pos_integer(), pos_integer()}} | {:no_free_voice, bars} | :no_parts | :too_many_parts}`. `bars` are 1-based first and last bar numbers. Session-compatible: `Session.edit(session, &Editing.apply_parts(&1, &2, parts))`.

Rules (by part id): a part missing from the new list loses its notes and rests; a new id adds an empty part; order follows the new list; name/short-name changes touch no note. Layout change: grand → one staff moves the other staff's notes onto the remaining one (`restaff_all` with the new staves); one staff → grand keeps notes on the staff of their kind (treble or bass; any other kind goes to the treble); single → single relabels every note and rest's `staff` to the new kind. Then every note must fit its part (whole refusal). Fillers refilled.

- [ ] **Step 1: Failing tests**, one each: removes a part and its events; adds an empty part (bar rests appear for it); reorders; renames without touching notes; re-instruments piano → flute with a C3 present → `{:error, {:out_of_range, 1, {1, 1}}}`; grand → treble moves bass notes up into a free voice; grand → treble with every voice taken → `{:error, {:no_free_voice, {2, 2}}}`; treble → alto relabels staves; `[]` → `:no_parts`; 17 parts → `:too_many_parts`.
- [ ] **Step 2: Run**; expect failures (module missing).
- [ ] **Step 3: Implement** in `parts.ex` (small private functions per rule, under 200 lines).
- [ ] **Step 4: Run** tests and `mix precommit`; PASS.
- [ ] **Step 5: Commit**, bookmark `apply-parts`, PR after the user's OK.

## PR 10d: saving by parts

### Task 4: the score's parts are saved; the save-time rule

**Files:**
- Modify: `lib/draw_music/library/version.ex` (drop `one_part_on/2`; set `instrument` from the first part), `lib/draw_music/library.ex` (`save_version/3` refuses a signature change; `save_new_version/3` and composition creation use the score's parts instead of `instrument_parts/1`), `lib/draw_music_web/live/editor_live/versions.ex` (`in_new_key/3` uses `session.score.parts`), `lib/draw_music_web/live/editor/save_menu.ex`
- Test: `test/draw_music/library_test.exs` (or the saving tests already there), `test/draw_music_web/live/editor/save_menu_test.exs`

**Interfaces:**
- Produces: `Library.parts_changed?(Version.t(), Score.t()) :: boolean()` (signatures differ; false for the draft); `save_version/3` returns `{:error, changeset}` with error on `:score`, "The parts changed: save as a new version"; SaveMenu: when `parts_changed?`, the button reads "Save as new version" and sends `save_new_version`.

- [ ] **Step 1: Failing tests**: saving a version whose score has flute + piano keeps both parts and sets `instrument` to 73; `save_version` with changed instruments is refused; renaming a part saves in place; `save_new_version` files the version under the parts' arrangement; the key change after a parts change keeps the parts; Review Focus 4 (draft + parts change → Save opens Save as, and the new composition has the parts); the save menu's button reads "Save as new version" (`#save` text) when parts changed.
- [ ] **Step 2: Run**; expect failures.
- [ ] **Step 3: Implement** as listed. `instrument_parts/1` goes away once nothing calls it.
- [ ] **Step 4: Run** tests and `mix precommit`; PASS.
- [ ] **Step 5: Commit**, bookmark `save-by-parts`, PR after the user's OK.

## PR 10e: the dialog

### Task 5: `DrawMusicWeb.Editor.PartsDialog`

**Files:**
- Create: `lib/draw_music_web/live/editor/parts_dialog.ex` (LiveComponent) and `lib/draw_music_web/components/parts_dialog/part_row.ex` (function component for one row)
- Modify: `lib/draw_music_web/components/palette/edit_tools.ex` (a "Parts" button beside Settings, `{:open, :parts}`), `lib/draw_music_web/components/editor_page.ex` (`open_dialog(%{dialog: :parts})`), `lib/draw_music_web/live/editor_live/versions.ex` (handle `{:editor, {:parts, parts}}` via `Session.edit` + `Editing.apply_parts`, flash on refusal, close on success), `lib/draw_music_web/live/editor/messages.ex` (tuple reasons: `"12 notes lie outside the flute's range (C4–C7), in bars 3–9"`, `"No free voice for the bass staff's notes in bar 2"`), `lib/draw_music_web/live/editor/intent.ex` (document `{:parts, parts}`)
- Test: `test/draw_music_web/live/editor/parts_dialog_test.exs` (component in a small host LiveView), `test/draw_music_web/live/editor_parts_test.exs`

**Interfaces:**
- Consumes: `Part.new/1`, `Instruments.profile/1`, `Editing.apply_parts/3`, `instrument_options()` from `LibraryComponents`.
- Produces: `PartsDialog` attrs `id`, `parts :: [Part.t()]`; intents `{:parts, [Part.t()]}`, `:close`. Rows keyed by part id (`#part-<id>`); buttons `#parts-add`, `#parts-apply`, `#parts-cancel`, `#part-<id>-remove`, `#part-<id>-up`, `#part-<id>-down` (keyboard-reachable reordering; drag may call the same events). Picking a new instrument fills in its default short name and layout unless the user edited them; name repeats get " 2", " 3". Removing a part with notes asks inside the dialog ("Remove Viola and its notes?").

Until 10f removes the settings instrument, Apply also sets `extras.instrument` to the first part's instrument; otherwise `Settings.version_attrs/2`'s stopgap would re-instrument a lone grand part back to the old settings instrument on save (10d review). Test: re-instrument a piano's one part in the dialog, Save, and the saved version has the new instrument.

- [ ] **Step 1: Failing tests**: the dialog lists the sample's three parts in order; Add appends a piano part; up/down reorders; Apply sends `{:parts, parts}` (host receives it); removing the last part is disabled; in the editor, Apply of a flute → viola swap changes the score's parts, and Undo `"undo brings back a removed part with its notes"`; an out-of-range re-instrument shows the flash and keeps the dialog open.
- [ ] **Step 2: Run**; expect failures.
- [ ] **Step 3: Implement**; the component reads like a table of contents (`header`, `part_row` per part, `footer`).
- [ ] **Step 4: Run** tests and `mix precommit`; PASS.
- [ ] **Step 5: Commit**, bookmark `parts-dialog`, PR after the user's OK. Ask the user to try it in the browser.

## PR 10f: the rest of the UI

### Task 6: settings, header, transport, note menu, help

**Files:**
- Modify: `lib/draw_music_web/components/library_components.ex` (`score_settings_fields` without Instrument), `lib/draw_music_web/editor_support/settings.ex` (no `instrument` param), `lib/draw_music_web/live/editor/settings_dialog.ex` (moduledoc, attrs), `lib/draw_music_web/components/editor_page.ex` (header "For <Arrangement.parts_name(parts)>"), `lib/draw_music/library/arrangement.ex` (`parts_name/1`, `name/1` delegating), `lib/draw_music_web/live/editor/transport.ex` + `versions.ex` (remove "Set as version instrument" and `{:instrument, program}`), `lib/draw_music_web/live/editor/note_menu.ex` (hide "Put on the treble/bass staff" unless the note's part is grand), `lib/draw_music_web/help/shortcuts/*.ex` (the Parts button, the range rule)
- Test: the existing settings, header, transport and note-menu tests updated; new: header shows "For Flute, Viola and Piano" on the sample; the note menu of a flute note has no staff items.

**Interfaces:**
- Consumes: `Arrangement.parts_name([Part.t()]) :: String.t()`.

- [ ] **Step 1: Failing tests** as listed.
- [ ] **Step 2: Run**; expect failures.
- [ ] **Step 3: Implement.** `VersionExtras.instrument` stays (set from the first part) until PR 12.
- [ ] **Step 4: Run** tests and `mix precommit`; PASS.
- [ ] **Step 5: Commit**, bookmark `parts-ui-rest`, PR after the user's OK. Update `plans/parts-arrangements.md` Status and the progress memory.
