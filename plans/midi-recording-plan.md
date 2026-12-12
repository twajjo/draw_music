# Real-time MIDI Recording Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Record a MIDI keyboard in real time against a metronome click, into the part chosen under "Into part", as one undoable edit.

**Architecture:**
- The server owns tempo and notation. It sends a click schedule (ms per beat, from the tempo map), and turns the take the browser sends back on Stop into entries. It does that with the import's voicing rules (moved into a shared module), writes the entries over the chosen part's bars, and rebars.
- The browser plays clicks on the audio clock, and times keys with Web MIDI timestamps.

**Tech Stack:** Phoenix 1.8 / LiveView 1.2 (standalone LiveComponents, colocated hooks), Tone.js and smplr (audio), WEBMIDI.js.

**Spec:** `plans/midi-recording-design.md`

## PRs

Each PR is reviewed by a fresh reviewer before it is pushed, pushed on the user's OK, and merged before the next one starts.

1. **Task 1:** a refactor that moves the import's voicing into `DrawMusic.Music.Voicing`. Behaviour is unchanged.
2. **Tasks 2–3:** timing. `TempoMap.tick_at/3`, and the click schedule (`DrawMusic.Music.Metronome`).
3. **Tasks 4–5:** take to notation. `EditorSupport.Take`, `DrawMusic.Music.Recording`, and the editor applying a take.
4. **Tasks 6–8:** the browser. The click voice and metronome, `Editor.MidiRecorder`, the Recording settings, and help. The user checks it in the browser with a keyboard.

## Global Constraints

- Function groups: public, then `@impl`, then private, each alphabetical. Every public function has a `@spec`. An assigned fn is written multiline. Quantities carry their unit in their names (`at_ms`, `grid_ticks`).
- Components with their own events are standalone LiveComponents that tell the editor only through `Intent.notify`. JS lives in colocated hooks. Pure audio code stays in `assets/js/score_editor/`.
- Buttons never move. The Record button has one fixed width, whether it reads Record or Stop.
- A take changes only the chosen part, from the start bar to the end of the bar where the last played note ends. Other parts and other bars stay as they were.
- Grid choices: `:quarter`, `:eighth` and `:sixteenth`, default `:sixteenth`. Count-in: 0, 1 or 2 bars, default 1. Click: on by default. These last for the session (`PaletteState`) and aren't saved.
- Legato: an overlap shorter than a sixteenth is trimmed, as in import.
- Keys outside the part's range are left out. The flash says "N notes outside the <part name>'s range were left out" (with "1 note … was" for one).
- Each task adds its entries to `/help` (cheat-sheet per feature); here only Task 8 changes the UI.

## Review Focus

1. **A take that starts in a pickup bar, or at bar 1 with no cursor.** The start tick is that bar's start, and notes land there (Task 4 test).
2. **A note started early in the count-in (`on_ms < 0`).** Within half a grid step it snaps to beat 1; earlier ones are dropped, not placed before the start bar (Task 4 test).
3. **A take that runs past the score's end.** Bars are appended; the part's old notes after the last played bar are kept (Task 4 tests).
4. **A forged or oversized take payload** (non-integer times, `off_ms < on_ms`, MIDI out of 0..127, more than 4000 notes). It is ignored and nothing changes (Task 4 test).
5. **Keys played while a take is recording.** They are not also placed by step entry (Task 5 test: `{:keys}` ignored while `recording?`).

---

### Task 1: Voicing moved out of MidiCodec (PR 1, refactor)

**Files:**
- Create: `lib/draw_music/music/voicing.ex`
- Modify: `lib/draw_music/midi_codec.ex` (remove `voiced_entries/3`, `trim_legato/3`, `chord/6` and `@legato`; call `Voicing.entries/4`)
- Test: `test/draw_music/music/voicing_test.exs`; `test/draw_music/midi_codec_test.exs` stays green, unchanged.

**Interfaces:**
- Produces: `Voicing.entries(notes :: [{midi, start_tick, ticks}], staff :: Part.staff_kind(), sf :: integer(), part_id :: Ecto.UUID.t() | nil) :: [Entry.t()]`. Each note gets `part_id` (nil from import, as today). The moduledoc carries the rules from MidiCodec's moduledoc: legato trim, chords, lowest free voice, a chord dropped when all four voices are busy.

- [ ] **Step 1: Write `voicing_test.exs`.** Each test asserts on `{voice, start, ticks, step}` of the returned entries:
  - "notes struck together with the same length form one chord": `[{60,0,480},{64,0,480}]` gives two entries at voice 1, start 0.
  - "a legato overlap under a sixteenth is trimmed": `[{60,0,500},{62,480,480}]` gives the first entry 480 ticks long.
  - "a held note under moving ones takes the next voice": `[{48,0,1920},{60,0,480},{62,480,480}]` puts 48 and the moving notes in different voices.
  - "a chord that finds all four voices busy is dropped".
  - "notes carry the part id given".
