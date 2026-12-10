# The parts dialog (Phase 9, PR 10): design

Agreed with the user on 2026-12-09. Part of `plans/parts-arrangements.md`
(milestone D, PR 10). Ranges per part, deferred there from PR 5, are
decided here too.

## Intent

A version can be scored for several parts (flute, viola and piano), but
today the parts can only be made by a seed script. PR 10 lets the user
make and change them in the editor: add, remove, reorder, rename,
re-instrument and re-layout parts. It also makes the design's rule real:
a version's key and parts are fixed once saved, so a change of parts
saves only as a new version (or a new composition).

## Goals

- A **parts dialog** in the editor, next to Score settings: the parts top
  to bottom, each with name, short name, instrument and staff layout; add,
  remove, reorder (drag), and change any field.
- **Apply** turns the working list into one undoable edit of the score, or
  is refused with the reason. **Cancel** (Esc, a click outside) drops it.
- **Ranges per part, refused.** Each instrument has a range, written as it
  sounds (concert pitch). Placing, dragging, pasting, ↑/↓, transposing and
  any other edit that would put a note outside its part's range is
  refused, as A0–C8 is refused today.
- **The generation rule at save time.** While the parts' instrumentation
  (instruments and layouts in order, `Part.signature/1`) differs from the
  saved version's, plain Save is held back: only "Save as new version" and
  "Save as new composition…" save. Renaming a part changes no signature,
  so plain Save still works. The server refuses it too.
- **The header** names the arrangement: "For Flute, Viola and Piano"
  (`Arrangement.name/1` of the score's parts).

## Non-goals

- Moving notes between parts (an open question in the parts plan).
- Per-part playback instruments (PR 12), MIDI per part (PRs 13–14), mute
  and solo (PR 15), percussion (PR 16: the percussion layout is not
  offered in the dialog).
- Making key changes follow the save-time rule; they still save at once.

## Anti-goals

- A part holding notes its instrument can't play.
- Two places that set the same thing (settings never conflict): once the
  dialog sets instruments, Score settings and the transport don't.
- A dialog wired to the LiveView's handlers: it is a standalone
  LiveComponent that reports only `{:parts, parts}` and `:close`.

## Approaches considered

1. **A dialog with Apply (chosen).** A working list edited in the dialog,
   applied in one go: one undo step, one whole check (ranges), and the
   same pattern as Score settings.
2. Each change applied at once: livelier, but many undo steps, and a
   refusal can strike in the middle of a swap (flute → viola in two steps).
3. Editing on the score (part names in the margin): most direct, but much
   new browser code, and a dialog is still needed to add parts.

## Decided

- **When a parts change takes effect:** at Apply, on the working score,
  undoable; it becomes a new version only when saved (B).
- **Out-of-range notes are refused.** Ranges are the usual orchestration
  ranges (sounding pitch).
- **A re-instrument (or re-layout) that leaves any note out of its part's
  range is refused whole**, naming how many notes and where: "12 notes lie
  outside the flute's range (C4–C7), in bars 3–9". No octave shifting.

## Proposed by Claude, not objected to

- Score settings loses its Instrument field; the parts dialog sets each
  part's instrument.
- Removing a part that has notes asks first; its notes and rests go with
  it (undo brings them back).
- Changing a grand part to one staff moves the dropped staff's notes onto
  the remaining staff at the same pitch (ledger lines as needed). A note
  that meets the other staff's music takes a free voice, as staff
  crossing does (`StaffCrossing`); if none is free, the Apply is refused.
  One staff to grand: the notes stay on the staff of their kind (a treble
  part's on the treble). Between single staves (treble → alto) the notes
  keep their pitch and move to the new kind.
- The transport's "Set as version instrument" goes: with parts it would be
  a parts change from the wrong place. The transport's instrument stays a
  temporary listening choice until PR 12.

## Calls left to the builder (made here, check them)

- **Instrument catalog:** `DrawMusic.Music.Instruments`, one entry per GM
  program (beside `DrawMusic.Samples`' names and families): range (lowest
  and highest MIDI note, sounding), default layout and short name. Pianos,
  harps and mallets: grand or wide ranges; strings by their usual
  clef (violin treble, viola alto, cello bass, contrabass bass);
  guitars treble 8vb; voices by part (tenor treble 8vb). Sound effects
  and synths without a real range keep A0–C8.
- **Range checks:** where `Pitch.playable?/2` is checked today
  (`Editing.Rebuild`, `Transpose`), the note's part's range is checked
  instead. `Note`'s changeset keeps A0–C8 as the outer bound.
- **New part defaults:** the instrument's name, short name and layout; a
  name already used gets " 2", " 3". At most 16 parts. A score always
  keeps at least one part (the last can't be removed).
- **Apply's domain function:** `DrawMusic.Music.Editing.Parts.apply/2`
  (score, new parts) → `{:ok, score}` or a tagged error
  (`{:out_of_range, count, bars}`, `{:no_free_voice, bars}`). Parts are
  matched by id: a missing id is removed, a new id added, an order change
  only reorders. Fillers are refilled afterwards. Applied through
  `Session.edit`, so it is undoable like any edit.
- **Saving:** the score's parts are the truth. `Version.changeset` stops
  overwriting a one-grand-part score from the instrument; the version's
  `instrument` is set from the first part (playback until PR 12).
  `save_version/3` refuses a signature change (`{:error, changeset}` with
  a clear message); `save_new_version` and the key change go through
  `save_in_arrangement/5` with the score's parts.
- **Save while the parts changed:** the Save button reads "Save as new
  version" (on the draft it is already "save as new composition"), so
  there is never a dead button.
- **The note menu's "Put on the treble/bass staff"** is hidden for notes of
  one-staff parts (left over from PR 9).
- **Help:** the cheat sheet gains the parts dialog and the range rule.

## PRs (each about 10 files or fewer)

1. **10a, the instrument catalog:** `Music.Instruments` and its tests.
2. **10b, ranges per part:** edits refused outside the part's range.
3. **10c, applying parts:** `Editing.Parts.apply/2` (remove, add,
   reorder, rename, re-instrument, re-layout, range check).
4. **10d, saving by parts:** the changeset, `save_version` refusal, new
   versions and key changes with the score's parts; the save menu's rule.
5. **10e, the dialog:** the LiveComponent, its button, the editor applying
   `{:parts, parts}`.
6. **10f, the rest of the UI:** Score settings without Instrument, the
   header's arrangement name, the transport without "Set as version
   instrument", the note menu, the cheat sheet.
