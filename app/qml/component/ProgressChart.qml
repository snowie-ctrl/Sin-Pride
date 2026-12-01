import QtQuick
import "../logic/charts.mjs" as Charts
import "../logic/units.mjs" as Units
import "../logic/words.mjs" as Words

// One exercise's chart (spec §6; facelift spec §3): a value axis with gridlines on round steps, a line through a point
// a workout with a soft accent fill under it, gold dots where a record was set, the highest value named over its
// point, and dates along the foot. Where things sit is charts.mjs's (table-tested); this only draws them. Each point
// also has a small invisible marker item, so the page tests can count points and crowns.
Item {
    id: chart

    property var values: []       // a value or null per workout, oldest first
    property var crowned: []      // true for a workout that set a record
    property var dates: []        // each workout's day (ISO), oldest first
    property string unit: ""

    readonly property int gutter: Math.round(64 * Preferences.sizeScale)     // the value axis' labels
    readonly property int foot: Math.round(26 * Preferences.sizeScale)       // the dates
    readonly property int headroom: Math.round(24 * Preferences.sizeScale)   // the highest value's label
    readonly property real rightEdge: chart.width - Math.round(12 * Preferences.sizeScale)
    readonly property real bottomEdge: chart.height - chart.foot
    readonly property var given: (chart.values || []).filter(v => v !== null && v !== undefined && !isNaN(v))
    readonly property var range: Charts.axis(chart.given.length ? Math.min(...chart.given) : null,
                                             chart.given.length ? Math.max(...chart.given) : null, 4)
    readonly property var plotted: Charts.plotIn(chart.values, chart.gutter, chart.headroom, chart.rightEdge,
                                                 chart.bottomEdge, chart.range.low, chart.range.high)
    readonly property var highest: chart.plotted.points.reduce((best, p) => best === null || p.value > best.value ? p : best, null)
    readonly property var marks: Charts.dateMarks((chart.values || []).length,
                                                  Math.floor((chart.rightEdge - chart.gutter) / Math.round(90 * Preferences.sizeScale)))

    function yOf(value) { return Charts.yOf(value, chart.headroom, chart.bottomEdge, chart.range.low, chart.range.high) }
    function xOf(index) { return Charts.xOf(index, (chart.values || []).length, chart.gutter, chart.rightEdge) }

    onPlottedChanged: canvas.requestPaint()
    onCrownedChanged: canvas.requestPaint()

    Canvas {
        id: canvas
        anchors.fill: parent
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            // The gridlines, one a step of the axis.
            ctx.strokeStyle = Preferences.borderColor
            ctx.lineWidth = 1
            for (const tick of chart.range.ticks) {
                const y = Math.round(chart.yOf(tick)) + 0.5
                ctx.beginPath()
                ctx.moveTo(chart.gutter, y)
                ctx.lineTo(chart.rightEdge, y)
                ctx.stroke()
            }
            const points = chart.plotted.points
            if (!points.length)
                return
            // The soft fill under the line.
            const a = Preferences.accentColor
            ctx.fillStyle = "rgba(" + Math.round(a.r * 255) + "," + Math.round(a.g * 255) + "," + Math.round(a.b * 255) + ",0.14)"
            ctx.beginPath()
            ctx.moveTo(points[0].x, chart.bottomEdge)
            points.forEach(p => ctx.lineTo(p.x, p.y))
            ctx.lineTo(points[points.length - 1].x, chart.bottomEdge)
            ctx.closePath()
            ctx.fill()
            // The line, then a dot a workout: gold where a record was set.
            ctx.strokeStyle = Preferences.accentColor
            ctx.lineWidth = 2.5 * Preferences.sizeScale
            ctx.beginPath()
            points.forEach((p, i) => i ? ctx.lineTo(p.x, p.y) : ctx.moveTo(p.x, p.y))
            ctx.stroke()
            for (const p of points) {
                const crown = chart.crowned[p.index] === true
                ctx.beginPath()
                ctx.fillStyle = crown ? Preferences.goldColor : Preferences.accentColor
                ctx.arc(p.x, p.y, (crown ? 6 : 4.5) * Preferences.sizeScale, 0, 2 * Math.PI)
                ctx.fill()
            }
        }
    }

    // The value axis' labels, beside their gridlines.
    Repeater {
        model: chart.range.ticks
        Text {
            required property var modelData
            objectName: "chartTick"
            x: 0
            width: chart.gutter - Math.round(10 * Preferences.sizeScale)
            y: chart.yOf(modelData) - height / 2
            horizontalAlignment: Text.AlignRight
            text: Units.number(modelData) + " " + chart.unit
            color: Preferences.textMuted
            font.family: Preferences.appFont
            font.pixelSize: Preferences.sCaption
        }
    }

    // The dates along the foot, thinned out from the newest when they would crowd.
    Repeater {
        model: chart.marks
        Text {
            required property var modelData
            objectName: "chartDate"
            x: Math.max(0, Math.min(chart.width - width, chart.xOf(modelData) - width / 2))
            y: chart.bottomEdge + Math.round(6 * Preferences.sizeScale)
            text: chart.dates[modelData] ? Words.longDay(chart.dates[modelData]) : ""
            color: Preferences.textMuted
            font.family: Preferences.appFont
            font.pixelSize: Preferences.sCaption
        }
    }

    Repeater {
        model: chart.plotted.points
        Item {
            required property var modelData
            objectName: chart.crowned[modelData.index] === true ? "chartCrown" : "chartPoint"
            x: modelData.x - width / 2
            y: modelData.y - height / 2
            width: Math.round(12 * Preferences.sizeScale)
            height: width
        }
    }

    // The highest value, named over its point.
    Text {
        objectName: "chartHigh"
        visible: chart.highest !== null
        x: chart.highest ? Math.max(chart.gutter, Math.min(chart.width - width, chart.highest.x - width / 2)) : 0
        y: chart.highest ? Math.max(0, chart.highest.y - height - Math.round(8 * Preferences.sizeScale)) : 0
        text: chart.plotted.high === null ? "" : Units.number(chart.plotted.high) + " " + chart.unit
        color: Preferences.textSecondary
        font.family: Preferences.appFont
        font.pixelSize: Preferences.sCaption
        font.weight: Font.DemiBold
    }
}
