# Locked measures: keep time-shifting edits inside chosen measures

Asked for on 2026-11-14 while reviewing the staff work.

## What happens today
In **Insert** mode, edits that take or give back time move all the later
music on that staff, to the end of the piece:
- placing a note or rest pushes everything after it on that staff later
  (`EditorPlacement.make_room` → `Editing.insert_time`), adding measures at
  the end if needed;
- lengthening a note or rest (a longer value, or a dot, from the palette or the
  right-click menu) pushes the later music later the same way;
- deleting pulls everything after it on that staff earlier (`Editing.delete`).

In **Overlay** mode nothing moves: a placement types over what's there, and a
deletion leaves rests. So today the choice is "the whole rest of the staff
moves" or "nothing moves".

## What's wanted
A **lock** beside each measure's **+** and **−** buttons. Locked measures form
one run of neighbouring measures (one or more). While measures are locked,
the time-shifting edits move music only within them, so the rest of the
piece stays exactly where it is.

## Proposed behaviour (to confirm, see the questions)
- **Choosing:**
  - clicking a measure's lock locks it;
  - clicking the lock of a measure next to the run adds it to the run;
  - clicking a lock elsewhere starts a new run there;
  - clicking a locked measure's lock unlocks it, but only at either end of
    the run, so the run stays one piece;
  - an "Unlock all" control appears while any measure is locked.
- **Inside the run (Insert mode):**
  - **placing or lengthening** pushes the later music within the run later.
    Music pushed past the run's last barline is refused ("Not enough room in
    the locked measures"), and the edit doesn't happen;
  - **deleting or shortening** pulls the later music within the run earlier,
    and the time freed at the run's end becomes rests. Music after the run
    doesn't move.
- **Outside the run:** edits work as today. Alternatively, they're refused
  while a run is locked; see question 3.
- **Drawing:** locked measures are tinted, with a closed lock, so the run is
  clear. Their + and − stay available.
- **Overlay mode** is unchanged: it never moves anything anyway.
- **After the run's last item:** the space after a bar's last note or rest
  belongs to the next bar (like a text cursor, both modes act on what is to
  its right). After the run's last bar there is no next bar to affect, so a
  click there is refused with a message, in Insert and Overlay alike.

## Decided (2026-11-14)
- **The lock belongs to the editing session only.** It isn't saved with the
  version, and it's gone when the editor is closed.
- **Edits in other measures work as today** while a run is locked.
- **Staves follow today's shifting rules.** Today an edit shifts only the
  staff being edited, so inside a locked run only that staff's music moves,
  and only within the run. The other staff never moves, as now.

- **When an edit inside the run needs more room than the run has**, either
  behaviour can be chosen, **by right-clicking a lock** (a small menu on the
  locked run):
  - **Refuse** (the default): the edit doesn't happen, with a message ("Not
    enough room in the locked measures");
  - **Drop the overflow**: the music pushed past the run's last barline is
    removed (cut at the barline if it straddles it), and the run's end is
    filled.

  Like the lock itself, the choice lasts for the editing session only. The
  same menu also offers "Unlock all".

## How it would be built (outline)
- The run as editor state: `{first, last}` measure indexes, or none. Held by
  the editor (later, `Editor.ScoreCanvas`).
- `Editing.insert_time` and `Editing.delete` (and the lengthening in
  `EditorCommands`) take an optional window `{from_tick, to_tick}`. Inside it,
  they shift only the entries in the window, and refuse with `:locked_full` if
  anything would cross its end.
- The measure controls (`EditorComponents.measure_controls`) get the lock
  button and the tint; `/help` gets the lock.
- Tests: rippling stays inside the run, a full run refuses, music after the run
  doesn't move, and choosing keeps the run one piece.

## When
After the open staff and reading-aids work, and before or after 11b/11c, as
you prefer. 11b moves the measure controls into `Editor.ScoreCanvas`, so
doing locks after 11b avoids building them twice.

## Re-checked against the code (2026-11-28)

The design above stands. What has changed since it was written:

- **The time-shifting edits today** are `Editing.insert_time/5` (placing
  in Insert, lengthening, Insert paste, MIDI entry through
  `EditorSupport.Placing`) and `Editing.delete/3` (deleting and cutting in
  Insert). Shortening doesn't pull music back today; it leaves rests, and
  stays that way. The callers live in `EditorSupport.Placing` and
  `EditorSupport.Commands` (no longer `EditorPlacement`/`EditorCommands`),
  and pass an `insert?` flag.
- **The lock is editing state, like the cursor:** it goes in
  `DrawMusic.Music.Session` (a `lock` field holding a
  `DrawMusic.Music.MeasureLock`: the run `{first, last}` and the overflow
  rule), so every component that has the session can see it, and undo
  leaves it alone. Adding or deleting bars moves or shrinks the run.
- **The measure controls** are drawn by `EditorComponents` from
  `BarControl` positions, inside `Editor.ScoreCanvas` (11b is done), so the
  lock is built once, there.

## PRs

1. **`MeasureLock`, pure:** the run and the overflow rule; choosing
   (lock, extend at either end, start a new run elsewhere, unlock only at
   an end, unlock all); the run kept right when bars are added or deleted;
   its window in ticks. Tests.
