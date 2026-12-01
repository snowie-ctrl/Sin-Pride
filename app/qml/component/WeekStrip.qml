import QtQuick
import "../logic/words.mjs" as Words

// The week as a short list (facelift spec §3 Today, layout B): one row per day, the weekday on the left and its state
// on the right: "Done" in the accent, "Today" on today's row, "Planned" muted. A past day with no workout is just a
// day: Pride never marks a miss, so such a row has no state at all.
// On set days (routine planning spec §2) each row also names that day's routine, or "Rest", before its state
// ("Upper · Done"), and "Planned" is left out: the routine's name already says it. A past day with a routine and no
// workout shows only the routine's name, muted.
Column {
    id: strip
    objectName: "weekStrip"

    property var days: []            // GET /today's week
    property string todayIso: ""
    property string schedule: "rotation"
    readonly property bool byDay: strip.schedule === "days"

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
            readonly property bool past: modelData.date < strip.todayIso
            readonly property var routine: modelData.routine || null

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
                // On set days: the day's routine, or Rest; muted when it is Rest, or the day passed with no workout.
                Text {
                    objectName: "dayRoutine"
                    visible: strip.byDay
                    text: cell.routine ? cell.routine.title : Words.restWord
                    color: (cell.past && !cell.done) || !cell.routine ? Preferences.textMuted : Preferences.textSecondary
                    font.family: Preferences.appFont
                    font.pixelSize: Preferences.sLabel
                }
                // The separator between the routine and a state, only when a state follows.
                Text {
                    visible: strip.byDay && (todayMark.visible || marker.visible)
                    text: "·"
                    color: Preferences.textMuted
                    font.family: Preferences.appFont
                    font.pixelSize: Preferences.sLabel
                }
                // Today's row, once its workout is done, reads "Today · Done": the day stays named.
                Text {
                    id: todayMark
                    objectName: "dayTodayMark"
                    visible: cell.done && cell.isToday
                    text: Words.today + " ·"
                    color: Preferences.textPrimary
                    font.family: Preferences.appFont
                    font.pixelSize: Preferences.sLabel
                    font.weight: Font.DemiBold
                }
                Text {
                    id: marker
                    objectName: "dayMarker"
                    visible: text.length > 0
                    text: cell.done ? Words.dayDone : cell.isToday ? Words.today
                          : cell.planned && !strip.byDay ? Words.dayPlanned : ""
                    color: cell.done ? Preferences.accentColor : cell.isToday ? Preferences.textPrimary : Preferences.textMuted
                    font.family: Preferences.appFont
                    font.pixelSize: Preferences.sLabel
                    font.weight: cell.done || cell.isToday ? Font.DemiBold : Font.Normal
                }
            }
        }
    }
}
