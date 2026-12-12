# Real-time MIDI recording with a metronome — design

Asked 2026-12-11, after PR 11 of `plans/parts-arrangements.md`. The user
asked for a metronome click "through the PC client speaker or headphones
for the selected beat and tempo during capture when in a time-based (not
free form) MIDI capture", and for real-time recording. Then: "Go
sensible. We'll change later if unsuitable." So every choice below not
quoted from the user is **my call**, marked (call), open to change after
trying it.

## Intent

Today MIDI capture is step entry ("free form"): each chord goes in at the
cursor, and the time between chords means nothing. Recording adds the
time-based way: you play along with a click at the score's tempo and
meter, and notes land where they fall in time, so a phrase can be played
in instead of entered chord by chord.

## Goals

- A **Record** button starts a take at the cursor's bar, after a count-in.
  **Stop** ends it. The take becomes notation in the part chosen under
  "Into part" (PR 11), as one undoable edit.
- A **metronome click** in the browser, through the computer's speakers or
  headphones, on every felt beat (a dotted quarter in 6/8), with the
  first beat of each bar accented. It follows the score's tempo changes,
  rit. and accel. included. It sounds only while recording (call: not in
  step entry or playback).
- Timing slips are rounded to a **grid** (call: 1/4, 1/8 or 1/16, default
  1/16; no triplets, as the score has no tuplets).

## Non-goals (for now)

- Hearing the other parts while recording (play-along). Later, if wanted.
- Velocity, sustain pedal, tuplets, swing.
- Recording in Play mode, or with no MIDI keyboard enabled (the button
  is disabled; without Web MIDI it isn't shown, like MIDI capture).
- Loop or punch recording, several takes, choosing between takes.
- A click during ordinary playback.

## Anti-goals

- Buttons never move: the Record button has a fixed width whether it
  reads Record or Stop. Only the recording light changes.
- A take never touches other parts, or bars of the chosen part that it
  didn't reach.

## How it behaves

- **Start (call):** at the start of the cursor's bar (bar 1 without a
  cursor). The count-in (call: 0, 1 or 2 bars, default 1) clicks at the
  tempo and meter there. Notes played up to half a grid step early still
  count as on the first beat; anything earlier is dropped.
- **While recording:** keys sound as they do now. Step entry is off, so
  keys aren't also placed at the cursor. The Record button reads Stop,
  and a red light pulses beside it. Escape also stops. The click carries
  on past the score's end at the last tempo.
- **Stop:**
  - Keys still held end at the moment Stop is pressed.
  - The take replaces the chosen part's notes and rests from the start bar
    to the end of the bar where the last played note ends (call: so
    stopping late doesn't wipe bars you didn't play in).
  - Bars are added when the take runs past the end of the score.
  - If nothing was played, nothing changes.
  - Undo takes the whole take back.
- **Turning a take into notation (call: the same rules as MIDI import,
  `DrawMusic.MidiCodec`):**
  - Seconds become ticks through the score's tempo map.
  - Starts and ends round to the grid, so each note is at least one grid
    step long.
  - Overlaps shorter than a sixteenth count as legato and are trimmed.
  - Notes struck together with the same length form a chord, placed in
    the lowest free voice. A chord that finds all four voices busy is
    dropped.
  - Gaps become rests, and notes crossing a barline are tied.
- **Staves:** a two-staff part splits the keys at middle C; a one-staff
  part takes all of them (as in PR 11).
- **Range (call):** keys outside the part's range are left out and the
  flash says how many. This differs from step entry, which refuses the
  whole chord. Losing a whole take for one stray key would be worse.
- **Settings:** the MIDI capture menu gets a Recording section for the
  click (on or off, default on), the count-in and the grid. Like Length,
  these last for the editing session and aren't saved (call).

## Approaches considered

1. **The browser records times; the server does all the musical work
   (chosen).** The server sends the click schedule (beat times in ms from
   the score's tempo map). The browser plays the clicks on the audio
   clock and sends the take back as `[midi, on_ms, off_ms]` on Stop. The
   server turns it into notation with the import's tested rules. One
   source of truth for tempo and notation, and a small hook.
2. **Notes sent live, one by one, as they're played.** Placement would
   be visible while you play, but every note would cost a round trip and
   a re-render while timing matters, and undo would be many steps.
3. **The browser quantizes and builds notes.** This duplicates the
   server's notation rules in JS.

## Shape (for the plan)

- **Refactor first:** move the import's voicing (legato trim, chords,
  voices) out of `MidiCodec` into a shared module, with no change in
  behaviour.
- **Server:**
  - `TempoMap.tick_at/3`, the inverse of `seconds/3`.
  - A click schedule.
  - A take struct parsed from the browser, with limits.
  - `DrawMusic.Music.Recording`, which writes a take into a part.
  - The editor applies it as one edit.
- **Browser:**
  - A click voice in the audio engine.
  - A small metronome module that schedules clicks on the audio clock.
  - A standalone `Editor.MidiRecorder` LiveComponent (the Record/Stop
    button and light) with its own hook. The hook listens to the enabled
    MIDI inputs while recording.
  - The settings in the MIDI capture menu.
  - Help entries.
- **Timing:** Web MIDI timestamps and the audio clock both map to
  `performance.now()`. The click is scheduled so it is heard on the beat
  (allowing for the output latency the browser reports).

## Left to the builder

Click sounds (a short tone, higher on the downbeat); how far ahead clicks
are scheduled; the light's styling; names inside modules.
