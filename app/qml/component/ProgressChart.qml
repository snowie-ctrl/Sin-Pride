import QtQuick
import "../logic/charts.mjs" as Charts
import "../logic/units.mjs" as Units

// One exercise's chart (spec §6): a line through a point a workout, gold dots where a record was set, the highest and
// lowest values at the left edge. Where the points sit is charts.mjs's (table-tested); this only draws them. Each
// point also has a small invisible-looking marker item, so the page tests can count points and crowns.
Item {
    id: chart

    property var values: []       // a value or null per workout, oldest first
    property var crowned: []      // true for a workout that set a record
    property string unit: ""
    readonly property var plotted: Charts.plot(chart.values, chart.width, chart.height, 24)

    onPlottedChanged: canvas.requestPaint()
    onCrownedChanged: canvas.requestPaint()

    Rectangle {
        anchors.fill: parent
        radius: Preferences.controlRadius
        color: Preferences.surfaceArt
    }

    Canvas {
        id: canvas
        anchors.fill: parent
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            const points = chart.plotted.points
            if (!points.length)
                return
            ctx.strokeStyle = Preferences.accentColor
            ctx.lineWidth = 2
            ctx.beginPath()
            points.forEach((p, i) => i ? ctx.lineTo(p.x, p.y) : ctx.moveTo(p.x, p.y))
            ctx.stroke()
            for (const p of points) {
                const crown = chart.crowned[p.index] === true
                ctx.beginPath()
                ctx.fillStyle = crown ? Preferences.goldColor : Preferences.accentColor
                ctx.arc(p.x, p.y, crown ? 6 : 4, 0, 2 * Math.PI)
                ctx.fill()
            }
        }
    }

    Repeater {
        model: chart.plotted.points
        Item {
            required property var modelData
            objectName: chart.crowned[modelData.index] === true ? "chartCrown" : "chartPoint"
            x: modelData.x - 6
            y: modelData.y - 6
            width: 12
            height: 12
        }
    }

    Text {
        objectName: "chartHigh"
        x: 8
        y: 4
        text: chart.plotted.high === null ? "" : Units.number(chart.plotted.high) + " " + chart.unit
        color: Preferences.textMuted
        font.family: Preferences.appFont
        font.pixelSize: Preferences.fontSizeCaption
    }
    Text {
        objectName: "chartLow"
        x: 8
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 4
        visible: chart.plotted.low !== chart.plotted.high
        text: chart.plotted.low === null ? "" : Units.number(chart.plotted.low) + " " + chart.unit
        color: Preferences.textMuted
        font.family: Preferences.appFont
        font.pixelSize: Preferences.fontSizeCaption
    }
}
