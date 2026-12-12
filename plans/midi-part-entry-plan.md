# MIDI Entry into a Chosen Part: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Keys played on a MIDI keyboard go into the part chosen under "Into part" in the MIDI capture menu.

**Architecture:** `KeyEntry` learns which part takes the keys (`entry_part/2`) and places on that part's staves (`edit/6`). The choice is a session setting in `PaletteState`, beside `midi_length`. The MIDI capture menu shows it and reports a new choice with `{:palette, %{midi_part_id: id}}`, as it reports Length.

**Tech Stack:** Elixir, Phoenix LiveView 1.2. Tests use ExUnit, and `ComponentHostLive` for the menu.

**Spec:** `plans/midi-part-entry-design.md`

## Global Constraints
- The MIDI capture button's label never changes; the chosen part shows only inside the dropdown.
- The default part is the first with a `:grand` layout, else the first part.
- A two-staff part splits at middle C (MIDI 60): treble from 60 up, bass below. A one-staff part takes every key onto its own staff.
- A rest goes on the part's top staff.
- A key outside the part's range refuses the whole chord: the edit returns the error and nothing is placed.
- The choice lasts for the session and is not saved. A removed part falls back to the default.
- Project rules: function groups (public, then callbacks, then private; alphabetical within each), `@spec` on public functions, and no `do:` form for wrapped bodies. One PR, bookmark `midi-part-entry`.

