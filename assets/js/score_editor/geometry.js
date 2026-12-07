// Pointer position (in the score's staff-space units) → musical position,
// from the geometry the server sends with every render (EditorSupport.Geometry).
// Pure functions: no DOM.

// Steps of A0 and C8: the piano's range.
export const MIN_STEP = 5
export const MAX_STEP = 56

const SEMITONES = [0, 2, 4, 5, 7, 9, 11]
const SHARP_ORDER = [3, 0, 4, 1, 5, 2, 6] // F C G D A E B
const FLAT_ORDER = [6, 2, 5, 1, 4, 0, 3] // B E A D G C F
// A staff is four spaces tall.
const STAFF_SPACES = 4

const mod = (n, m) => ((n % m) + m) % m

// The staff a key names ({key, part, top, top_step}; the score's staves
// are `geometry.staves`, top to bottom, each named by its key:
// "<part id>:<kind>").
export function staffOf(geometry, key) {
  return geometry.staves.find((s) => s.key === key)
}

// The top of a system's first staff and the bottom of its last, relative
// to the system.
export function stackSpan(geometry) {
  const staves = geometry.staves
  return {top: staves[0].top, bottom: staves[staves.length - 1].top + STAFF_SPACES}
}

// The system a y falls in: the one whose staves are closest.
function systemAt(geometry, y) {
  const {top, bottom} = stackSpan(geometry)
  let best = null
  for (const system of geometry.systems) {
    const distance = Math.abs(y - (system.y + (top + bottom) / 2))
    if (!best || distance < best.distance) best = {system, distance}
  }
  return best && best.system
}

// The measure of a system that x falls in (the first or last beyond them).
export function measureAt(system, x) {
  const measures = system.measures
  return (
    measures.find((m) => x >= m.x && x < m.x + m.width) ||
    (x < measures[0].x ? measures[0] : measures[measures.length - 1])
  )
}

// {system, measure, offset, staff, step} for a point, or null without
// systems. Between the staves, the closer staff wins.
export function locate(geometry, x, y) {
  const system = systemAt(geometry, y)
  if (!system) return null

  const {staff, step} = staffStepAt(geometry, system, y)
  const measure = measureAt(system, x)
  const offset = Math.min(measure.capacity - 1, Math.max(0, offsetAt(measure, x)))

  return {system, measure, offset, staff, step}
}

// A measure's linear stretches (as MeasureGeometry): each column to the
// start of the next column's insertion gap, the last to the content's end.
function segments(measure) {
  const {columns} = measure
  return columns.map((column, i) => {
    const next = columns[i + 1]
    const to = next ? {offset: next.offset, x: next.x - measure.gap} : {offset: measure.capacity, x: measure.content_end}
    return [column, to]
  })
}

// Ticks into the measure at x; in an insertion gap, the next column's offset.
export function offsetAt(measure, x) {
  const all = segments(measure)
  const [from, to] = all.find(([, end]) => x < end.x) || all[all.length - 1]
  if (x <= from.x) return from.offset
  return from.offset + ((x - from.x) / (to.x - from.x)) * (to.offset - from.offset)
}

// x of `offset` ticks into the measure.
export function xAt(measure, offset) {
  if (measure.columns.length === 0) return measure.content_x + offset * measure.scale
  const all = segments(measure)
  const [from, to] = all.find(([, end]) => offset < end.offset) || all[all.length - 1]
  return from.x + ((offset - from.offset) / (to.offset - from.offset)) * (to.x - from.x)
}

// The notes and rests on `staff` in the measure, as {offset, x}, where
// they're drawn: its columns, except that a bar rest (a lone whole rest,
// centred in the bar) is where it's drawn, not at beat 1.
export function staffItems(geometry, measure, staff) {
  if (measure.bar_rests.includes(staff)) return [{offset: 0, x: barRestX(geometry, measure)}]
  return measure.columns.filter((c) => c.staves.includes(staff))
}