- [ ] **Step 2:** Run `mix test test/draw_music/music/voicing_test.exs`. Expected: it fails because `Voicing` is undefined.
- [ ] **Step 3:** Move the code over, and give `chord` the part id.
- [ ] **Step 4:** Run `mix test test/draw_music/music/voicing_test.exs test/draw_music/midi_codec_test.exs`. Expected: all pass.
- [ ] **Step 5:** `mix precommit`, then commit "Voicing moves out of the MIDI codec, for recording to share (MIDI recording, PR 1)".

### Task 2: `TempoMap.tick_at/3` (PR 2)

**Files:** Modify `lib/draw_music/music/tempo_map.ex`. Test: `test/draw_music/music/tempo_map_test.exs`.

**Interfaces:** Produces `TempoMap.tick_at(map :: t(), from :: non_neg_integer(), seconds :: number()) :: integer()`. This is the tick `seconds` after tick `from`, rounded to the nearest tick, and the inverse of `seconds/3`. Negative seconds walk back at the tempo at `from` (for the count-in); after the last segment the tempo stays as it ends.

- [ ] **Step 1:** Tests:
  - "at a steady 120, one second is two quarters": `tick_at(map, 0, 1.0) == 2 * ppq`.
  - "it inverts seconds/3 across a tempo change and a rit.": for ticks t in a list, `tick_at(map, 0, seconds(map, 0, t)) == t` (±1).
  - "negative seconds go back at the tempo at from".
- [ ] **Step 2:** Run them. Expected: they fail because `tick_at` is undefined.
- [ ] **Step 3:** Implement it by walking the segments. In a steady segment it is linear. In a ramp, bisect on `seconds_within` (to within one tick), or solve the log form. That choice is the builder's.
- [ ] **Step 4:** Run them. Expected: pass.
- [ ] **Step 5:** Commit together with Task 3.

### Task 3: The click schedule (PR 2)

**Files:**
- Create `lib/draw_music/music/metronome.ex` and `lib/draw_music/music/click.ex`.
- Test: `test/draw_music/music/metronome_test.exs`.

**Interfaces:**
- Produces `%Click{at_ms :: float(), accent? :: boolean()}`.
- Produces `Metronome.schedule(score, ctx, from_tick, count_in_bars :: 0..2) :: %Metronome{clicks: [Click.t()], beat_ms_after :: float()}`. `at_ms` counts from `from_tick` (the count-in is negative).
  - Clicks fall on every felt beat (`Context.beam_group_ticks/1`) up to the score's end, or one bar past `from_tick` when that is later.
  - `accent?` is true on each bar's first beat. In a pickup bar, beats are counted back from the barline, so the first full bar's downbeat is accented.
  - The count-in is `count_in_bars` full bars at the tempo at `from_tick`, accented on its downbeats.
  - `beat_ms_after` is the beat length in ms at the last tempo, which the browser uses to click on past the end.

- [ ] **Step 1:** Tests, on a 4/4 score at a steady 120 (one beat is 500 ms):
  - "one bar of count-in clicks four times before 0": `at_ms` are `[-2000, -1500, -1000, -500, 0, 500, …]`, with accents at -2000 and 0.
  - "6/8 clicks on the dotted quarter".
  - "clicks follow a tempo change" (use a `TempoChange` mark at bar 2).
  - "a take from bar 3 starts its clicks at bar 3".
  - "`beat_ms_after` is the last tempo's beat".
- [ ] **Step 2:** Run them. Expected: they fail because the module is undefined.
- [ ] **Step 3:** Implement it with `TempoMap.seconds/3`.
- [ ] **Step 4:** Run, then `mix precommit`. Expected: green.
- [ ] **Step 5:** Commit "The metronome's clicks and the tempo map's inverse (MIDI recording, PR 2)".

### Task 4: A take, and how it becomes notation (PR 3)

**Files:**
- Create:
  - `lib/draw_music_web/editor_support/take.ex`
  - `lib/draw_music/music/recording.ex`
  - `lib/draw_music/music/played_note.ex` (struct)
- Test:
  - `test/draw_music_web/editor_support/take_test.exs`
  - `test/draw_music/music/recording_test.exs`