## Review Focus
1. The chosen part is removed in the parts dialog, or by Undo: entry goes to the default, and the menu shows the default. Test in Task 2.
2. A chord on a grand part with one key out of range (e.g. MIDI 20 with 60): nothing is placed, and the refusal is flashed. Test in Task 1.
3. A one-staff alto part (viola) gets low keys on the alto staff, not refused. Test in Task 1.
4. A forged `set_part` id that isn't one of the score's parts: ignored, and the choice is unchanged. Test in Task 2.
5. Play mode: choosing a part is still allowed (it's only a setting); keys still only sound. No new test: the existing Play-mode test of `play_keys` covers it.

---

### Task 1: KeyEntry places into a given part

**Files:**
- Modify: `lib/draw_music_web/editor_support/key_entry.ex`
- Modify: `lib/draw_music_web/editor_support/placement_target.ex` (moduledoc: nil `part_id` is the first part; MIDI entry now names its part)
- Test: `test/draw_music_web/editor_support/key_entry_test.exs`

**Interfaces:**
- Produces:
  - `KeyEntry.entry_part([Part.t()], Ecto.UUID.t() | nil) :: Part.t() | nil`: the chosen part if it is among `parts`, else the default. nil only for no parts.
  - `KeyEntry.edit(midis, length, row_kind, at_tick, insert?, Part.t() | nil) :: Session.edit()`. A nil part keeps today's behaviour (first part, grand split). `edit/5` goes; its callers pass the part.

- [ ] **Step 1: Failing tests** in `key_entry_test.exs`, on a score with `parts: [Part.new(73) (flute), Part.new(41) (viola), Part.grand(0)]`:
  - `"entry_part picks the chosen part, else the first grand part, else the first"`:
    - `entry_part(parts, viola.id) == viola`;
    - `entry_part(parts, nil) == piano`;
    - `entry_part(parts, "gone") == piano`;
    - `entry_part([flute, viola], nil) == flute`.
  - `"keys go onto a one-staff part's own staff"`: flute, MIDI [72, 76] → one chord on the flute's `:treble`, `part_id` flute's.
  - `"a viola takes low keys on its alto staff"`: viola, MIDI [55] (G3) → a note with staff `:alto`, the viola's `part_id`.
  - `"a grand part splits at middle C"`: piano, MIDI [48, 64] → a bass note and a treble note, both the piano's `part_id`.
  - `"a key outside the part's range refuses the whole chord"`: flute, MIDI [72, 40] → `{:error, _}`, and the score is unchanged.
  - `"a rest goes on the part's top staff"`: viola, `row_kind: :rest` → a rest with staff `:alto`, the viola's `part_id`.
- [ ] **Step 2: Run** `mix test test/draw_music_web/editor_support/key_entry_test.exs`. Expected: the new tests fail (`entry_part/2` and `edit/6` undefined).
- [ ] **Step 3: Implement.**
  - `staves(midis, ctx, part)`: `Part.staves(part)` of length 2 gives the middle-C split; length 1 gives all the keys on that staff.
  - The target carries `part_id: part.id`.
  - The rest staff is `hd(Part.staves(part))`.
  - Update the moduledoc's bullet list.
- [ ] **Step 4: Run** the file, then `mix test`. Expected: PASS.

### Task 2: "Into part" in the MIDI capture menu

**Files:**
- Modify: `lib/draw_music_web/live/editor/palette_state.ex` (`midi_part_id: nil`; `change/2` takes it)
- Modify: `lib/draw_music_web/live/editor/midi_menu.ex` (attrs `parts`, `midi_part`; the select; the `set_part` event)
- Modify: `lib/draw_music_web/live/editor_live.ex`
  - `{:keys, _}` passes `KeyEntry.entry_part(score.parts, palette.midi_part_id)`.
  - The menu gets `parts={@session.score.parts}` and `midi_part={KeyEntry.entry_part(...)}`.
- Modify: `lib/draw_music_web/help/shortcuts/placing.ex` (the "MIDI menu, beside Sheet" entry: the menu is "MIDI capture", and "Into part" chooses the part the keys go into, by default the first piano-like part)
- Test: `test/draw_music_web/live/editor/midi_menu_test.exs`; `test/draw_music_web/live/editor_keys_test.exs`

**Interfaces:**
- Consumes: `KeyEntry.entry_part/2`, `KeyEntry.edit/6` (Task 1).
- Produces:
  - The menu event `"set_part"`, `%{"part" => id}`, which reports `{:palette, %{midi_part_id: id}}` when `id` is one of `parts`.
  - DOM ids: the form `#midi-menu-part-form`, the select `#midi-menu-part`, whose options are the part ids, labelled by name.

- [ ] **Step 1: Failing tests:**
  - **Menu,** `"Into part lists the parts and reports a choice"`: hosted with three parts and `midi_part` the piano.
    - `#midi-menu-part option[selected]` is the piano's id.
    - `render_change` with the viola's id → `assert_receive {:component_sent, {:editor, {:palette, %{midi_part_id: ^viola_id}}}}`.
  - **Menu,** `"a part that isn't the score's is ignored"`: `render_change` with `"zz"` → `refute_receive` of `:palette`.
  - **Menu,** `"the button's label stays MIDI capture"`: `#midi-menu-button` has the text "MIDI capture" and not the part's name.
  - **Editor,** `"keys go into the chosen part"`: a stored version with a flute and a piano.
    - Choose the flute; send `play_keys` (as `editor_keys_test.exs` does) with MIDI [72].
    - The new note's `part_id` is the flute's.
  - **Editor,** `"a removed chosen part falls back to the default"`:
    - Choose the flute, then remove it in the parts dialog and Apply.
    - The menu's selected option is the piano.
    - Keys go to the piano.
- [ ] **Step 2: Run** the test files. Expected: the new tests fail.
- [ ] **Step 3: Implement.**
  - The select is a small `<form phx-change="set_part" phx-target={@myself}>` below Keyboard. It is outside the `phx-update="ignore"` device block, so the server renders it.
  - `<.input type="select">` with options `{part.name, part.id}`. It is disabled only when there's one part, with a hint: "Add parts with the Parts button".
- [ ] **Step 4: Run** the files, then `mix precommit`. Expected: PASS, no warnings.
- [ ] **Step 5: Commit** (jj describe), bookmark `midi-part-entry`, and push after the user's OK. Update `plans/parts-arrangements.md` Status, and the progress memory.