2. **The window in the edits:** `insert_time` and `delete` take an
   optional window: inside it only music within the window moves, and
   what would cross its end is refused (`:locked_full`) or dropped (cut at
   the barline), as the rule says; the time freed by a delete is filled
   with rests at the window's end. Tests.
3. **The editor uses it:** `Session.lock`, kept across edits and undo and
   moved with added or deleted bars; the Insert edits in `Placing` and
   `Commands` (and so MIDI entry) pass the window when the edit starts in
   the run; a click after the run's last bar is refused; the messages.
   Tests through the editor.
4. **The controls:** a lock button beside each bar's ⊕/⊖, the locked bars
   tinted with a closed lock, and the lock's right-click menu (Refuse /
   Drop the overflow, Unlock all). Tests.
5. **The cheat sheet:** the lock, its menu, and a diagram; a user-guide
   topic.

## Decided (2026-11-28): a locked run is a wall both ways

No music moves into, out of, or through a locked run.
- **Inside the run:** Insert edits shift music only within it (as above).
- **← / →:** a selection inside the run stays inside (a move past its edge
  is refused, with a message); a selection outside can't move into it.
- **Insert edits before the run:** the push stops at the run's first bar
  line; music that would cross into the run is refused or dropped by the
  run's overflow rule. The run's music never moves.
- **Edits after the run:** as today, to the end of the piece.

This narrows "edits in other measures work as today" (2026-11-14): it
still holds after the run, but before it the run is the end of the line.

So the window an Insert edit gets is the stretch it starts in: the run
itself, the music before the run (up to its first bar line), or the music
after it (to the end of the piece, no limit). PR 2 takes a window with an
end; PR 3 picks the window from where the edit starts, and gives ← / →
the same limits.

## Status

- **PR 1, `MeasureLock` (done, #99):** `DrawMusic.Music.MeasureLock`
  (`first`, `last`, `overflow`): `toggle/2`, `locked?/2`,
  `set_overflow/2`, `measure_inserted/2`, `measure_deleted/2`, `window/2`
  and `window_at/3` (the run, up to it, or no limit). Nothing uses it yet.
- **PR 2, the wall in the edits (done, #100):** `DrawMusic.Music.Wall`
  (`at_tick`, `overflow`); `Editing.insert_time/6` and `Editing.delete/4`
  take an optional wall: only music before it moves; what would cross it
  is refused (`:locked_full`, a new reason) or dropped (cut at the wall,
  untied); the time a delete frees before it is rests. Without a wall,
  nothing changes. Only the run's far edge needs a wall (an edit starting
  in the run never moves music before the edit), so `window_at/3`'s
  `from_tick` is for PR 3's ← / → limits.
- **PR 3 is split in two.** Measures have ids that every edit, bar
  insertion and deletion, and undo keep, so the lock is kept as its
  measures' ids: it follows them with no bookkeeping, and PR 1's
  `measure_inserted/2` and `measure_deleted/2` go.
- **PR 3a, the lock in the session (done, #101):** `MeasureLock` by ids
  (`run/2`, `toggle/3`, `locked?/3`, `window/3`, `window_at/4`, and
  `wall_at/4` giving the `Wall` for an edit); `Session.lock`, with
  `lock_measure/2`, `set_lock_overflow/2`, `unlock_all/1`, `wall_at/2`.
- **PR 3b, the editor's Insert edits (done, #102):** `Session.edit/2`
  also takes three-argument edits, `(score, ctx, lock)`, and passes the
  session's lock (`Session.apply_edit/4` runs either kind, for tests). The
  edits that move music in time take it and stop at the wall where they
  start: placing (`Placing.place/6`, `place_pitches/7`, so MIDI entry
  too), deleting and cutting, pasting and lengthening in `Commands`. A
  refusal says "Not enough room: that would push music past locked
  measures". Edits that don't move time stay two-argument.
- **PR 3c, ← / → (done, #103):** `Commands.step/2` wraps `Editing.step/4`
  as a lock-taking edit: the selection must end up inside the stretch it
  started in (`MeasureLock.bounds_at/4`: before the run, the run, or after
  it), else `:locked_edge` ("Locked measures keep their music in, and other
  music out").
- **The click after the run's last bar: no special rule** (dropped
  2026-11-28). With the run a wall, that space belongs to the bar after the
  run, outside it, so the click acts there as it would without a lock; the
  2026-11-14 idea of refusing it predates the wall.
- **PR 4, the controls (done, #105; and #104 lined Save up with Sheet):** `Editor.MeasureLocks`, a
  LiveComponent over the score in Edit mode: a lock beside each bar's ⊕/⊖
  (`EditorComponents.bar_controls/1` now gives both their positions), the
  locked bars tinted (`DrawMusicWeb.BarTint`) with their locks closed, and
  a locked bar's menu (right-click, through its colocated hook, before the
  score's own menu): music pushed past "Is refused" / "Is dropped", and
  Unlock all. It reports changes as `{:session, fun}`; unlocking the
  middle of the run is refused with a message.
- **PR 5, the cheat sheet (in review):** under Measures, "click a bar's
  lock" (with a `:measure_lock` diagram) and "right-click a closed lock";
  a user-guide topic; Phase 11 marked built in `plans/draw-music-plan.md`.
