// Drawing on the score's overlay (an <svg> over the score, in staff-space
// coordinates): the armed piece's ghost, a chord, dragged notes, the
// selection band and the guide lines of the tie and tempo drags. The
// playhead (class "playhead", by playhead_view.js) and the insertion caret
// (class "insertion-caret", by caret.js) are drawn there too, and clearing
// leaves them.

import {keyAlter, ledgerSteps, stackSpan, staffOf, stepY} from "./geometry"
import {chordAt} from "./chord"
import {playheadSpan} from "./playhead"
import {coverage, zones} from "./zones"

const SVG = "http://www.w3.org/2000/svg"
const ACCIDENTALS = {"-2": "", "-1": "", 0: "", 1: "", 2: ""}
// Chord preview (staff spaces): a second's upper note sits this far right;
// the name sits this far above the top note, at this size.
const SECOND_OFFSET = 1.2
const CHORD_LABEL_GAP = 2
const CHORD_LABEL_SIZE = 1.6
// A note's name (a reading aid) sits this far right of its head, at this size.
const NAME_GAP = 2.2
const NAME_SIZE = 1.6
// The paper-colored outline around each letter (staff spaces).
const NAME_OUTLINE = 0.35
// A band's highlight reaches this far (staff spaces) above the first staff
// and below the last; a staff is four spaces tall.
const BAND_PAD = 1.5
const STAFF_SPACES = 4
// What clear() leaves: lines other modules own.
const KEPT = ["playhead", "insertion-caret"]
// Overlay's zones reach this far (staff spaces) above and below their staff.
const ZONE_PAD = 1
const ZONE_SHADE = 0.06
const ZONE_COVER = 0.18

function element(name, attributes) {
  const el = document.createElementNS(SVG, name)
  Object.entries(attributes).forEach(([k, v]) => el.setAttribute(k, v))
  return el
}

function glyph(char, x, y) {
  const text = element("text", {x, y, "font-family": "Bravura", "font-size": 4})
  text.textContent = char
  return text
}

function ledgerLines(g, geometry, staff, step, x) {
  for (const ledger of ledgerSteps(geometry, staff, step)) {
    const ly = stepY(geometry, staff, ledger)
    g.appendChild(element("line", {x1: x - 0.4, x2: x + 1.6, y1: ly, y2: ly, stroke: "currentColor", "stroke-width": 0.16}))
  }
}

// A note's name ("G♯") beside its head at (x, y) in a system at `systemY`:
// in the selection color, not faded like the ghost, with a thin outline of
// paper so the staff lines don't cut through it.
function nameLabel(systemY, x, y, name) {
  const g = element("g", {transform: `translate(0 ${systemY})`})
  const text = element("text", {
    x: x + NAME_GAP,
    y: y + NAME_SIZE / 3,
    "font-family": "sans-serif",
    "font-size": NAME_SIZE,
    "stroke-width": NAME_OUTLINE,
    "paint-order": "stroke",
  })
  text.style.fill = "var(--score-selection)"
  text.style.stroke = "var(--score-paper)"
  text.textContent = name
  g.appendChild(text)
  return g
}

// A group in a system's coordinates, drawn faded in the score's ink.
function ghostGroup(systemY) {
  const g = element("g", {transform: `translate(0 ${systemY})`, fill: "currentColor", opacity: "0.6"})
  g.style.color = "var(--score-ink)"
  return g
}

function clamp(x, low, high) {
  return Math.min(high, Math.max(low, x))
}

// A zone's rectangle, from x0 to x1, `height` tall from y, in `fill`.
function zoneRect(y, x0, x1, height, fill, opacity) {
  return element("rect", {x: x0, y, width: Math.max(0, x1 - x0), height, fill, "fill-opacity": opacity})
}

export class Overlay {
  constructor(svg) {
    this.svg = svg
  }

  setViewBox(viewBox) {
    this.svg.setAttribute("viewBox", viewBox)
  }

  // Pointer → staff-space coordinates of the score's viewBox. The score is
  // drawn in pieces; the overlay spans them all with the whole viewBox.
  toScore(e) {
    const point = this.svg.createSVGPoint()
    point.x = e.clientX
    point.y = e.clientY
    return point.matrixTransform(this.svg.getScreenCTM().inverse())
  }

  // Empties it, all but the playhead and the insertion caret.
  clear() {
    for (const child of [...this.svg.children]) if (!KEPT.some(name => child.classList.contains(name))) child.remove()
  }

  // The armed piece drawn where it would land (`t`, from placementAt), with
  // ledger lines and the accidental a modifier adds, and `name` beside a
  // note if given; a chord's notes (and its name), if one is armed.
  ghost(geometry, armed, t, name = null) {
    this.clear()
    if (t.zoned) this.zones(geometry, armed, t)
    const g = ghostGroup(t.system.y)
    const x = t.ghostX
    const chord = chordAt(armed, t, geometry.sf)
    if (chord) {
      drawChord(g, geometry, armed, t, x, chord)
      return this.svg.appendChild(g)
    }

    const rest = armed.kind === "rest"
    const middle = staffOf(geometry, t.staff).top_step - 4
    const y = stepY(geometry, t.staff, rest ? middle : t.step)

    if (!rest) {
      ledgerLines(g, geometry, t.staff, t.step, x)
      const alter = t.modifier ?? armed.alter
      if (alter !== null && alter !== undefined) g.appendChild(glyph(ACCIDENTALS[alter], x - 1.3, y))
    }

    g.appendChild(glyph(armed.glyph, x, y))
    this.svg.appendChild(g)
    if (name && !rest) this.svg.appendChild(nameLabel(t.system.y, x, y, name))
  }

