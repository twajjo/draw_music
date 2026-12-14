# One instrument per part in playback (parts and arrangements, PR 12)

Approved approach: 2026-12-13. Plan: `plans/parts-arrangements.md`, milestone E.

## Intent
Each part sounds on its own instrument when the score plays: a flute part
on the flute, the piano part on the piano. Today everything plays on one
instrument (the first part's, or the one the transport picks for
listening).

## Goals
- Playback, Play mode's click-to-hear (audition), the tones while placing
  or dragging a note, and MIDI keys each sound on their part's instrument.
- The transport's instrument menu becomes **Hear all parts as**. It starts
  on **Each part's own**. Picking an instrument plays every part on it.
  It is for listening only: it never touches the score, the extras or
  `dirty?` (instruments are set only in Parts), and lasts until the editor
  closes, as today.

## Non-goals
- Mute, solo, volume and a per-part "Hear as" (PR 15).
- MIDI export and import per part (PRs 13 and 14).

## Approaches
1. **One audio engine, one player per instrument (chosen).** Each
   playback event names its part. The server sends a table of each part's
   instrument source, with "Hear all parts as" already applied. The engine
   loads each distinct source once and plays each event on its part's
   player. There is still one clock, so pause, loop, the skips and the
   playhead are unchanged.
2. **One engine per part.** Rejected: several clocks would drift, and
   pause, loop and the skips would have to be kept in step across them.
3. **Events carry a GM program instead of a part.** Rejected: the
   single-note sounds know the part, not the program, so the browser needs
   the part table anyway.

## Design
- `PlaybackEvent` gains `part_id`, from the note's part.
- The transport sends `data-instruments`: `%{parts: %{part_id => InstrumentSource},
  first: part_id}`. With "Hear all parts as" set to a program, every part maps
  to that program's source.
- `audio.js`:
  - `load(table)` keeps a player per distinct source (kind, url and
    program), loading those it doesn't have yet. A source no longer used
    is disposed when no span is playing.
  - Playback, `audition` and `preview` pick the player by the event's
    part. An unknown part uses the first part's player.
  - A player still loading sounds on the synth for that Play, as the
    single instrument does today.
  - Stop and pause silence every player.
- Playback state `loading` lasts while any source loads. A source that
  falls back to the synth flashes once, with that instrument's name, as
  today.
- The menu's options: "Each part's own", then the GM list. The old rule
  that playback follows the first part's instrument is dropped: "Each
  part's own" follows the parts by itself.

## PRs
- **12a:** `PlaybackEvent.part_id`, the transport's table and menu, and the
  engine's players per source. Audition comes with it, since it plays the
  same events.
- **12b:** the placing and drag tones (the staff under the pointer names
  its part, `"<part id>:<kind>"`), and MIDI keys (MidiMenu's
  `data-part`, the part chosen under "Into part"), each through
  `preview(midis, seconds, partId)`.

## Left to the builder
- How the engine names a source in its player map.
- The menu's wording past "Hear all parts as" and "Each part's own".
- The help: update the transport's instrument entry (cheat-sheet per
  feature).

## Checks
- Server tests: events carry their part; the table maps each part to its
  own source, or to the "Hear all parts as" one; the menu round-trips.
- In the browser (the user): a flute and piano score plays each on its
  own sound; "Hear all parts as" Piano plays both on the piano; pause,
  loop and the skips still work.
