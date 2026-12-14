// A recording's click (Editor.MidiRecorder). The server's schedule gives
// each click as [at_ms, accent?], in ms from the take's start (negative in
// the count-in); past the last one it goes on every `beatMsAfter`,
// accenting every `beatsPerBar`. Clicks are handed to the audio clock a
// short way ahead from a timer, so they keep time however busy the page is.
// Unsounded (`sounding` false), it schedules nothing.

// How far ahead clicks are handed to the audio clock (ms).
const AHEAD_MS = 200
// How often the timer looks ahead (ms).
const EVERY_MS = 25
// A click due longer ago than this (the page stalled) is skipped (ms).
const LATE_MS = 20
// If the server sent no usable beat, a beat at 120 a minute (ms).
const FALLBACK_BEAT_MS = 500

export class Metronome {
  constructor(audio, {clicks, beatMsAfter, beatsPerBar, startPerfMs, sounding}) {
    this.audio = audio
    this.clicks = clicks
    this.beatMsAfter = beatMsAfter > 0 ? beatMsAfter : FALLBACK_BEAT_MS
    this.beatsPerBar = beatsPerBar > 0 ? beatsPerBar : 1
    this.startPerfMs = startPerfMs
    this.sounding = sounding
    this.next = 0
    this.pending = []

    const last = clicks.length - 1
    this.lastMs = last >= 0 ? clicks[last][0] : -this.beatMsAfter
    const lastAccent = clicks.map(([_atMs, accent]) => accent).lastIndexOf(true)
    this.beatsSinceAccent = lastAccent >= 0 ? last - lastAccent : 0
  }

  start() {
    this.timer = setInterval(() => this.schedule(), EVERY_MS)
    this.schedule()
  }

  // Stops the clock, and cuts off the clicks already handed over.
  stop() {
    clearInterval(this.timer)
    this.timer = null
    for (const click of this.pending) {
      try {
        click.stop()
      } catch (_error) {
        // Already over.
      }
    }
    this.pending = []
  }

  // Hands over every click due before AHEAD_MS from now.
  schedule() {
    const nowMs = performance.now()
    // A click is scheduled its output latency before it's heard.
    const horizonMs = nowMs + AHEAD_MS + this.audio.outputLatencyMs()
    let beat = this.beatAt(this.next)

    while (this.startPerfMs + beat.atMs < horizonMs) {
      const atPerfMs = this.startPerfMs + beat.atMs
      if (this.sounding && atPerfMs >= nowMs - LATE_MS) {
        this.pending.push(this.audio.click(this.audio.contextTimeAt(atPerfMs), beat.accent))
      }
      this.next++
      beat = this.beatAt(this.next)
    }
    // Only the last few can still be sounding.
    this.pending = this.pending.slice(-8)
  }

  // The n-th click: from the server's list, then on at the last beat's pace.
  beatAt(n) {
    if (n < this.clicks.length) {
      const [atMs, accent] = this.clicks[n]
      return {atMs, accent}
    }
    const past = n - this.clicks.length + 1
    return {
      atMs: this.lastMs + past * this.beatMsAfter,
      accent: (this.beatsSinceAccent + past) % this.beatsPerBar === 0,
    }
  }
}
