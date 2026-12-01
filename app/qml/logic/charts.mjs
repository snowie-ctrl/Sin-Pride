// The Progress page's numbers (spec §6): where a chart's points sit, and workouts per week. Pure, so they are
// table-tested; the drawing is ProgressChart.qml's and WeekBars' in ProgressPage.qml.

function dayNumber(iso) {
    const [y, m, d] = String(iso).split("-").map(Number)
    return Date.UTC(y, m - 1, d) / 86400000
}
function isoOf(n) { return new Date(n * 86400000).toISOString().slice(0, 10) }

// values: a number or null per workout, oldest first. A null (that workout has no value for this view) is left out,
// keeping its place on the time line. One value, or values all equal, sit in the middle.
export function plot(values, width, height, pad) {
    const shown = (values || []).map((v, i) => ({ v: v, i: i }))
                                .filter(p => p.v !== null && p.v !== undefined && !isNaN(p.v))
    if (!shown.length)
        return { points: [], low: null, high: null }
    const low = Math.min(...shown.map(p => p.v))
    const high = Math.max(...shown.map(p => p.v))
    const count = values.length
    const innerW = width - 2 * pad
    const innerH = height - 2 * pad
    return { low: low, high: high,
             points: shown.map(p => ({ index: p.i, value: p.v,
                                       x: count === 1 ? width / 2 : pad + innerW * p.i / (count - 1),
                                       y: high === low ? height / 2 : pad + innerH * (1 - (p.v - low) / (high - low)) })) }
}

// Where a value sits between top (the range's high) and bottom (its low); a flat range sits in the middle.
export function yOf(value, top, bottom, low, high) {
    return high === low ? (top + bottom) / 2 : top + (bottom - top) * (1 - (value - low) / (high - low))
}

// Where workout `index` of `count` sits between left and right; one workout sits in the middle.
export function xOf(index, count, left, right) {
    return count === 1 ? (left + right) / 2 : left + (right - left) * index / (count - 1)
}

// A value axis that reads well (facelift spec §3): about `count` gridlines on round steps (1, 2, 2.5 or 5 times a
// power of ten) that hold low..high. One value, or values all equal, get a step either side.
export function axis(low, high, count) {
    if (low === null || high === null || low === undefined || high === undefined)
        return { low: null, high: null, ticks: [] }
    let lo = low
    let hi = high
    if (hi === lo) {
        const pad = Math.abs(lo) > 0 ? Math.abs(lo) * 0.1 : 1
        lo -= pad
        hi += pad
        if (low >= 0 && lo < 0)
            lo = 0
    }
    const raw = (hi - lo) / Math.max(1, count - 1)
    const power = Math.pow(10, Math.floor(Math.log10(raw)))
    const step = [1, 2, 2.5, 5, 10].map(m => m * power).find(s => s >= raw - 1e-9)
    const first = Math.floor(lo / step + 1e-9) * step
    const last = Math.ceil(hi / step - 1e-9) * step
    const ticks = []
    for (let i = 0; i <= Math.round((last - first) / step); ++i)
        ticks.push(Number((first + i * step).toFixed(6)))
    return { low: ticks[0], high: ticks[ticks.length - 1], ticks: ticks }
}

// Like plot, but inside a box (the chart's area beside its value axis) and on the axis' range, so the points meet the
// gridlines. low and high are the points' own lowest and highest values, for the label over the highest.
export function plotIn(values, left, top, right, bottom, low, high) {
    const shown = (values || []).map((v, i) => ({ v: v, i: i }))
                                .filter(p => p.v !== null && p.v !== undefined && !isNaN(p.v))
    if (!shown.length || low === null || high === null)
        return { points: [], low: null, high: null }
    const count = values.length
    return { low: Math.min(...shown.map(p => p.v)), high: Math.max(...shown.map(p => p.v)),
             points: shown.map(p => ({ index: p.i, value: p.v, x: xOf(p.i, count, left, right),
                                       y: yOf(p.v, top, bottom, low, high) })) }
}

// Which of `count` places get a date label when only `most` fit: every step-th, counted back from the newest, so the
// newest is always named.
export function dateMarks(count, most) {
    if (count <= 0)
        return []
    const step = Math.ceil(count / Math.max(1, most))
    const out = []
    for (let i = 0; i < count; ++i)
        if ((count - 1 - i) % step === 0)
            out.push(i)
    return out
}

// The last `weeks` weeks by the profile's week start (plan decision 23), oldest first, each with how many workouts
// it holds. history: [{performedOn}], in any order.
export function weekly(history, weekStart, todayIso, weeks) {
    const today = dayNumber(todayIso)
    const weekday = (new Date(today * 86400000).getUTCDay() + 6) % 7       // 0 = Monday
    const back = weekStart === "sun" ? (weekday + 1) % 7 : weekday
    const first = today - back - 7 * (weeks - 1)
    const out = []
    for (let w = 0; w < weeks; ++w)
        out.push({ start: isoOf(first + 7 * w), count: 0 })
    for (const h of history || []) {
        const d = dayNumber(h.performedOn)
        if (d >= first && d < first + 7 * weeks)
            out[Math.floor((d - first) / 7)].count++
    }
    return out
}
