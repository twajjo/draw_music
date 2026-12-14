# One Instrument per Part in Playback: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Each part sounds on its own instrument in playback, audition, placing and drag tones, and MIDI keys. The transport's menu becomes "Hear all parts as", starting on "Each part's own".

**Architecture:**
- Playback events name their part.
- The transport sends a table of each part's instrument source (`PartSounds`), with "Hear all parts as" already applied.
- The one audio engine keeps a player per distinct source and plays each event on its part's player. There is still one clock.

**Tech Stack:** Phoenix 1.8 / LiveView 1.2 (standalone LiveComponents, colocated hooks), smplr and Tone.js (`assets/js/score_editor/audio.js`).

**Spec:** `plans/per-part-playback-design.md`

## PRs
Each PR is reviewed by a fresh reviewer before it is pushed, pushed on the user's OK, and merged before the next one starts.
- **12a:** Tasks 1–4. Playback per part, the table, the menu, and the engine.
- **12b:** Task 5. Placing, drag and MIDI key tones per part.

## Global Constraints
- Function groups: public, then `@impl`, then private, each alphabetical. Every public function has a `@spec`. An assigned fn is written multiline, in JS too. Quantities carry their unit in their names. Fixed-shape records are structs.
- The menu is for listening only. It never touches the score, the extras or `dirty?`, and lasts until the editor closes.
- A one-part score sounds exactly as today.
- An unknown or missing part id plays on the table's `default`: the first part's source, or the piano for a score with no parts (`Score.instrument/1`).
- A player still loading sounds on the synth for that Play. Nothing waits.
- Buttons never move: the menu keeps its width.

