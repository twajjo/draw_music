# The Mixer: mute, solo, volume and "Hear as" per part (parts and arrangements, PR 15)

Approved: 2026-12-15. Plan: `plans/parts-arrangements.md`, milestone F.

## Intent
These are listening controls for practising: solo the flute to learn its
line, mute your own part to play along, turn the piano down, or hear one
part as another instrument. They change nothing in the piece, are never
saved, and exports ignore them.

## Goals
- **A Mixer button** in Play mode's transport controls opens a popover
  (the button never moves). The popover has one row per part, in score
  order, each with:
  - **M:** mute;
  - **S:** solo;
  - **a volume slider,** 0–100%, starting at 100%;
  - **a "Hear as" menu** (15b).
- **An "All parts" row** at the top of the popover (15b). Its "Hear as"
  sets every part's. It shows "Mixed" when the parts differ, and "Each
  part's own" when none is set. The "Hear all parts as" picker under the
  transport stays, always in view, as the same setting (it lives in the
  Mixer component and sets the same thing), so the two can never
  conflict. (Changed at review: removing it hid a quick control.)
- **Who sounds:** a part sounds when it isn't muted and, if any part is
  soloed, it's one of them.
- **What the controls affect:**
  - mute, solo and volume affect Play only (the transport's playback);
  - placing, drag and MIDI key tones always sound, at full volume;
  - "Hear as" applies to every sound, as "Hear all parts as" does now.
- **Changes are heard almost at once,** mid-Play too: the engine applies
  them to the notes it schedules next.
- **The mix lasts while the editor is open,** and reloading resets it.
  Parts added later start at the defaults, and removed parts drop out of
  the mix.

## Non-goals
- Saving the mix, or writing it into exports.
- Pan, effects, or per-note dynamics.

## Approaches
- **A. A Mixer popover from a button beside the transport's controls,
  with an All-parts row replacing "Hear all parts as" (chosen).**
- B. Per-part rows only, keeping "Hear all parts as" in the transport.
  Rejected: two controls for one thing could contradict each other.
- C. A panel always visible in Play mode. Rejected: it takes room from the
  music and shifts the layout.

## How (decided with the user)
- **Volume and mute work on each note, not on each player.** The engine's
  players are shared by instrument (two piano parts share one piano), so
  a per-part gain can't sit on a player. The scheduler instead skips a
  silent part's notes, and scales each note's velocity by its part's
  volume.
- **The mix is held on the server.** "Hear as" needs it there, because the
  server picks each instrument's source (installed samples or the
  synth).
- **The Mixer is its own standalone LiveComponent** (the transport is 587
  lines). It reports one result to the editor, `{:mix, mix}`. The editor
  passes the mix to the transport, which adds each part's volume and
  whether it sounds to the instrument table (`PartSounds`, the
  `data-instruments` the engine loads).

## Calls left to the builder (made here)
- **The volume scale:** a note's velocity is the engine's usual velocity
  times the volume, so 0% is silent.
- **Muting every part,** or soloing nothing that is left, is allowed:
  Play then sounds nothing, and nothing is refused.
- **"Hear as" on the All-parts row** offers "Each part's own" and the
  instrument list. Each part's row offers "Its own" (the part's
  instrument) and the same list.

## PRs
- **15a:** the Mixer with mute, solo and volume; the table carries them,
  and the engine honours them in Play.
- **15b:** "Hear as" per part and the All-parts row. The transport's
  "Hear all parts as" menu moves into the Mixer component, as the All
  parts setting in view, and the help is updated.