  // Dragged notes' heads where they would land (`targets`, in `system`),
  // with their ledger lines and any accidental they'd have against the key;
  // `named` (a target) gets its name beside it.
  draggedNotes(geometry, system, targets, named = null) {
    this.clear()
    const g = ghostGroup(system.y)

    let label = null
    for (const t of targets) {
      const y = stepY(geometry, t.staff, t.step)
      ledgerLines(g, geometry, t.staff, t.step, t.x)
      if (t.alter !== keyAlter(geometry.sf, t.step)) g.appendChild(glyph(ACCIDENTALS[t.alter], t.x - 1.3, y))
      g.appendChild(glyph(t.el.textContent, t.x, y))
      if (named && t.id === named.id) label = nameLabel(system.y, t.x, y, named.name)
    }
    this.svg.appendChild(g)
    if (label) this.svg.appendChild(label)
  }

  // Overlay's zones on the staff under the pointer (`t`, from placementAt):
  // the bar's zones alternately shaded, and the time the armed piece would
  // cover from its zone highlighted (into the next bar for a piece tied
  // over the bar line).
  zones(geometry, armed, t) {
    const top = staffOf(geometry, t.staff).top - ZONE_PAD
    const height = STAFF_SPACES + 2 * ZONE_PAD

    for (const zone of zones(t.measure, armed.grid).filter((z) => z.shaded)) {
      this.svg.appendChild(zoneRect(t.system.y + top, zone.x0, zone.x1, height, "var(--score-ink)", ZONE_SHADE))
    }
    for (const span of coverage(geometry, t.measure, t.offset, armed.ticks)) {
      const system = geometry.systems.find((s) => s.measures.includes(span.measure))
      this.svg.appendChild(zoneRect(system.y + top, span.x0, span.x1, height, "var(--score-selection)", ZONE_COVER))
    }
  }

  // A dashed guide line, from a tie's start to the pointer.
  guide(x1, y1, x2, y2) {
    this.clear()
    const dashes = {stroke: "var(--score-selection)", "stroke-width": 0.2, "stroke-dasharray": "0.5 0.3"}
    this.svg.appendChild(element("line", {x1, y1, x2, y2, ...dashes}))
  }

  // Where a dragged tempo mark would land: a dashed line down `system` at `x`.
  tempoGuide(geometry, system, x) {
    const {top, bottom} = playheadSpan(geometry)
    this.guide(x, system.y + top - 2, x, system.y + bottom)
  }

  // The band, drawn like a text selection: from `first` ({at, x}) to the
  // end of its line, whole lines between, and the last line up to `last`.
  band(geometry, first, last) {
    this.clear()
    const systems = geometry.systems
    const from = systems.indexOf(first.at.system)
    const to = systems.indexOf(last.at.system)
    const stack = stackSpan(geometry)
    const top = stack.top - BAND_PAD
    const bottom = stack.bottom + BAND_PAD

    for (let i = from; i <= to; i++) {
      const system = systems[i]
      const measures = system.measures
      const lineStart = measures[0].x
      const lineEnd = measures[measures.length - 1].x + measures[measures.length - 1].width
      const x0 = i === from ? clamp(first.x, lineStart, lineEnd) : lineStart
      const x1 = i === to ? clamp(last.x, lineStart, lineEnd) : lineEnd
      this.svg.appendChild(
        element("rect", {
          x: x0,
          y: system.y + top,
          width: Math.max(0, x1 - x0),
          height: bottom - top,
          fill: "var(--score-selection)",
          "fill-opacity": 0.12,
          stroke: "var(--score-selection)",
          "stroke-width": 0.1,
        }),
      )
    }
  }
}

// A chord's noteheads where they'll land: ledger lines, the accidentals
// the key doesn't already give, a second's upper note set off to the
// right, and the chord's name above it.
function drawChord(g, geometry, armed, t, x, chord) {
  let previous = null
  let top = Infinity

  for (const tone of chord.tones) {
    const y = stepY(geometry, t.staff, tone.step)
    const nx = previous !== null && tone.step - previous.step === 1 && !previous.shifted ? x + SECOND_OFFSET : x
    previous = {step: tone.step, shifted: nx !== x}
    top = Math.min(top, y)

    ledgerLines(g, geometry, t.staff, tone.step, nx)
    if (tone.alter !== keyAlter(geometry.sf, tone.step)) g.appendChild(glyph(ACCIDENTALS[tone.alter], x - 1.3, y))
    g.appendChild(glyph(armed.glyph, nx, y))
  }

  const label = element("text", {x, y: top - CHORD_LABEL_GAP, "font-family": "sans-serif", "font-size": CHORD_LABEL_SIZE})
  label.textContent = chord.label
  g.appendChild(label)
}
