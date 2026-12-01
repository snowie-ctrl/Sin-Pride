import QtQuick
import "../logic/words.mjs" as Words

// The week as a short list (facelift spec §3 Today, layout B): one row per day, the weekday on the left and its state
// on the right: "Done" in the accent, "Today" on today's row, "Planned" muted. A past day with no workout is just a
// day: Pride never marks a miss, so such a row has no state at all.
Column {
    id: strip
    objectName: "weekStrip"

    property var days: []            // GET /today's week
    property string todayIso: ""

    spacing: Math.round(4 * Preferences.sizeScale)

    Repeater {
        model: strip.days
        Rectangle {
            id: cell
            required property var modelData
            objectName: "dayCell-" + modelData.weekday
            readonly property bool done: modelData.done
            readonly property bool planned: modelData.planned
            readonly property bool isToday: modelData.date === strip.todayIso

            width: strip.width
            height: Math.round(34 * Preferences.sizeScale)
            radius: Preferences.sControlRadius
            color: cell.isToday ? Preferences.accentSubtle : "transparent"

            Text {
                anchors { left: parent.left; leftMargin: Preferences.sGapS; verticalCenter: parent.verticalCenter }
                text: Words.weekdayLong(cell.modelData.weekday)
                color: cell.isToday ? Preferences.textPrimary : Preferences.textSecondary
                font.family: Preferences.appFont
                font.pixelSize: Preferences.sLabel
            }
            Row {
                anchors { right: parent.right; rightMargin: Preferences.sGapS; verticalCenter: parent.verticalCenter }
                spacing: Math.round(4 * Preferences.sizeScale)
                // Today's row, once its workout is done, reads "Today · Done": the day stays named.
                Text {
                    objectName: "dayTodayMark"
                    visible: cell.done && cell.isToday
                    text: Words.today + " ·"
                    color: Preferences.textPrimary
                    font.family: Preferences.appFont
                    font.pixelSize: Preferences.sLabel
                    font.weight: Font.DemiBold
                }
                Text {
                    objectName: "dayMarker"
                    visible: text.length > 0
                    text: cell.done ? Words.dayDone : cell.isToday ? Words.today : cell.planned ? Words.dayPlanned : ""
                    color: cell.done ? Preferences.accentColor : cell.isToday ? Preferences.textPrimary : Preferences.textMuted
                    font.family: Preferences.appFont
                    font.pixelSize: Preferences.sLabel
                    font.weight: cell.done || cell.isToday ? Font.DemiBold : Font.Normal
                }
            }
        }
    }
}