// x of the measure's bar rest; mirrors Rests.bar_rest (lib/draw_music/engraving/rests.ex).
function barRestX(geometry, measure) {
  return measure.x + (measure.width - geometry.bar_rest_width) / 2
}

// Insert: the item (staffItems) a click at x goes in front of (the first
// whose head ends right of x), or null past the last one.
export function insertColumn(items, x, head) {
  return items.find((c) => x < c.x + head) || null
}

// y of the middle of the gap between two staves, one above the other,
// relative to a system.
function gapMiddle(upper, lower) {
  return (upper.top + STAFF_SPACES + lower.top) / 2
}

// The step at y (relative to its system) on a staff, wherever y is.
function stepAt(staff, y) {
  return staff.top_step - Math.round((y - staff.top) * 2)
}

// The staff a moved note at `step` belongs on (as StaffCrossing.staff_for):
// each staff keeps the notes on its half of the gap to the next staff of
// its part (the treble staff down to D3, the bass staff up to B4); past
// that, that staff. A note never leaves its part.
export function staffFor(geometry, key, step) {
  const staves = geometry.staves
  const i = staves.findIndex((s) => s.key === key)
  const staff = staves[i]
  const above = staves[i - 1]
  const below = staves[i + 1]

  if (below && below.part === staff.part && step < stepAt(staff, gapMiddle(staff, below))) return below.key
  if (above && above.part === staff.part && step > stepAt(staff, gapMiddle(above, staff))) return above.key
  return key
}

// The staff and step at y in a given system: the staff whose half of the
// gap y is in, nearest the pointer. For one dragged note, only its own
// part's staves (`part`), which is where the note will stay when let go.
export function staffStepAt(geometry, system, y, part) {
  const staves = part === undefined ? geometry.staves : geometry.staves.filter((s) => s.part === part)
  const at = y - system.y
  const nearest = staves.find((s, i) => i === staves.length - 1 || at < gapMiddle(s, staves[i + 1]))
  const staff = nearest.key
  return {staff, step: stepOnStaff(geometry, system, staff, y)}
}

// The step at y on a given staff of a system (no switching staves), for
// dragging several notes up and down together.
export function stepOnStaff(geometry, system, key, y) {
  const raw = stepAt(staffOf(geometry, key), y - system.y)
  return Math.min(MAX_STEP, Math.max(MIN_STEP, raw))
}

// The step a notehead drawn at y (relative to its system) sits on.
export function stepAtY(geometry, key, y) {
  return stepAt(staffOf(geometry, key), y)
}

// The grid position nearest `offset`, leaving room for the value.
export function snap(offset, grid, capacity) {
  const latest = Math.max(0, Math.floor((capacity - grid) / grid) * grid)
  return Math.min(latest, Math.round(offset / grid) * grid)
}

// The alteration the key gives a step's letter.
export function keyAlter(sf, step) {
  const letter = mod(step, 7)
  if (sf > 0) return SHARP_ORDER.slice(0, sf).includes(letter) ? 1 : 0
  if (sf < 0) return FLAT_ORDER.slice(0, -sf).includes(letter) ? -1 : 0
  return 0
}

// MIDI number of a step with an alteration (null: the key's).
export function pitchOf(step, alter, sf) {
  const octave = Math.floor(step / 7)
  const natural = 12 * (octave + 1) + SEMITONES[mod(step, 7)]
  return natural + (alter ?? keyAlter(sf, step))
}

// y of a step on a staff, relative to its system.
export function stepY(geometry, key, step) {
  const staff = staffOf(geometry, key)
  return staff.top + (staff.top_step - step) / 2
}

// Steps of the ledger lines a step needs on its staff.
export function ledgerSteps(geometry, key, step) {
  const top = staffOf(geometry, key).top_step
  const bottom = top - 8
  const steps = []
  for (let s = top + 2; s <= step; s += 2) steps.push(s)
  for (let s = bottom - 2; s >= step; s -= 2) steps.push(s)
  return steps
}
