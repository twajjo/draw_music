# MIDI import, a part per track (parts and arrangements, PR 14)

Approved: 2026-12-14. Plan: `plans/parts-arrangements.md`, milestone E.

## Intent
A MIDI file from another program, for example a flute and piano piece
from MuseScore or a DAW, imports as the parts it was written for. Today
every note goes into one grand-staff part on the file's first program:
the first two tracks become treble and bass, and the rest is split at
middle C.

Files made here are unchanged: they come back exactly from their embedded
JSON.

## Goals
- **A part per track.** Each track with notes (drums aside) becomes a part
  (`Part.new(program)`) on the track's first program change, 0 if it has
  none. The part takes the instrument's usual layout: flute on treble,
  cello on bass, piano on a grand staff.
  - Its name is the track's name when the track has one, and the
    instrument's name otherwise.
  - A grand part's notes are split at middle C.
  - A one-staff part's notes all go on its staff.
- **Format 0 files, or any track holding several channels,** split by
  channel: each channel is a part.
- **Two hands make one part.** Two neighbouring tracks with the same
  program, the first sounding higher than the second (by average pitch),
  merge into one grand part: the first track on treble, the second on
  bass. The merged part takes the instrument's name. This also restores
  the staves of exports made here before PR 13 (tracks named "Treble"
  and "Bass").
- **Drums** (channel 10) are still skipped, until PR 16.
- **The import lands in its parts' arrangement.** `Library.import_score/4`
  already takes `score.parts`.

## Non-goals
- Files with embedded JSON: unchanged.
- Instrument ranges are not enforced on import: the file's notes are kept
  as written.
- Per-part playback settings (PR 15).

## Approaches
- **A. A part per track, with channels splitting a track (chosen).** The
  usual MIDI layout maps one to one.
- B. A part per channel only, across tracks. Rejected: format 1 files
  often reuse a channel across tracks, so different instruments would
  merge.
- C. Keep one grand part, only taking the first program. Rejected: it
  doesn't import parts.

## Calls left to the builder (made here)
- **More than 16 parts:** the extras join the sixteenth part (parts are
  capped at 16). Their notes go on its staves.
- **Merge order:** the two-hands merge runs before the cap.
- **A track with no program change** gets 0 (piano). A program change
  arriving after the first note still counts: the first program change
  on the channel wins.
- **Generic track names** (an empty name, or the conductor's name, i.e.
  the composition name in format 1) aren't used as part names.
- **`version.instrument`** stays the first program, as today. It is only
  the listening default.

## The split (14a, before the feature)
`midi_codec.ex` is about 600 lines, so before the feature it is split, a
mechanical move with no change in behaviour:
- `DrawMusic.MidiCodec` keeps the public `export/1` and `import/2` and the
  moduledoc's overview.
- `DrawMusic.MidiCodec.Writer` holds export.
- `DrawMusic.MidiCodec.Reader` holds import.
- `DrawMusic.MidiCodec.Format` holds the values both sides share (the
  sequencer-specific signature, the drum channel, the mode bytes, ppq).

14b then adds `DrawMusic.MidiCodec.TrackParts`, which turns tracks into
parts and their notes. `Reader` uses it.

## Checks
- **14a:** every existing MIDI test passes unchanged.
- **14b:** tests on written files (`ExMidi.MidiFile.write`), for:
  - a flute track and a piano track: a Flute part with every note on
    treble, and a grand Piano part split at middle C;
  - track names becoming part names;
  - a format 0 file with two channels giving two parts;
  - a "Treble"/"Bass" pair with the same program merging into one grand
    part;
  - two same-program tracks in the wrong order (the lower first) staying
    two parts;
  - drums skipped;
  - seventeen tracks giving sixteen parts.
