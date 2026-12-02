// Log a workout's working copy (spec §6, layout L2) as plain values: a card per exercise, each with its sets. Every
// function returns new values and never changes what it was given, so the page assigns the result and QML sees the
// change. Filling a routine's cards follows plan decision 8; what is sent follows docs/api.md (Workouts).
import * as Words from "words.mjs"
import * as Units from "units.mjs"

const LB_IN_KG = 0.45359237

function given(v) { return v !== null && v !== undefined && v !== "" }
function kg(weight, unit) { return given(weight) ? Number(weight) * (unit === "lb" ? LB_IN_KG : 1) : null }
function dayNumber(iso) {
    const [y, m, d] = String(iso).split("-").map(Number)
    return Date.UTC(y, m - 1, d) / 86400000
}
function isoOf(n) { return new Date(n * 86400000).toISOString().slice(0, 10) }

export function shiftDay(iso, days) { return isoOf(dayNumber(iso) + days) }

// A set with nothing filled, in the person's units for a weight × reps exercise (the only one that must carry one).
export function emptySet(measure, units) {
    return { warmup: false, weight: null, weightUnit: measure === "weight_reps" ? units : null, reps: null,
             seconds: null, distance: null, distanceUnit: null }
}

let nextKey = 1
function card(exerciseId, itemId, measure, sets, more) {
    return Object.assign({ key: nextKey++, exerciseId: exerciseId, itemId: itemId, measure: measure, suggestion: null,
                           item: null, note: null, sets: sets }, more || {})
}

// prideRules.setTargets: one target a set, from a ramp, or the plain targets repeated `sets` times.
export function setTargets(item) {
    if (Units.hasRamp(item))
        return item.ramp.map(s => ({ repsMin: s.repsMin, repsMax: s.repsMax,
                                     weight: given(s.targetWeight) ? s.targetWeight : null,
                                     unit: given(s.targetWeight) ? item.targetUnit : null }))
    const one = { repsMin: item.repsMin, repsMax: item.repsMax,
                  weight: given(item.targetWeight) ? item.targetWeight : null,
                  unit: given(item.targetWeight) ? item.targetUnit : null }
    const out = []
    for (let i = 0; i < Math.max(1, item.sets || 1); ++i)
        out.push(Object.assign({}, one))
    return out
}

// Plan decision 8, set by set (routine-planning spec section 1): set n copies last time's working set n (or its last
// one); set n's target weight now above what was lifted there (a step-up taken) wins, with set n's bottom rep; no last
// time: set n's own target. A plain item's targets are the same on every set, so it fills as it always has.
function plannedSets(item, units) {
    const last = item.last ? item.last.sets.filter(s => !s.warmup) : []
    const lifting = item.measure === "weight_reps" || item.measure === "reps"
    const targets = lifting ? setTargets(item) : null
    const sets = []
    const count = lifting ? targets.length : Math.max(1, item.sets || 1)
    for (let i = 0; i < count; ++i) {
        const from = last.length ? last[Math.min(i, last.length - 1)] : null
        const set = emptySet(item.measure, units)
        if (lifting) {
            const t = targets[i]
            const raised = given(t.weight) && (!from || !given(from.weight)
                                               || kg(t.weight, t.unit) > kg(from.weight, from.weightUnit) + 1e-6)
            if (raised) {
                set.weight = t.weight
                set.weightUnit = t.unit
                set.reps = t.repsMin
            } else if (from) {
                set.weight = from.weight
                if (given(from.weight))
                    set.weightUnit = from.weightUnit
                set.reps = from.reps
            } else {
                set.reps = t.repsMin
            }
            if (item.measure === "reps" && !given(set.weight))
                set.weightUnit = null
        } else if (item.measure === "time") {
            set.seconds = from ? from.seconds : item.targetSeconds
        } else {
            set.distance = from ? from.distance : item.targetDistance
            set.distanceUnit = from ? from.distanceUnit : item.distanceUnit
            set.seconds = from ? from.seconds : item.targetSeconds
        }
        sets.push(set)
    }
    return sets
}