## Review Focus
1. **A score with no parts, or notes with `part_id: nil`** (old drafts, the test fixtures). Everything plays on the default (Task 2 test).
2. **Two parts on the same instrument, or one part sampled and another on the synth.** One player is loaded per source, and every player keeps time on the one AudioContext (Task 4, a code review point; there's no JS test harness).
3. **A parts change while playing** (Undo of re-instrumenting). Playback already stops on a new score, and the new table is loaded for the next Play (Task 3 test: the table follows the parts).
4. **"Hear all parts as" set, then a part added.** The new part also plays as the chosen instrument (Task 2 test).
5. **A forged menu value** ("parts" or a program outside 0..127 are the only ones accepted). Anything else is ignored (Task 3 test).

---

### Task 1: Playback events name their part (12a)

**Files:**
- Modify:
  - `lib/draw_music/music/sound.ex` (adds `part_id`)
  - `lib/draw_music/music/playback_event.ex` (adds `part_id`)
  - `lib/draw_music/music/playback.ex` (`chain/2` takes `head.event.part_id`; `event/6` becomes `event/7` with the part id; `chord_at/3` passes the clicked note's part)
- Test: `test/draw_music/music/playback_test.exs`

**Interfaces:**
- Produces: `%PlaybackEvent{part_id: Ecto.UUID.t() | nil}` and `%Sound{part_id: Ecto.UUID.t() | nil}`.

- [ ] **Step 1:** Write the test "each sound names its note's part". On a score with a flute part and a piano part, with one note in each, `Playback.events/3` gives `part_id`s equal to the flute's and the piano's ids. `chord_at/3` on the flute note gives the flute's id.
- [ ] **Step 2:** Run `mix test test/draw_music/music/playback_test.exs`. Expected: it FAILS on the missing key.
- [ ] **Step 3:** Implement it.
- [ ] **Step 4:** Run it again. Expected: PASS.

### Task 2: `PartSounds`, the part-to-instrument table (12a)

**Files:**
- Create `lib/draw_music_web/score/part_sounds.ex`.
- Test: `test/draw_music_web/score/part_sounds_test.exs`

**Interfaces:**
- Consumes: `InstrumentSource.for_program/1`, `Score.instrument/1`.
- Produces:
  - `%PartSounds{parts: %{Ecto.UUID.t() => InstrumentSource.t()}, default: InstrumentSource.t()}`, with `@derive Jason.Encoder`.
  - `PartSounds.for_score(Score.t(), hear_as :: 0..127 | nil) :: PartSounds.t()`. A nil `hear_as` gives each part its own instrument; a program puts every part, and the default, on that program.

- [ ] **Step 1:** Write the tests:
  - "each part sounds as its own instrument": flute (73) and piano (0) give sources with programs 73 and 0, and the default is the flute's (the first part's).
  - "hear all parts as one instrument": with `hear_as` 40, every source and the default have program 40, including a part added afterwards (call `for_score` again with three parts).
  - "a score with no parts plays on the piano": `parts: %{}`, and the default's program is 0.
- [ ] **Step 2:** Run them. Expected: they FAIL because `PartSounds` is undefined.
- [ ] **Step 3:** Implement it.
- [ ] **Step 4:** Run them. Expected: PASS.

### Task 3: The transport sends the table; the menu is "Hear all parts as" (12a)

**Files:**
- Modify:
  - `lib/draw_music_web/live/editor/transport.ex`. Changes:
    - Drop the `:instrument` input and `follow_first_part_instrument/2`.
    - `playback_instrument` becomes `hear_as`: nil or a program, nil at mount.
    - `instrument_source` becomes `sounds` (`PartSounds.for_score(score, hear_as)`), recomputed in `update/2` and when the menu changes.
    - The root renders `data-instruments={Jason.encode!(@sounds)}` in place of `data-instrument`.
    - `set_playback_instrument` takes `"parts"` → nil, or `"0".."127"` → that program, and stops playback as today.
    - The `"fallback"` report carries `"program"`, and the flash names that program's instrument (`Samples.instrument!/1`). Its wording is unchanged: "<name> isn't available; playing with the built-in synth." A report without a valid program is ignored.
    - The moduledoc's Inputs and "When playback stops" sections are updated.
  - `lib/draw_music_web/components/palette/play_controls.ex`:
    - `instrument_picker` takes `hear_as`; the first option is `{"Each part's own", "parts"}`, followed by the GM groups. `aria-label` is "Hear all parts as".
    - `instrument_name` becomes the default source's name (shown while loading).
  - `lib/draw_music_web/live/editor_live.ex`: stop passing `instrument=`.
  - `lib/draw_music_web/help/shortcuts/saving_and_playback.ex:138-145`:
    - The keys "only sound, on their part's instrument".
    - The menu: "Hear all parts as: each part's own instrument, or one instrument for every part, to listen with; the parts keep their own (set them with the Parts button)".
- Test: `test/draw_music_web/live/editor/transport_test.exs` (replace the "follows a new instrument for the first part" test and the fallback test; drop `instrument: 0` from attrs)

**Interfaces:**
- Consumes: `PartSounds.for_score/2` (Task 2), and `PlaybackEvent.part_id` (Task 1), which the hook passes through.
- Produces:
  - The `#transport[data-instruments]` JSON: `{parts: {id: source}, default: source}`.
  - `#playback-instrument` options include `value="parts"`.
  - The hook's report is `playback_state` with `{state: "fallback", program}`.

- [ ] **Step 1:** Write the tests, in the transport test's `host/2` style, with a score whose parts are a flute and a piano:
  - "each part's instrument goes to the browser": `#transport[data-instruments*='"program":73']` and `[data-instruments*='"program":0']`.
  - "Hear all parts as one instrument, and back to each part's own": `render_change` on `#playback-instrument-form` with `instrument: "40"` gives `data-instruments` without `"program":73`. Then `"parts"` brings 73 back. The score passed in is unchanged.
  - "the table follows a re-instrumented part": `give(view, %{score: score_with_flute_as_oboe})` gives `"program":68`.
  - "a forged choice is ignored": `instrument: "200"` and `"x"` leave the table as it was.
  - "a fallback names its instrument": `hook("playback_state", %{"state" => "fallback", "program" => 73})` flashes "Flute isn't available". Without a program, nothing is flashed (`refute_receive`).
- [ ] **Step 2:** Run `mix test test/draw_music_web/live/editor/transport_test.exs`. Expected: the new tests FAIL.
- [ ] **Step 3:** Implement the server side and the menu.
- [ ] **Step 4:** Run the transport tests and `mix test test/draw_music_web/live/editor_live_test.exs`. Expected: PASS.

### Task 4: The engine plays each part on its player (12a)

**Files:**
- Modify:
  - `assets/js/score_editor/audio.js`
  - the `.Transport` hook in `transport.ex`: `loadInstruments()` reads `data-instruments`; `onState` sends `program` with `"fallback"`.

**Interfaces:**
- Consumes: events with `part_id` (Task 1), and the table (Task 3).
- Produces, for Task 5:
  - `Audio#load(table)`, with `table = {parts: {[partId]: source}, default: source}`.
  - `Audio#preview(midis, seconds, partId)`, where a missing `partId` means the default.
  - `audition(events)` and `play(...)` take each event's `part_id`.

**Rules:**
- Players are kept in a map keyed by `${kind}:${url}:${program}`. `load(table)` loads only the keys it doesn't have. Two parts with the same source share one player.
- Each source keeps today's states. `onState("loading")` fires while any key loads, `"ready"` once none does, and `"fallback"` with the source for each one that fails, so the flash names it.
- A player not ready yet plays on a shared synth player meanwhile, as `nextPlayer()` does today.
- All players share one clock. `Audio` creates `this.context` once, in the constructor, and calls `Tone.setContext(this.context)` before any synth is made. The synth, every smplr player and the metronome click then all run on `this.context`. Today the synth runs on Tone's own context, which is a second clock.
- `startSpan` and `schedule` call `playerFor(ev.part_id).start(...)`. `silence()` stops every player. The span's clock (`t0`) is `this.context.currentTime`.
- Keys no longer in the table are disposed when no span is playing (in `load`, or after `stop`).
- `destroy()` disposes every player.

- [ ] **Step 1:** Implement it, and update `audio.js`'s header comment.
- [ ] **Step 2:** Run `mix assets.build`. Expected: no errors.
- [ ] **Step 3:** Run `mix precommit`. Expected: green.
- [ ] **Step 4:** Commit "Each part plays on its own instrument; Hear all parts as (parts and arrangements, PR 12a)". A fresh review follows, then the user checks a flute and piano score in the browser.

### Task 5: Placing, drag and MIDI key tones on their part (12b)

**Files:**
- Modify:
  - `lib/draw_music_web/components/score_canvas/surface.ex`. `play(midis, partId)`:
    - Placing and dragging pass the part of the staff under the pointer (`staffOf(geometry, key).part`, `geometry.js:20`).
    - `announceMoved` sounds each moved note on its own part: `movedMidis` returns `[{midi, part}]`, grouped by part into one `preview` per part.
  - `assets/js/score_editor/moved_notes.js` (`movedMidis` gives `{midi, part}`)
  - `lib/draw_music_web/live/editor/midi_menu.ex`: the root gets `data-part={@midi_part && @midi_part.id}`, and `press()` calls `preview([midi], SOUND_SECONDS, this.el.dataset.part)`.
  - `lib/draw_music_web/help/shortcuts/placing.ex`: the tones sound "on the part's instrument".
- Test: `test/draw_music_web/live/editor/midi_menu_test.exs`

**Interfaces:**
- Consumes: `Audio#preview(midis, seconds, partId)` (Task 4).

- [ ] **Step 1:** Write the test "the menu names the part keys sound on": `#midi-menu[data-part='<flute id>']` after choosing the flute.
- [ ] **Step 2:** Run it. Expected: FAIL.
- [ ] **Step 3:** Implement it. Then run `mix assets.build` and `mix precommit`. Expected: green.
- [ ] **Step 4:** Commit "Placing, drag and MIDI key tones sound on their part's instrument (parts and arrangements, PR 12b)". Update the Status in `plans/parts-arrangements.md` (PR 12, and the MIDI recording line). A fresh review follows, then the push on the user's OK.
