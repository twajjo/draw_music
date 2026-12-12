# MIDI entry into a chosen part (PR 11 of parts and arrangements)

Approved by the user on 2026-12-11 ("use the menu as designed").

## Intent
On a score of several parts, the notes played on a MIDI keyboard go into
a part the user chooses, not always into the first. This is step entry as
today: each key or chord goes in at the cursor.

## Today
`KeyEntry.edit/5` places at a `PlacementTarget` with no `part_id`, which
means the first part. Keys from middle C (MIDI 60) up go on the treble
staff, and the rest on the bass. With a one-staff first part (a flute),
every key below middle C asks for a bass staff the part doesn't have, and
the placement is refused.

## Design
- **The MIDI capture menu gains "Into part"**, a select of the score's
  parts by name, top to bottom.
  - It starts on the **default part**: the first part with a grand-staff
    layout (piano, harpsichord, ...), else the first part.
  - The choice lasts for the editing session, like Length, and isn't
    saved with the score.
  - If the chosen part is removed (parts dialog, Undo), entry goes back
    to the default.
  - The first keys played pin the default as the choice, so adding a
    part later (say a piano to a flute score) never moves entry under
    the player (decided after review, 2026-12-11).
  - The choice shows inside the dropdown only. The MIDI capture button's
    label never changes, so its width can't move Sheet or help (buttons
    never move).
- **Where the keys go in the chosen part:**
  - A **two-staff part** keeps the split at middle C: treble from C4 up,
    bass below. Each staff's keys make one chord.
  - A **one-staff part** takes every key onto its own staff, as one
    chord.
  - A **rest** (palette on rests) goes on the part's top staff.
- **Range:** a key outside the part's usual range refuses the whole chord
  with the usual notice (`Messages.refused/1`), so nothing is half-entered.
  Placing already checks the range.
- Insert and Overlay, measure locks, the length rule and moving the
  cursor on all work as today.

## Approaches
- **Chosen in the menu (picked):** explicit and fixed, matching the
  user's preference that nothing changes under them. It was decided when
  parts were planned.
- **Following the part last clicked or selected:** quicker when hopping
  between parts, as most notation programs do, but the target changes as
  the user clicks around. Not chosen.

## Not in this PR
- **Real-time recording with a metronome:** play along with a click after
  a count-in, with notes landing where they fall in time. The user asked
  for it on 2026-12-11. It is its own project, to be designed after this
  PR.
- One instrument per part in playback (PR 12). Keys still sound on the
  playback instrument.

## Left to the builder
- Where the choice is kept. The user's call is "the editing session";
  `PaletteState` beside `midi_length` is the natural place.
- How the menu learns the parts: an attr from the editor.
- The tests, and the help text: the MIDI capture entry gains "Into part".
