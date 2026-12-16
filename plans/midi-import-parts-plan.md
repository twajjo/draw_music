# MIDI Import, a Part per Track: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Plain MIDI files import as one part per track (or per channel), with two-hand piano tracks merged into one grand part, after splitting `midi_codec.ex` into writer and reader modules.

**Architecture:** `DrawMusic.MidiCodec` becomes a thin facade over `MidiCodec.Writer` (export) and `MidiCodec.Reader` (import), sharing values in `MidiCodec.Format`. A new `MidiCodec.TrackParts` turns tracks into `{%Part{}, [{staff, notes}]}`. `Reader.convert` voices each part's notes with `Voicing.entries(notes, staff, sf, part.id)` and builds the score with those parts.

**Tech Stack:** Elixir, `ExMidi.MidiFile`.

**Spec:** `plans/midi-import-parts-design.md`

## PRs
- **14a:** Task 1.
- **14b:** Task 2.

Each PR gets a fresh reviewer before its push, and is pushed on the user's OK only after the one before it has merged.

## Global Constraints
- Function groups: public, then callbacks, then private, each alphabetical. Every public function has a `@spec`. An assigned fn is written multiline. Quantities carry their unit in their names. Structs, not naked maps, for fixed shapes. No module over about 500 lines.
- Files with embedded JSON import exactly as before.
- `MidiCodec.export/1` and `MidiCodec.import/2` keep their signatures. Nothing outside `lib/draw_music/midi_codec*` changes in 14a.

## Review Focus
1. **The conductor's name as a part name:** in format 1, the first track's name is the piece's name and must not name a part. Task 2 test, "track names become part names".
2. **The lower track first:** two same-program tracks with the lower one first don't merge, so one hand never ends up on the wrong staff. Task 2 test.
3. **A channel reused across tracks:** two tracks on channel 0 with different programs stay two parts (grouping is by track, then by channel). Task 2 test, "a part per track".
4. **More than 16 tracks:** a seventeenth track's notes join the sixteenth part, and none are lost. Task 2 test.
5. **A track with only drums or only meta events** makes no part. Task 2 test, "drums are skipped".

---

### Task 1: Split the codec (PR 14a)

**Files:**
- Create:
  - `lib/draw_music/midi_codec/format.ex`
  - `lib/draw_music/midi_codec/writer.ex`
  - `lib/draw_music/midi_codec/reader.ex`
- Modify: `lib/draw_music/midi_codec.ex`
- Test: `test/draw_music/midi_codec_test.exs` (unchanged; it must still pass)

**Interfaces:**
- **`Format`:** `ppq/0`, `percussion_channel/0` (9), `signature/0` (`<<0x7D, "DRAWMUSIC", 1>>`), `mode_byte/1`, and `mode_of_byte/1` if the reader needs it. Each has a `@spec`.
- **`Writer.export(Version.t()) :: {:ok, binary()} | {:error, term()}`:** the current `export/1` and its private functions (`conductor_track`, `part_*`, `payload`, `tempo_events`, `tempo_steps`, `time_signature`, `track`, `write`, `log2`).
- **`Reader.import(Path.t(), String.t()) :: {:ok, Import.t()} | {:error, term()}`:** the current `import/2` and the rest.
- **`MidiCodec.export/1` and `MidiCodec.import/2`** delegate (`defdelegate`). The moduledoc keeps the format overview. Each sub-module's moduledoc takes its own half.

- [ ] **Step 1:** Move the code. Change no behaviour or names, except where an attribute moves into `Format`.
- [ ] **Step 2:** Run `mix test test/draw_music/midi_codec_test.exs test/draw_music_web/live/library_import_test.exs test/draw_music_web/components/live/import_dialog_test.exs`. Expected: all pass.
- [ ] **Step 3:** Run `mix precommit`. Expected: green, and every new module under 500 lines. Commit "Split the MIDI codec into writer and reader (parts and arrangements, PR 14a)".

### Task 2: A part per track (PR 14b)

**Files:**
- Create: `lib/draw_music/midi_codec/track_parts.ex`
- Modify: `lib/draw_music/midi_codec/reader.ex`
  - `convert`: build the parts and their entries from `TrackParts.parts/3`.
  - Drop `assign_staves`.
- Modify: `lib/draw_music/midi_codec.ex` (the moduledoc's import paragraph)
- Test: `test/draw_music/midi_codec/track_parts_test.exs`, plus one end-to-end test in `test/draw_music/midi_codec_test.exs`
- Status: `plans/parts-arrangements.md`

**Interfaces:**
- **`TrackParts.parts(tracks, division, conductor_name) :: [{Part.t(), [{Part.staff_kind(), [note]}]}]`**
  - `tracks` are absolute-tick event lists (as `Reader` builds them).
  - A note is `{midi, start, ticks}`, in our ticks (from `Reader`'s `played_notes` logic, moved here).
- **Rules (from the spec):**
  - group by track, then by channel;
  - drums dropped;
  - empty groups dropped;
  - the first program change on the channel, or 0 if none;
  - `Part.new(program)`, its name being the track's name unless it is empty or equals `conductor_name`;
  - a grand part splits at `Pitch.middle_c()`;
  - neighbouring same-program groups with the first's average pitch higher merge into `%{Part.grand(program) | ...}`, its name the instrument's;
  - past 16 parts, the extras' notes join the sixteenth.

- [ ] **Step 1:** Write the tests in `track_parts_test.exs`, using event lists built in the test.
  - "a part per track":
    - a flute track (program 73, C5 and D5) and a piano track (program 0, E4 and C3) give `[{Flute treble, treble: [C5, D5]}, {grand piano, treble: [E4], bass: [C3]}]`;
    - both tracks on channel 0 still give two parts.
  - "track names become part names": a track named "Solo" gives a part named "Solo"; a track named like the conductor takes the instrument's name.
  - "a format 0 track splits by channel": one track with channels 0 (program 73) and 1 (program 42) gives two parts, Flute and Cello. The Cello is on bass.
  - "two hands merge into one grand part":
    - "Treble" (program 0, C5) and "Bass" (program 0, C3) give one grand Acoustic Grand Piano part, `[treble: [C5], bass: [C3]]`;
    - with the lower track first, they stay two parts.
  - "drums are skipped": a channel-9-only track and a meta-only track give no parts.
  - "seventeen tracks give sixteen parts": the sixteenth part has the notes of tracks 16 and 17.
- [ ] **Step 2:** Run `mix test test/draw_music/midi_codec/track_parts_test.exs`. Expected: FAIL (module missing).
- [ ] **Step 3:** Implement `TrackParts`, and wire it into `Reader.convert`. The score gets `parts:`, and each entry gets its part's id.
- [ ] **Step 4:** Add an end-to-end test to `midi_codec_test.exs`, "a plain file imports a part per track": write a flute track and a piano track with `MidiFile.write`, import the file, and check that the version's `score.parts` are Flute (treble) and Acoustic Grand Piano (grand), with each note's `part_id` on its own part. Then run `mix test test/draw_music/midi_codec_test.exs test/draw_music/midi_codec/track_parts_test.exs`. Expected: all pass. The existing "plain MIDI files" tests may need their expectations changed where they assumed one grand part; record each change as a ruling.
- [ ] **Step 5:** Run `mix precommit`. Expected: green. Add PR 14 to the Status in `plans/parts-arrangements.md`, and commit "MIDI import makes a part per track (parts and arrangements, PR 14b)".
