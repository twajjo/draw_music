# The Mixer: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A Mixer popover in Play mode with per-part mute, solo, volume and "Hear as", for listening only.

**Architecture:** A `%Mix{}` (one `%PartMix{}` per part id) lives in the editor's assigns. The standalone `Editor.Mixer` LiveComponent edits it and reports `{:mix, mix}`. The transport receives `mix` and builds `PartSounds.for_score(score, hear_as, mix)` (just `(score, mix)` from 15b), which per part holds `{source, volume, audible}`. The browser engine skips inaudible parts' notes in Play and scales velocity by volume.

**Tech Stack:** Phoenix LiveView 1.2 (LiveComponent, colocated hook only if needed), smplr and Tone.js players (`assets/js/score_editor/players.js`, `audio.js`).

**Spec:** `plans/part-mixer-design.md`

## PRs
- **15a:** Tasks 1–2.
- **15b:** Task 3.

Each PR gets a fresh reviewer before its push, and goes up only after the one before it has merged.

## Global Constraints
- Standalone LiveComponents own their events, and report results through `Intent.notify` (see `Editor.MidiMenu`).
- Function groups are alphabetical, and every public function has a `@spec`. Structs, not naked maps. Assigned fns are multiline. Units go in names (`volume_percent`).
- Buttons never move. Settings never conflict: the All-parts row and the part rows are one control.
- Nothing is saved. Exports and `Version` are untouched.
- The cheat sheet (`/help`) documents the Mixer.

## Review Focus
1. **Parts change while mixing:** a removed part's entry drops out; an added part starts unmuted at 100%. Task 1 test, `Mix.for_parts/2`.
2. **Solo with mute:** a part both muted and soloed is silent; a solo on a removed part doesn't silence everyone. Task 1 tests.
3. **Mid-Play change:** muting a part during Play silences its next notes (the engine reads the table at schedule time). This can't be tested in ExUnit, so it is a browser check listed in the PR.
4. **Placing tones while muted:** they still sound (preview ignores mix). Task 2 checks this in the engine code; browser check.
5. **15b, "Mixed":** the All-parts row shows "Mixed" when part rows differ, and setting it overrides every row. Task 3 test.

---

### Task 1: The mix and the table (15a)

**Files:**
- Create:
  - `lib/draw_music_web/score/mix.ex` (`Mix`, `PartMix`; nested modules aren't allowed in one file, so `PartMix` goes in `lib/draw_music_web/score/part_mix.ex`)
  - `lib/draw_music_web/score/part_mix.ex`
- Modify:
  - `lib/draw_music_web/score/part_sounds.ex`: `for_score(score, hear_as, mix)`; each part entry is `%{source, volume, audible}`, as a struct `PartSound`. `default` stays a source.
- Test:
  - `test/draw_music_web/score/mix_test.exs`
  - `test/draw_music_web/score/part_sounds_test.exs`

**Interfaces:**
- `Mix.new/0`
- `Mix.for_parts(Mix.t(), [Part.t()]) :: Mix.t()`
- `Mix.part(Mix.t(), id) :: PartMix.t()` (the default for an id it lacks)
- `Mix.put(Mix.t(), id, PartMix.t()) :: Mix.t()`
- `Mix.audible?(Mix.t(), id) :: boolean()`
- `PartMix`: `muted?` false, `solo?` false, `volume_percent` 100.
- `PartSounds`: `parts: %{id => %PartSound{source, volume_percent, audible?}}`. The JSON keys are `source`, `volume_percent` and `audible`.

- [ ] **Step 1:** Write the tests:
  - mute;
  - solo (others silent);
  - muted and soloed is silent;
  - a solo on a part no longer there is ignored (`for_parts` drops it);
  - a new part gets the defaults;
  - the `PartSounds` entries carry the volume and audibility.

  Run them: FAIL.
- [ ] **Step 2:** Implement. Run them: PASS.

### Task 2: The Mixer and the engine (15a)

**Files:**
- Create: `lib/draw_music_web/live/editor/mixer.ex` (a LiveComponent: a button and a popover, built from function components; events `toggle_mute`, `toggle_solo`, `set_volume`; reports `{:mix, mix}`)
- Modify:
  - `lib/draw_music_web/live/editor_live.ex`: assign `mix`, render the Mixer beside the transport in Play mode, `handle_info({:mix, mix})`, keep `mix` in step with the parts;
  - `lib/draw_music_web/live/editor/transport.ex`: the `mix` attr, folded into the sounds (`sounds_key` includes it);
  - `assets/js/score_editor/players.js`: `playerFor` unchanged; add `mixFor(partId) -> {audible, volume}`;
  - `assets/js/score_editor/audio.js`: in `schedule`, skip inaudible parts and pass velocity. Players' `start(midi, time, duration, velocity)`; smplr `velocity`, synth velocity 0–1. `preview` and `audition` don't change;
  - `lib/draw_music_web/help/shortcuts/saving_and_playback.ex`: the Mixer entry.
- Test: `test/draw_music_web/live/editor/mixer_test.exs`, mounted in the editor:
  - the Mixer lists each part;
  - M, S and the slider update the transport's `data-instruments` (audible and volume);
  - the button is there only in Play mode.

- [ ] **Step 1:** Write the tests. Run them: FAIL.
- [ ] **Step 2:** Implement. Run them: PASS. Then run `mix assets.build` and `mix precommit`: green.
- [ ] **Step 3:** Update Status in `plans/parts-arrangements.md`. Commit "The Mixer: mute, solo and volume per part (parts and arrangements, PR 15a)".

### Task 3: "Hear as" per part (15b)

**Files:**
- Modify:
  - `PartMix` (`hear_as`: nil or a program);
  - `PartSounds.for_score(score, mix)`, dropping the separate `hear_as`;
  - `Mixer`: a "Hear as" select per row, and the All-parts row ("Each part's own", "Mixed", or the program);
  - `transport.ex` and `palette/play_controls.ex`: the "Hear all parts as" menu and `hear_as` assign go;
  - the help for "Hear all parts as" moves to the Mixer entry;
  - the tests that used "Hear all parts as" (`editor_play`, parts tests).
- Test: `mixer_test.exs`:
  - a part's "Hear as" changes only its source;
  - the All-parts row sets every row;
  - one row changed afterwards shows "Mixed".

- [ ] **Step 1:** Write the tests. Run them: FAIL.
- [ ] **Step 2:** Implement, and move the old tests over (one ruling each). Run them: PASS. Then run `mix precommit`: green.
- [ ] **Step 3:** Update Status. Commit "The Mixer: Hear as per part, replacing Hear all parts as (parts and arrangements, PR 15b)".
