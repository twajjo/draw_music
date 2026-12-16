// The instruments the parts play on, for the audio engine (audio.js): one
// player per distinct source, so two parts on the same instrument share
// it. The table comes from the transport's data-instruments
// (DrawMusicWeb.Score.PartSounds): {parts: {[partId]: {source,
// volume_percent, audible}}, default: source}, each source {kind:
// "splendid" | "soundfont" | "synth", url, name, program}. A part with no
// entry plays on `default`, heard at full volume. The Mixer's volume and
// audible apply in Play only (`mixFor`).
//
// Every player runs on the one AudioContext the engine gives, Tone's synth
// included, so all of them keep the same time. A player still loading
// sounds on a shared synth meanwhile.

import * as Tone from "tone"
import {Scheduler, Soundfont, SplendidGrandPiano} from "smplr"

// smplr queues notes further ahead than its own lookahead (200 ms by
// default) and hands them to the audio thread from a timer on the page's
// thread; a busy page then makes them late. A longer lookahead passes ours
// straight through.
const SMPLR_LOOKAHEAD_MS = 2000

// A sawtooth has the overtones small speakers need to make bass notes heard
// (a triangle's low notes are mostly fundamental, which they can't play).
const SYNTH_OPTIONS = {
  oscillator: {type: "sawtooth"},
  envelope: {attack: 0.01, decay: 0.2, sustain: 0.5, release: 0.4},
}
// The sawtooth is much louder than the triangle was (decibels).
const SYNTH_VOLUME = -12

const newSynth = () => {
  const synth = new Tone.PolySynth(Tone.Synth, SYNTH_OPTIONS).toDestination()
  synth.volume.value = SYNTH_VOLUME
  return synth
}

// A note's loudness at full volume: smplr's own default velocity (of 127).
const FULL_VELOCITY = 100

// The built-in fallback: a Tone.js synth. Stopping disposes it (that also
// cancels attacks it has scheduled) and starts a fresh one. Each player's
// start takes a loudness from 0 to 1 (1 if not given).
function synthPlayer() {
  let synth = newSynth()

  return {
    start: (midi, time, duration, loudness = 1) => {
      synth.triggerAttackRelease(Tone.Frequency(midi, "midi").toFrequency(), duration, time, loudness)
    },
    stop: () => {
      synth.dispose()
      synth = newSynth()
    },
    dispose: () => {
      synth.dispose()
    },
  }
}

// A smplr instrument. Each started note's stop function cancels it whether
// it is sounding or still waiting in smplr's own scheduler.
function smplrPlayer(instrument) {
  let stops = []

  return {
    start: (midi, time, duration, loudness = 1) => {
      // smplr's loudness goes as the velocity squared, the synth's straight
      // with it: the square root makes the Mixer's slider the same on both.
      const velocity = Math.round(FULL_VELOCITY * Math.sqrt(loudness))
      stops.push(instrument.start({note: midi, time, duration, velocity}))
    },
    stop: () => {
      stops.forEach((stopNote) => stopNote())
      stops = []
    },
    dispose: () => {
      instrument.dispose()
    },
  }
}

async function loadSmplr(context, source) {
  const scheduler = new Scheduler(context, {lookaheadMs: SMPLR_LOOKAHEAD_MS})
  const instrument =
    source.kind === "splendid"
      ? new SplendidGrandPiano(context, {baseUrl: source.url, scheduler})
      : new Soundfont(context, {instrumentUrl: source.url, scheduler})
  await instrument.ready
  return smplrPlayer(instrument)
}

// One player per source: the same kind, files and program.
const sourceKey = (source) => {
  return `${source.kind}:${source.url}:${source.program}`
}

const ignore = () => {
  return undefined
}

export class Players {
  // onState(state, source): "loading" while any source loads, "ready" once
  // none does, "fallback" for each source that plays on the synth.
  constructor(onState = ignore) {
    this.onState = onState
    this.entries = new Map() // key → {source, player: null while loading}
    this.table = {parts: {}, default: null}
    this.pending = 0
    this.synth = null
  }

  listen(onState) {
    this.onState = onState
  }

  // Loads the table's sources not loaded yet. With `idle`, players no part
  // uses any more are let go; while a span plays they wait for the next
  // load or `prune()`.
  load(context, table, idle) {
    this.table = table
    for (const source of this.sources()) {
      const key = sourceKey(source)
      if (!this.entries.has(key)) this.add(context, key, source)
    }
    if (idle) this.prune()
  }

  // How a part is heard in Play: {audible, loudness} (0 to 1), as the
  // Mixer set it; a part with no entry at full volume.
  mixFor(partId) {
    const sound = this.table.parts[partId]
    if (!sound) return {audible: true, loudness: 1}
    return {audible: sound.audible && sound.volume_percent > 0, loudness: sound.volume_percent / 100}
  }

  // The player for a part's sounds: its own once loaded, else the synth.
  playerFor(partId) {
    const sound = this.table.parts[partId]
    const source = (sound && sound.source) || this.table.default
    const entry = source && this.entries.get(sourceKey(source))
    return (entry && entry.player) || this.sharedSynth()
  }

  // Silences every player.
  stop() {
    for (const {player} of this.entries.values()) if (player) player.stop()
    if (this.synth) this.synth.stop()
  }

  // Lets go of players no part uses.
  prune() {
    const wanted = new Set(this.sources().map(sourceKey))
    for (const [key, entry] of this.entries) {
      if (wanted.has(key)) continue
      if (entry.player) entry.player.dispose()
      this.entries.delete(key)
    }
  }

  // Leaving the editor: every player let go, and loads still under way
  // report nothing when they finish.
  dispose() {
    for (const {player} of this.entries.values()) if (player) player.dispose()
    if (this.synth) this.synth.dispose()
    this.entries.clear()
    this.synth = null
    this.onState = ignore
  }

  // The distinct sources the table names.
  sources() {
    const parts = Object.values(this.table.parts).map((sound) => sound.source)
    const all = [this.table.default, ...parts].filter(Boolean)
    return [...new Map(all.map((source) => [sourceKey(source), source])).values()]
  }

  sharedSynth() {
    if (!this.synth) this.synth = synthPlayer()
    return this.synth
  }

  async add(context, key, source) {
    const entry = {source, player: null}
    this.entries.set(key, entry)

    if (source.kind === "synth") {
      entry.player = synthPlayer()
      return this.onState("fallback", source)
    }

    if (this.pending++ === 0) this.onState("loading", source)
    let fellBack = false
    try {
      entry.player = await loadSmplr(context, source)
    } catch (_error) {
      entry.player = synthPlayer()
      fellBack = true
    }
    // Let go of while it loaded (no part wants it, or the editor closed):
    // nothing to report.
    const wanted = this.entries.get(key) === entry
    if (!wanted) entry.player.dispose()
    if (wanted && fellBack) this.onState("fallback", source)
    if (--this.pending === 0) this.onState("ready", source)
  }
}