export function fromDraft(draft, units) {
    return (draft.items || []).map(item => card(item.exerciseId, item.id, item.measure, plannedSets(item, units),
                                                { suggestion: item.suggestion || null, item: item }))
}

export function fromWorkout(workout) {
    return (workout.exercises || []).map(e => card(e.exerciseId, e.itemId, e.measure,
                                                   e.sets.map(s => Object.assign({}, s)), { note: e.note }))
}

export function newCard(exerciseId, measure, units) {
    return card(exerciseId, null, measure, [emptySet(measure, units)])
}

function replaced(cards, index, changed) {
    return cards.map((c, i) => i === index ? Object.assign({}, c, changed) : c)
}

export function withSet(cards, cardIndex, setIndex, set) {
    return replaced(cards, cardIndex, { sets: cards[cardIndex].sets.map((s, i) => i === setIndex ? set : s) })
}

export function withoutSet(cards, cardIndex, setIndex) {
    return replaced(cards, cardIndex, { sets: cards[cardIndex].sets.filter((s, i) => i !== setIndex) })
}

// "+": a copy of the card's last set as a working set, or an empty one.
export function addSet(cards, cardIndex, units) {
    const sets = cards[cardIndex].sets
    const next = sets.length ? Object.assign({}, sets[sets.length - 1], { warmup: false })
                             : emptySet(cards[cardIndex].measure, units)
    return replaced(cards, cardIndex, { sets: sets.concat([next]) })
}

export function withCard(cards, added) { return cards.concat([added]) }
export function withoutCard(cards, cardIndex) { return cards.filter((c, i) => i !== cardIndex) }

export function counts(cards) {
    return { exercises: cards.length, sets: cards.reduce((n, c) => n + c.sets.length, 0) }
}

// Only the measure's own fields go (spec §4), and a unit only with its number.
function cleanSet(s, measure) {
    const set = { warmup: !!s.warmup, weight: null, weightUnit: null, reps: null, seconds: null, distance: null,
                  distanceUnit: null }
    if (measure === "weight_reps" || measure === "reps") {
        set.reps = given(s.reps) ? s.reps : null
        if (given(s.weight)) {
            set.weight = s.weight
            set.weightUnit = s.weightUnit
        } else if (measure === "weight_reps") {
            set.weightUnit = null
        }
    } else if (measure === "time") {
        set.seconds = given(s.seconds) ? s.seconds : null
    } else {
        if (given(s.distance)) {
            set.distance = s.distance
            set.distanceUnit = s.distanceUnit
        }
        set.seconds = given(s.seconds) ? s.seconds : null
    }
    return set
}

export function toBody(clientId, performedOn, routineId, note, cards) {
    return { clientId: clientId, performedOn: performedOn, routineId: routineId ? routineId : null,
             note: given(note) && String(note).trim().length ? String(note) : null,
             exercises: cards.map(c => ({ exerciseId: c.exerciseId, itemId: c.itemId || null, note: c.note || null,
                                          sets: c.sets.map(s => cleanSet(s, c.measure)) })) }
}

function n(v) { return given(v) ? Units.number(v) : "—" }

// The weight's own unit rides along only when it is not the person's (spec §5: a set entered in lb shows in lb).
function weightWords(s, units) {
    return given(s.weightUnit) && units && s.weightUnit !== units ? `${n(s.weight)} ${s.weightUnit}` : n(s.weight)
}

// A chip's words (the mockups' "135 × 12").
export function setLabel(s, measure, units) {
    if (measure === "weight_reps")
        return `${weightWords(s, units)} × ${n(s.reps)}`
    if (measure === "reps")
        return given(s.weight) ? `${Words.repsCount(n(s.reps))} +${Units.weight(s.weight, s.weightUnit)}` : Words.repsCount(n(s.reps))
    if (measure === "time")
        return given(s.seconds) ? Units.duration(s.seconds) : "—"
    const parts = []
    if (given(s.distance))
        parts.push(Units.distance(s.distance, s.distanceUnit))
    if (given(s.seconds))
        parts.push(Units.duration(s.seconds))
    return parts.length ? parts.join(" · ") : "—"
}

