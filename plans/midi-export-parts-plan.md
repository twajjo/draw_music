# MIDI Export, a Track per Part: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** MIDI export writes one named track per part, each on its own channel with the part's GM program, in place of the fixed Treble and Bass tracks.

**Architecture:** `MidiCodec.export/1` groups `Playback.sounds/2` by `part_id` and writes a track per part of `score.parts`. Channels are assigned in score order, skipping 9 (channel 10). The conductor track and the embedded JSON are untouched.

**Tech Stack:** Elixir, `ExMidi.MidiFile`.

**Spec:** `plans/midi-export-parts-design.md`

## PR
One PR (PR 13). A fresh reviewer checks it before the push; the push goes up on the user's OK.

## Global Constraints
- Function groups: public, then private, each alphabetical. Every public function has a `@spec`. An assigned fn is written multiline. Quantities carry their unit in their names. A comment explains each module attribute's value.
- Files made here re-import exactly (the conductor track's JSON is unchanged).
- "Hear all parts as" never reaches export.

## Review Focus
1. **The tenth part:** it must not land on channel index 9 (drums in other players). Task 1 test.
2. **Sixteen parts:** the sixteenth shares channel index 15 with the fifteenth; there must be no channel 16 or more, which would be an invalid MIDI byte. Task 1 test.
3. **Notes with `part_id: nil`:** they go on the first part's track, not dropped. Task 1 test.
4. **A score with no parts:** one track, named after `Score.instrument/1`'s instrument. Task 1 test.
5. **A two-staff part:** both staves' notes are on its one track. Task 1 test.

---

### Task 1: A track per part (PR 13)

**Files:**
- Modify `lib/draw_music/midi_codec.ex`:
  - In `export/1`, replace the two `staff_track/4` calls with `part_tracks(score, sounds)`.
  - `staff_track/4` becomes `part_track(name, channel, program, sounds)`.
  - Add `part_channels/1`, which gives channel indices in score order, skipping 9 and capped at 15.
  - Update the moduledoc's Export paragraph, the sixteenth-part limit included.
- Test: `test/draw_music/midi_codec_test.exs`, a new `describe "export by part"`.

**Interfaces:**
- Consumes: `Playback.sounds/2` (`%Sound{part_id, midi, start, ticks}`), `Score.parts`, `Part.name`, `Part.instrument`, `Score.instrument/1`, and `DrawMusic.Samples.instrument!/1` for the name of a score with no parts.
- Produces: nothing new in the public API. `export/1` keeps its signature.

- [ ] **Step 1:** Write the tests. A helper reads a file's tracks as `{name, [{channel, program}], [{channel, midi}]}`, from `MidiFile.read/1` on the exported binary.
  - "each part is its own named track, on its own channel and instrument": a flute (73) part with C5, and a piano (grand, 0) part with E4 treble and C3 bass. The tracks after the conductor are `{"Flute", [{0, 73}], [{0, 72}]}` and `{"Acoustic Grand Piano", [{1, 0}], [{1, 64}, {1, 48}]}` (the note order sorted in the assertion).
  - "channel 10 is left for drums": ten one-note parts give channels `[0..8, 10]`.
  - "a sixteenth part shares the last channel": sixteen parts give channels `[0..8, 10..15, 15]`.
  - "notes with no part go on the first part's track": a note with `part_id: nil` lands in the first track.
  - "a score with no parts writes one track": `parts: []` gives one track named "Acoustic Grand Piano" on channel 0, program 0.
- [ ] **Step 2:** Run `mix test test/draw_music/midi_codec_test.exs`. Expected: the new tests FAIL (the tracks are named "Treble" and "Bass").
- [ ] **Step 3:** Implement it.
- [ ] **Step 4:** Run `mix test test/draw_music/midi_codec_test.exs`. Expected: all pass, re-import included.
- [ ] **Step 5:** Run `mix precommit`. Expected: green. Then add PR 13 to the Status in `plans/parts-arrangements.md`, and commit "MIDI export writes a track per part (parts and arrangements, PR 13)".
