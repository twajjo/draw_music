# MIDI export, a track per part (parts and arrangements, PR 13)

Approved: 2026-12-13. Plan: `plans/parts-arrangements.md`, milestone E.

## Intent
A score with several parts exports as a MIDI file where each part is its
own track, on its own instrument, so other programs (DAWs, notation apps)
see the flute and the piano apart. Today export writes two fixed tracks,
"Treble" and "Bass", both on the version's old single instrument, with
every part's notes mixed into them.

## Goals
- One track per part, in score order. Each track is named after the part
  (the full name), carries the part's GM program change at tick 0, and
  holds all of that part's notes, both staves of a two-staff part
  included.
- Channels 1, 2, … in score order, skipping channel 10 (General MIDI's
  drums).
- The conductor track (name, credits, tempos, time and key, the embedded
  JSON) is unchanged, so files made here still re-import exactly.

## Non-goals
- Import by track (PR 14).
- "Hear all parts as" affects nothing in an export: it's for listening only.
- Percussion parts (PR 16).

## Approaches
- **A. One track per part, both staves of a two-staff part together
  (chosen by the user).** This matches "a track per part" and MuseScore
  and Sibelius. The staves come back from the embedded JSON, or from
  middle C for files made elsewhere.
- B. Two tracks for a two-staff part (right hand, left hand). Rejected:
  it isn't one track per part, and PR 14's import would have to pair the
  tracks again.

## Calls left to the builder (made here)
- **A sixteenth part** (parts are capped at 16; 15 channels are left once
  10 is skipped) shares channel 16 with the fifteenth. Both then play the
  sixteenth's program in other programs. This is a known limit, noted in
  the moduledoc.
- **Notes with no part** (none should remain after `Score.with_parts/2`)
  go on the first part's track.
- **A score with no parts** writes one track named after its instrument
  (`Score.instrument/1`), on channel 1.
- `Version.instrument` is no longer read by export.
- **Velocities and note ordering** stay as today.

## Checks
- Tests on the written file (`ExMidi.MidiFile.read`), for a flute and
  piano score:
  - a conductor plus two tracks, named "Flute" and "Acoustic Grand Piano" (the parts' names);
  - program changes 73 and 0, on channels 0 and 1;
  - the flute's notes only on its track, and both of the piano's staves
    on its track.
- Channel 10 is skipped: the tenth part is on channel index 10, not 9.
- The re-import test stays green.