// Last time's working sets in a line: "135 × 12, 12, 11" when the weight held, else each set.
export function setsLine(sets, measure, units) {
    const working = (sets || []).filter(s => !s.warmup)
    if (!working.length)
        return ""
    if (measure === "weight_reps" && working.every(s => s.weight === working[0].weight && s.weightUnit === working[0].weightUnit))
        return `${weightWords(working[0], units)} × ${working.map(s => n(s.reps)).join(", ")}`
    return working.map(s => setLabel(s, measure, units)).join(", ")
}

// The suggestion chip's "3×12": how many sets of what, when they were all the same.
export function lastShort(last, measure) {
    const working = last ? last.sets.filter(s => !s.warmup) : []
    if (!working.length)
        return ""
    const key = measure === "time" ? "seconds" : "reps"
    const values = working.map(s => s[key])
    const show = v => measure === "time" ? Units.duration(v) : n(v)
    if (values.every(v => v === values[0]))
        return `${working.length}×${show(values[0])}`
    return values.map(show).join(", ")
}

// A ramp step-up's new weights: each set's weight plus the shift, in the ramp's unit; [] when there is no weighted
// ramp or no shift. Taking the step-up adds the same shift on the server (routine-planning spec section 1).
export function shiftedWeights(item, s) {
    if (!s || !given(s.shift) || !Units.hasRamp(item)
            || !item.ramp.every(set => given(set.targetWeight)))
        return []
    return item.ramp.map(set => Math.round((Number(set.targetWeight) + Number(s.shift)) * 100) / 100)
}

// What a step-up proposes, in words. `item` is optional: with it, a shifted ramp reads as its new weights; without
// it, as the shift itself.
export function proposal(s, item) {
    if (given(s.shift)) {
        const weights = shiftedWeights(item, s)
        return weights.length ? Words.rampWeights(weights, s.unit) : Words.rampShiftBy(Units.weight(s.shift, s.unit))
    }
    if (given(s.repsShift))
        return Words.moreRepsEach(s.repsShift)
    if (given(s.weight))
        return Units.weight(s.weight, s.unit)
    if (given(s.repsMin))
        return `${s.repsMin}–${s.repsMax} reps`
    return Units.duration(s.seconds)
}

// What taking a suggestion earned, in words. A ramp's step-up goes up by the same amount on every set; its new
// weights read in full when the item is known.
export function earned(name, s, item) {
    if (given(s.repsShift))
        return Words.earnedRepsEach(name, s.repsShift)
    if (given(s.shift) && shiftedWeights(item, s).length === 0)
        return Words.earnedShiftBy(name, Units.weight(s.shift, s.unit))
    return Words.earnedIt(name, proposal(s, item))
}

// The suggestion chip's words on Today and Log a workout: a ramp step-up says every set topped out; anything else
// says what last time was ("3×12 last time: try 140 lb").
export function chipText(item, s, measure) {
    if (given(s.shift) || given(s.repsShift))
        return Words.rampChip(proposal(s, item))
    return Words.suggestionChip(lastShort(item ? item.last : null, measure), proposal(s))
}

// A record as its set was entered (spec §5: a set entered in lb shows in lb).
export function recordText(r) {
    if (r.kind === "heaviest")
        return given(r.reps) ? `${Units.weight(r.weight, r.weightUnit)} × ${r.reps}` : Units.weight(r.weight, r.weightUnit)
    if (r.kind === "e1rm")
        return `${Words.estimatedShort} ${Units.weight(r.estimate, r.estimateUnit)}`
    if (r.kind === "reps")
        return `${r.reps} reps`
    if (r.kind === "time")
        return Units.duration(r.seconds)
    if (r.kind === "distance")
        return Units.distance(r.distance, r.distanceUnit)
    const unit = r.distanceUnit === "m" ? "km" : r.distanceUnit
    const per = r.distanceUnit === "m" ? r.seconds / (r.distance / 1000) : r.seconds / r.distance
    return `${Units.duration(per)} /${unit}`
}
