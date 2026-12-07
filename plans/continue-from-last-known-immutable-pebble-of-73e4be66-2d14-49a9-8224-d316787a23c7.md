# Finish PR 9b: staff keys in the browser

## Context
Phase 9 (parts and arrangements, `plans/parts-arrangements.md`). #126 (9a) is
merged into master. The last session started **9b** on top of `master@origin`
(jj change `mtqkoxqp`, no description yet) and the code is nearly done but not
yet checked, committed or pushed. 9b's goal: the browser names a staff by its key
`"<part id>:<kind>"` instead of `treble`/`bass`, so the editor works on stacked
staves (the flute, viola and piano sample from #125).

## What's already in the working copy (21 files)
- `Staves.key/1` and `Staves.parse_key/1` (no atoms are made from browser text)
  in `lib/draw_music/music/staves.ex`.
- The geometry payload sends `staves: [%StaffPayload{key, part, top, top_step}]`,
  which replaces the `StaffPositions` maps. Columns, bar rests and notehead
  `data-staff` carry keys (`geometry.ex`, `payload.ex`, `staff_payload.ex`, `score/svg.ex`).
- `place` and `drop` events parse keys. `PlacementTarget` gains `part_id`.
  `Placing` refuses a staff the score doesn't have, and a nil part means the
  first part (MIDI entry).
- JS (`geometry.js`, `cursor_moves.js`, `note_drag.js`, `overlay.js`, `playhead.js`):
  - `staffOf`/`stackSpan` helpers.
  - The pointer picks the nearest staff in the system.
  - A single dragged note crosses only within its part.
  - The playhead, selection band and system choice span the whole stack.
- Tests now send `":treble"`/`":bass"`. The invalid-place test also covers an
  unknown part and an unknown kind.

A grep shows no remaining JS uses of `staff_top`/`top_step` maps or literal
`"treble"`/`"bass"`.

## Remaining steps
1. Run `mix precommit`: compile with warnings as errors, format, Credo, tests.
   Fix anything it finds. If a test fails at random, check the WSL clock jump
   first (see the memory note).
2. `mix assets.build` (or esbuild) to make sure the JS bundles.
3. Leave as it is: the note menu's "Put on the treble/bass staff"
   (`Commands.menu("put_on_staff")` → `Placing.staff/1`). It names a kind within
   the note's own part, so it stays correct for the piano. Hiding it for
   one-staff parts goes with 9c or PR 10, and I'll note that in the plan's
   Status section.
4. Update the 9b entry in `plans/parts-arrangements.md` Status with what was built.
5. Give the change a description, set a bookmark (`staff-keys`), push it, and
   open the PR (no Co-Authored-By line, per the memory note). There are 21 files,
   but most test changes are one line each. Say so in the PR body.
6. Update the `parts-arrangements-progress` memory: 9b is #N, and next comes the
   user's first browser try of the sample score, then 9c.

## Verification
- `mix precommit` is green.
- Ask the user to run the dev server (I don't start it), load the sample score
  from `priv/repo/sample_parts.exs`, and try:
  - placing on each of the flute, viola and piano staves;
  - dragging a piano note across to the bass staff, and checking a flute note
    can't leave the flute;
  - the playhead, selection band and Overlay zones over the full stack.