**Interfaces:**
- `%PlayedNote{midi :: 0..127, on_ms :: integer(), off_ms :: integer()}`.
- `Take.parse(params, from_tick) :: {:ok, %Take{from_tick, notes: [PlayedNote.t()]}} | :error`, where `params` is `%{"notes" => [[midi, on_ms, off_ms], …]}`. It requires integers, MIDI in 0..127, `off_ms >= on_ms`, and `on_ms >= -600_000` (ten minutes), and `off_ms <= 1_800_000` (thirty minutes), and allows at most 4000 notes.
- `Recording.record(score, ctx, %Recording{from_tick, notes: [PlayedNote.t()], part :: Part.t(), grid_ticks}) :: {:ok, Score.t(), [Ecto.UUID.t()]} | {:error, :nothing_played | :unrepresentable}`. The ids are of the notes placed. `Recording` is a struct in the music layer, so it never depends on the web layer's `Take`; the editor builds it from the `Take`.
- `Recording.outside(notes :: [PlayedNote.t()], part :: Part.t()) :: non_neg_integer()`: how many keys are out of the part's range.
- `Recording.grid_ticks(:quarter | :eighth | :sixteenth) :: pos_integer()`.

**Rules `record/3` follows, in order:**
1. ms become ticks with `TempoMap.tick_at(map, from_tick, ms / 1000)`.
2. Starts and ends round to the grid, whose lines run from the barlines. A note lasts at least to the next grid line. A start up to half a grid step before `from_tick` starts there; an earlier one is dropped.
3. Keys outside the part's range are dropped.
4. Keys go on staves as in PR 11: a two-staff part splits at middle C (60), a one-staff part takes them all.
5. `Voicing.entries/4` runs per staff, with the part's id.
6. The span ends at `to`, the end of the bar holding the last note's end tick. The part's notes and rests starting in `[from_tick, to)` are removed from `Timeline.flatten/2`.
7. The new entries are added, then `Timeline.rebar/3`, `Editing.fill_rests/2` and `Ties.prune/2`.

If no notes are left, the result is `{:error, :nothing_played}`.

- [ ] **Step 1:** `take_test.exs`:
  - "a good take parses".
  - "each bad field is refused", one assertion per rule: a float time, `off < on`, MIDI 128, 4001 notes, and `notes` missing.
- [ ] **Step 2:** `recording_test.exs`, on a 4/4 score at 120 with a flute part and a piano (grand) part:
  - "a phrase lands on the grid": notes at 0/500/1000 ms, each 450 ms long, give three quarters at ticks 0, ppq and 2·ppq, in the flute.
  - "a slightly early first note snaps to the start; one too early is dropped".
  - "a piano take splits at middle C".
  - "the part's old notes in the recorded bars are replaced; the other part and later bars are kept".
  - "a take past the end adds bars; a note across a barline is tied".
  - "keys out of range are left out, and `outside/2` counts them".
  - "nothing played gives `:nothing_played`".
  - "a take from a pickup bar starts at tick 0".
- [ ] **Step 3:** Run them. Expected: they fail because the modules are undefined.
- [ ] **Step 4:** Implement both modules.
- [ ] **Step 5:** Run them. Expected: pass.

### Task 5: The editor applies a take (PR 3)

**Files:**
- Modify:
  - `lib/draw_music_web/live/editor/palette_state.ex` (adds `recording?: false`, `record_click?: true`, `record_count_in: 1` and `record_grid: :sixteenth`, all accepted by `change/2`)
  - `lib/draw_music_web/live/editor_live.ex`
  - `lib/draw_music_web/live/editor/intent.ex` (documents `{:take, take}`)
- Test: `test/draw_music_web/live/editor/recording_test.exs`, which drives the editor with `send(view.pid, {:editor, {:take, take}})` and `{:palette, …}`.

**Interfaces:**
- `{:take, %Take{}}` is applied with `Edit.edit_and_follow` and `Recording.record(score, ctx, %Recording{from_tick: take.from_tick, notes: take.notes, part: KeyEntry.entry_part(parts, midi_part_id), grid_ticks: Recording.grid_ticks(palette.record_grid)})`. It pins `midi_part_id` as `{:keys}` does, and flashes the out-of-range count when it is above 0. It is ignored in Play mode.
- `{:keys}` is ignored while `palette.recording?` is true.

- [ ] **Step 1:** Tests:
  - "a take goes into the chosen part, as one undo step": after Undo, the score is unchanged.
  - "keys played while recording aren't placed".
  - "out-of-range keys flash a count".
  - "a take in Play mode is ignored".
- [ ] **Step 2:** Run them. Expected: FAIL.
- [ ] **Step 3:** Implement it.
- [ ] **Step 4:** Run, then `mix precommit`. Expected: green.
- [ ] **Step 5:** Commit "A take becomes notation in the chosen part (MIDI recording, PR 3)".

### Task 6: The click voice and the metronome in the browser (PR 4)

