// The editor's audio engine (one, `sharedAudio()`): plays the timed events
// Editor.Transport sends, each on its part's instrument (players.js), and
// the score's drag tones, the MIDI keys and the recorder's click.
// Pause, resume, rewind and loop happen here, on the audio clock. Notes
// light up (`.playing`) while they sound.
//
// Notes are handed to their players only a short way ahead (LOOKAHEAD),
// from the animation-frame tick, so pausing or stopping only has to
// silence the few notes already handed over; nothing is left queued to
// sound later.
//
// There is one AudioContext, and Tone.js runs on it too, so every
// instrument, the synth and the click keep the same time.

import * as Tone from "tone"
import {Players} from "@/js/score_editor/players"

// Scheduling starts this far ahead of "now" (seconds), so the first note isn't clipped.
const LEAD_IN = 0.05
// How far ahead of the clock notes are handed to the player (seconds).
// Once handed over they're timed by the audio thread, so the page being
// busy (a long score keeps it so) can't make them late. Pausing still
// silences everything handed over.
const LOOKAHEAD = 1.5
// Notes are handed over from a timer as well as on each frame: frames stop
// while the tab is hidden, and stall while the page is busy.
const SCHEDULE_EVERY_MS = 100

// A metronome click: a short tone, higher on a bar's first beat.
const CLICK_HZ = 1047
const ACCENT_HZ = 1568
const CLICK_SECONDS = 0.03
const CLICK_GAIN = 0.4
// An exponential fade can't reach zero.
const SILENT_GAIN = 0.0001

// Until someone listens, the engine's reports go nowhere.
const ignore = () => {
  return undefined
}

// The editor's one engine, shared by the transport (playback, audition),
// the score (drag tones), the MIDI menu and the recorder.
let shared = null

export function sharedAudio() {
  if (!shared) shared = new Audio()
  return shared
}

// Leaving the editor: stop, and free the audio objects.
export function releaseSharedAudio() {
  if (shared) shared.destroy()
  shared = null
}

export class Audio {
  constructor() {
    // Made now, suspended until `unlock()`; Tone's synths use it too.
    this.context = new AudioContext()
    Tone.setContext(this.context)
    // Tone's wrapper of the context, with its own worker clock: disposed
    // with the engine.
    this.tone = Tone.getContext()
    this.players = new Players()
    // Each part's player for the Play under way (`spanPlayer`).
    this.spanPlayers = new Map()
    this.listen({})
    this.events = []
    this.loop = false
    this.state = "idle"
    this.frame = null
    this.generation = 0
  }

  // onState(state, source): "loading" | "ready" | "fallback" | "playing" | "paused" | "idle".
  // onEnded(): the span played to its end.
  // onTick(seconds): how far into the span playback is, each frame; null
  // once it stops (a pause leaves the last position).
  listen({onState = ignore, onEnded = ignore, onTick = ignore}) {
    this.onState = onState
    this.onEnded = onEnded
    this.onTick = onTick
    this.players.listen((state, source) => this.onState(state, source))
  }

  // Browsers only allow audio after a user gesture: the hook calls this on
  // the first pointer press, so the clock is running before Play.
  async unlock() {
    await Promise.all([Tone.start(), this.context.resume()])
  }

  now() {
    return this.context.currentTime
  }

  // Loads the parts' instruments (DrawMusicWeb.Score.PartSounds). A span
  // already playing goes on; a new instrument sounds from the next Play.
  load(table) {
    this.players.load(this.context, table, this.state === "idle")
  }

  // `span` is the span's length in seconds (rests included), so a loop
  // comes round in time; playing starts `at` seconds in, and a loop goes
  // round the whole span.
  async play(events, span, loop, at = 0) {
    this.stop()
    this.spanPlayers = new Map()
    const generation = ++this.generation
    this.events = [...events].sort((a, b) => a.start - b.start)
    this.span = span
    this.loop = loop
    await this.unlock()
    if (generation !== this.generation) return
    this.startSpan(at)
  }

  // `quiet`: the page paused it at once, and the server, told by the same
  // key or click, already knows; reporting it too would race that.
  pause(quiet = false) {
    if (this.state !== "playing") return
    this.elapsed = this.now() - this.t0
    this.silence()
    this.setState("paused", quiet)
  }

  async resume() {
    if (this.state !== "paused") return
    const generation = ++this.generation
    await this.unlock()
    if (generation !== this.generation) return
    this.startSpan(this.elapsed)
  }

  rewind() {
    if (this.state === "playing") {
      this.silence()
      return this.startSpan(0)
    }
    this.elapsed = 0
    if (this.state === "paused") this.onTick(0)
  }

  // Seconds into the span: where it is playing, or where it's paused.
  position() {
    if (this.state === "playing") return Math.max(0, this.now() - this.t0)
    return this.elapsed || 0
  }

  // Jumps to `at` seconds into the span: playing carries on from there,
  // paused waits there.
  seek(at) {
    if (this.state === "playing") {
      this.silence()
      return this.startSpan(at)
    }
    if (this.state !== "paused") return
    this.elapsed = at
    this.onTick(at)
  }

  setLoop(on) {
    this.loop = on
  }

  stop(quiet = false) {
    this.generation++
    this.silence()
    this.events = []
    this.elapsed = 0
    if (this.state !== "idle") this.setState("idle", quiet)
    this.players.prune()
    this.onTick(null)
  }

  // Sounds a chord at once, each note on its part's instrument, with no
  // highlighting or state change.
  async audition(events) {
    await this.unlock()
    const at = this.now() + LEAD_IN
    for (const ev of events) this.players.playerFor(ev.part_id).start(ev.midi, at + ev.start, ev.duration)
  }

