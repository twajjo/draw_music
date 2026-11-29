# Live MIDI keyboard input (Phase 8, PRs 8.23 and 8.24)

The design decided on 2026-10-29 is in `plans/phase-8-midi-input.md`.
This plan re-checks it against the code as it stands (2026-11-28) and
breaks it into small PRs.

## What the design asks for (unchanged)

- Notes played on a connected MIDI keyboard are entered at the insertion
  cursor, which moves on after each entry, like step entry in notation
  software.
- **Staves:** C4 (MIDI 60) and above go on the treble staff, below it on
  the bass staff.
- **Chords:** presses within 50 ms of the first form one chord.
- **Length:** the palette's picked value (a quarter if nothing is picked),
  or how long the keys are held, quantised to the nearest value from a
  whole note down to a 16th, dots allowed, at the tempo at the cursor.
- **Rests:** with the palette on rests (R), a key press enters a rest of
  that length on the treble staff; the pitch is ignored.
- **Spelling:** each note is spelled in the key.
- Insert and Overlay apply as for any placement; one key press (or chord)
  is one undo step.
- **Play mode:** keys only sound; nothing is written.
- Without Web MIDI (Safari) the MIDI controls don't show.

## What has changed since, and what it means

- **The cursor exists** (`Session.cursor`, 8.22): entry goes there, or at
  the start with no cursor; `Session.put_cursor_after/2` moves it on, as
  the canvas's `{:edit, fun, :follow}` intent already does.
- **The building blocks exist:** `Pitch.spell/2`, `Editing.place_chord/5`,
  `TempoMap.bpm_at/2`.
- **Preferences are saved explicitly** in one form (`PreferencesForm`),
  and view choices follow the "preferred default plus a session toggle"
  pattern (layout, paper). So the length rule is a **preference**
  (`midi_length`, `:picked` or `:held`) set in the Preferences form, and
  the MIDI menu offers it for the session only, as Page / Strip does.
- **The palette is a LiveComponent** with function components under
  `components/palette/`, and components own their events and JS. The MIDI
  menu is its own LiveComponent (`Editor.MidiMenu`) with a colocated hook
  that owns Web MIDI; it reports entries to the editor as intents.
- **The web root is tidy:** web helpers go under `editor_support/`. The
  entry logic is `DrawMusicWeb.EditorSupport.KeyEntry`, beside
  `EditorSupport.Placing`, whose Insert, Overlay and bar-adding rules it
  reuses (not in the music domain, as first planned).
- **Units in names:** `held_ms`, `window_ms`, and so on.

## PRs

1. **The preference:** `users.midi_length` (`:picked` default, `:held`),
   a migration, the user's preferences changeset, and a "MIDI key length"
   control in the Preferences form. Tests: the changeset, the form.
2. **`EditorSupport.KeyEntry`, no socket:** from MIDI numbers, the length
   (picked `{value, dots}` or `held_ms`), the row (notes or rests) and the
   context, the placements to make: spelling, the staff split, a chord per
   staff, the held length quantised with the tempo at the cursor. Tests
   for each rule.
3. **Entry on the server:** a `play_keys` event (Edit mode only) turned
   into one undoable edit at the cursor, which then moves on; Insert and
   Overlay as usual. Tests through the editor.
4. **Web MIDI in the browser:** the `webmidi` npm package; the
   `Editor.MidiMenu` LiveComponent and its colocated hook: hidden without
   Web MIDI, an on/off switch (asking the browser's permission), the input
   picker (remembered in the browser), the session's length choice; keys
   sound at once through the playback instrument in both modes; chords
   gathered in a 50 ms window; `play_keys` sent in Edit mode. Checked in
   the browser (no JS tests).
5. **The cheat sheet:** the MIDI entries and a diagram; a user-guide topic.

## Found out in PR 4

- A colocated hook can import the shared audio module (the score canvas's
  hook already does: `import {sharedAudio} from "@/js/score_editor/audio"`),
  so the MIDI menu's hook sounds the keys itself, with `preview/2`. A key
  sounds for a fixed 0.8 s, not for as long as it's held: `preview` takes
  a length up front.

## Status

- **PR 1, the preference (done, #94):** `users.midi_length` (`:picked` by
  default, `:held`), in `User.preferences_changeset/2` and a "Note entry"
  section of the Preferences form. PR 4 mentions the MIDI menu's session
  switch in that section's subtitle once the menu exists.
- **PR 2, `KeyEntry` (done, #95):** `edit/5` (an edit for one key press
  or chord: spelled, split at middle C, a chord per staff, a rest on the
  treble staff on the rest row; it reports the placed ids), `held/2` (held
  milliseconds at a tempo, rounded from a whole note to a 16th), `picked/1`.
  `Placing.place_pitches/6` places given pitches with `place/5`'s rules,
  which now share a `prepare` step.
- **PR 3, entry on the server (done, #96):** the `{:keys, keys}` intent
  (`EditorSupport.KeysPlayed`, with `parse/1` for the browser's
  `play_keys` params) is handled by `EditorLive`: one `KeyEntry` edit at
  the cursor (else the start), the cursor following; ignored in Play mode.
  The length rule is `PaletteState.midi_length`, the user's preference to
  start with, which PR 4's menu changes for the session
  (`KeyEntry.entry_length/3`).
- **PR 4, Web MIDI in the browser (done, #97; not yet tried on hardware):** `webmidi` 3.3.1;
  `Editor.MidiMenu` beside the Sheet button, hidden without Web MIDI: the
  switch and the keyboard picker (both remembered in the browser), a
  connection light, and the length rule for the session (disabled in Play
  mode). Its hook sounds each key, gathers chords in 50 ms, and sends
  `play_keys` in Edit mode (after the window, or on release with
  `held_ms`); the component parses them into the `{:keys, _}` intent.
- **PR 5, the cheat sheet (in review):** "MIDI menu, beside Sheet" and
  "play a MIDI keyboard" under Placing (with a `:midi_entry` diagram: a
  note, a chord, the cursor after them), and Play mode's "keys only
  sound" under Playback; a user-guide topic in `plans/draw-music-plan.md`;
  8.23 and 8.24 marked done in the Phase 8 ledger.