**Files:**
- Modify `assets/js/score_editor/audio.js`.
- Create `assets/js/score_editor/metronome.js`.

**Interfaces:**
- `Audio#click(atContextSeconds, accent)`: a short tone on its own Tone synth (call: 1568 Hz on an accent, 1047 Hz otherwise, about 30 ms), separate from the instrument.
- `Audio#contextTimeAt(performanceMs)`: the audio-clock time heard at that `performance.now()` moment. It uses `getOutputTimestamp()` where there is one, and subtracts `outputLatency` (or `baseLatency`) so a click is heard on the beat.
- `new Metronome(audio, {clicks, beatMsAfter, startPerfMs, sounding})` with `start()` and `stop()`. It schedules clicks about 200 ms ahead from a 25 ms timer. Past the last click it carries on every `beatMsAfter`, accenting every `beatsPerBar` (passed in). When `sounding` is false it schedules nothing but still keeps time.

- [ ] **Step 1:** Implement both, and build with `mix assets.build`. Expected: no errors. There is no JS test harness, so the user checks it by ear in Task 8.
- [ ] **Step 2:** Commit with Task 8.

### Task 7: `Editor.MidiRecorder` (PR 4)

**Files:**
- Create `lib/draw_music_web/live/editor/midi_recorder.ex`.
- Modify `lib/draw_music_web/live/editor_live.ex`: render it beside MidiMenu in `:below_trailing`.
- Test: `test/draw_music_web/live/editor/midi_recorder_test.exs` (drives the editor).

**Interfaces:**
- **Attrs:** `id`, `editor_mode`, `score`, `ctx`, `cursor`, `recording?`, `click?`, `count_in`.
- **Events:**
  - `"start"` (button, only in Edit mode and when not recording). It sets `from_tick` to the start of the cursor's bar, or 0. It pushes `"recorder:start"` with `%{clicks: [[at_ms, accent?]], beat_ms_after, beats_per_bar, sounding: click?}` and notifies `{:palette, %{recording?: true}}`.
  - `"stop"` (button while recording). It pushes `"recorder:stop"`.
  - `"take"` (from the hook). It runs `Take.parse(params, from_tick)` and notifies `{:take, take}` when it parses, then `{:palette, %{recording?: false}}` either way.
- **Markup:**
  - `#midi-recorder-button` is a fixed-width `w-20` button that reads Record or Stop. It is disabled in Play mode.
  - `#midi-recorder-light` is a dot, red and pulsing while recording.
  - The recorder is hidden until the hook finds Web MIDI. The hook also disables the button while no MIDI input is enabled; the server's Play-mode rule still applies.
- **Hook:**
  - On `recorder:start` it listens to every enabled WEBMIDI input. It sets `startPerfMs` to now plus the count-in, plus about 100 ms of lead.
  - It runs the Metronome and keeps `[midi, on_ms, off_ms]` relative to `startPerfMs`, from `event.timestamp`.
  - Escape stops it. On stop, keys still held end now, and it pushes `"take"`.

- [ ] **Step 1:** Tests:
  - "Record pushes the click schedule from the cursor's bar": use `assert_push_event`, then check `#midi-recorder-button` reads Stop.
  - "a take sent back lands in the part, and the button reads Record again".
  - "Record is disabled in Play mode".
  - "a forged take is ignored and recording ends".
- [ ] **Step 2:** Run them. Expected: FAIL.
- [ ] **Step 3:** Implement it.
- [ ] **Step 4:** Run them. Expected: pass.

### Task 8: Recording settings, step entry paused, and help (PR 4)

**Files:**
- Create `lib/draw_music_web/live/editor/recording_settings.ex`, a function component rendered inside MidiMenu's dropdown. The events stay in MidiMenu.
- Modify:
  - `midi_menu.ex`: new attrs `recording?`, `record_click?`, `record_count_in` and `record_grid`. A `set_record` event notifies `{:palette, …}` for each valid value. Its hook doesn't send `play_keys` while `data-recording` is set.
  - `editor_live.ex`
  - `lib/draw_music_web/help/shortcuts/placing.ex`: add a "Record (beside MIDI capture)" entry, and add the Recording settings to the MIDI capture menu's entry.
- Test: `midi_menu_test.exs`, describe "Recording settings":
  - "the click, the count-in and the grid are set for the session".
  - "bad values are ignored".

- [ ] **Step 1:** Write the tests. Expected: they FAIL.
- [ ] **Step 2:** Implement it. Run the tests, then `mix precommit`. Expected: green.
- [ ] **Step 3:** Commit "Recording in time with a metronome click (MIDI recording, PR 4)". Then the final review, and then the user tries it with a keyboard.