  // A short tone (or chord) while placing or dragging, or a MIDI key, on
  // `partId`'s instrument (the first part's without one); it doesn't touch
  // playback.
  async preview(midis, duration, partId = null) {
    await this.unlock()
    const player = this.players.playerFor(partId)
    const at = this.now()
    for (const midi of midis) player.start(midi, at, duration)
  }

  // A metronome click at `atContextSeconds` (on the audio clock; see
  // `contextTimeAt`), on its own oscillator, apart from the instruments.
  // Gives the oscillator, so a stopped take can cut it off.
  click(atContextSeconds, accent) {
    const context = this.context
    const oscillator = context.createOscillator()
    const gain = context.createGain()
    oscillator.frequency.value = accent ? ACCENT_HZ : CLICK_HZ
    gain.gain.setValueAtTime(CLICK_GAIN, atContextSeconds)
    gain.gain.exponentialRampToValueAtTime(SILENT_GAIN, atContextSeconds + CLICK_SECONDS)
    oscillator.connect(gain).connect(context.destination)
    oscillator.start(atContextSeconds)
    oscillator.stop(atContextSeconds + CLICK_SECONDS)
    return oscillator
  }

  // The audio-clock time that is heard at the `performance.now()` moment
  // `performanceMs`: what to schedule a sound at so it's heard then. The
  // output timestamp already allows for the output's latency; without one,
  // it is taken off by hand.
  contextTimeAt(performanceMs) {
    const context = this.context
    const stamp = context.getOutputTimestamp ? context.getOutputTimestamp() : null
    if (stamp && stamp.contextTime > 0 && stamp.performanceTime > 0) {
      return stamp.contextTime + (performanceMs - stamp.performanceTime) / 1000
    }
    return context.currentTime + (performanceMs - performance.now() - this.outputLatencyMs()) / 1000
  }

  // How long a sound takes from the audio clock to the speakers (ms).
  outputLatencyMs() {
    const context = this.context
    return (context.outputLatency || context.baseLatency || 0) * 1000
  }

  // Starts (or restarts) the span `from` seconds in. A note already under
  // way at `from` sounds for what is left of it.
  startSpan(from) {
    this.t0 = this.now() + LEAD_IN - from
    this.next = this.events.findIndex((ev) => ev.start + ev.duration > from)
    if (this.next === -1) this.next = this.events.length
    this.from = from
    this.lit = []
    this.setState("playing")
    this.timer = setInterval(() => this.schedule(), SCHEDULE_EVERY_MS)
    this.tick()
  }

  // Hands over the notes due within LOOKAHEAD, each to its part's player,
  // and at the end of the span loops or stops. Runs on a timer and on each
  // frame. Gives how far into the span playback is, or null once it has
  // ended.
  schedule() {
    const at = this.now() - this.t0

    if (at >= this.span && this.loop) {
      // The next time round starts exactly a span later, with no gap.
      this.t0 += this.span
      this.next = 0
      this.from = 0
      this.unlight()
      return this.schedule()
    }

    if (at >= this.span) {
      this.stop()
      this.onEnded()
      return null
    }

    while (this.next < this.events.length && this.events[this.next].start < at + LOOKAHEAD) {
      const ev = this.events[this.next++]
      const start = Math.max(ev.start, this.from)
      // The Mixer, read as each note is handed over, so a change is heard
      // from the next notes, mid-Play too.
      const {audible, loudness} = this.players.mixFor(ev.part_id)
      if (audible) {
        this.spanPlayer(ev.part_id).start(ev.midi, this.t0 + start, ev.start + ev.duration - start, loudness)
      }
      const elements = ev.ids.map((id) => document.getElementById(`note-${id}`)).filter(Boolean)
      this.lit.push({ev, elements, on: false})
    }
    return at
  }

  // A part keeps one player for the whole Play, pause and loop included,
  // the one it had at its first note: if its instrument was still loading
  // then, it stays on the synth until the next Play.
  spanPlayer(partId) {
    if (!this.spanPlayers.has(partId)) this.spanPlayers.set(partId, this.players.playerFor(partId))
    return this.spanPlayers.get(partId)
  }

  // Each frame: schedule, light the notes sounding and move the playhead.
  // Only notes handed over and not yet finished are looked at (`lit`): a
  // long piece has tens of thousands, and touching them all every frame
  // stalls the page.
  tick() {
    const at = this.schedule()
    if (at === null) return

    this.lit = this.lit.filter((note) => {
      const end = note.ev.start + note.ev.duration
      const on = at >= note.ev.start && at < end
      if (on !== note.on) note.elements.forEach((el) => el.classList.toggle("playing", on))
      note.on = on
      return at < end
    })
    // Before the lead-in has passed, `at` is just below 0.
    this.onTick(Math.max(0, at))
    this.frame = requestAnimationFrame(() => this.tick())
  }

  silence() {
    if (this.frame) cancelAnimationFrame(this.frame)
    this.frame = null
    clearInterval(this.timer)
    this.timer = null
    this.players.stop()
    this.unlight()
  }

  unlight() {
    for (const note of this.lit || []) if (note.on) note.elements.forEach((el) => el.classList.remove("playing"))
    this.lit = []
  }

  // Leaving the editor: stop, and free the audio objects.
  destroy() {
    this.silence()
    this.players.dispose()
    // Stops Tone's clock and closes the AudioContext.
    this.tone.dispose()
  }

  setState(state, quiet = false) {
    this.state = state
    if (!quiet) this.onState(state, null)
  }
}
