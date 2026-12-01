import QtQuick
import QtQuick.Controls
import "../logic/words.mjs" as Words

// A set-days program's week (routine planning spec §2, Programs): seven slots in the person's week order, each
// showing its routine's name or "Rest". A click opens a short list of the program's routines and Rest; a pick sends
// the whole new week (every day that holds a routine), as DayChips sends its whole set.
Row {
    id: slots

    property var days: []            // [{weekday, routineId}], only the days that hold a routine
    property var routines: []        // the program's routines, [{id, title}]
    property string weekStart: "mon"
    signal changed(var days)

    readonly property var order: slots.weekStart === "sun" ? [6, 0, 1, 2, 3, 4, 5] : [0, 1, 2, 3, 4, 5, 6]
    readonly property int slotWidth: Math.floor((slots.width - 6 * slots.spacing) / 7)

    function routineOn(weekday) {
        const day = slots.days.find(d => d.weekday === weekday)
        return day && day.routineId ? day.routineId : 0
    }
    function titleOf(routineId) {
        const found = slots.routines.find(r => r.id === routineId)
        return found ? found.title : Words.restWord
    }
    // The week with this day set to the routine, or to rest (0), sorted by weekday.
    function withDay(weekday, routineId) {
        const kept = slots.days.filter(d => d.weekday !== weekday && d.routineId)
                               .map(d => ({ weekday: d.weekday, routineId: d.routineId }))
        if (routineId > 0)
            kept.push({ weekday: weekday, routineId: routineId })
        return kept.sort((a, b) => a.weekday - b.weekday)
    }

    spacing: Preferences.sGapS

    Repeater {
        model: slots.order
        Rectangle {
            id: slot
            required property int modelData
            readonly property int routineId: slots.routineOn(slot.modelData)
            objectName: "daySlot-" + slot.modelData
            width: slots.slotWidth
            height: Math.round(64 * Preferences.sizeScale)
            radius: Preferences.sControlRadius
            color: slotMouse.containsMouse ? Preferences.backgroundTertiary
                                           : (slot.routineId > 0 ? Preferences.accentSubtle : Preferences.backgroundSecondary)
            border.width: 1
            border.color: slot.routineId > 0 ? Preferences.accentColor : Preferences.borderColor
            Accessible.role: Accessible.Button
            Accessible.name: Words.dayRoutine(slot.modelData, slots.titleOf(slot.routineId))

            Column {
                anchors.centerIn: parent
                width: parent.width - Preferences.sGapS
                spacing: Math.round(2 * Preferences.sizeScale)
                Eyebrow {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: Words.weekdayShort(slot.modelData)
                }
                Text {
                    objectName: "daySlotText"
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: slots.titleOf(slot.routineId)
                    color: slot.routineId > 0 ? Preferences.textPrimary : Preferences.textMuted
                    font.family: Preferences.appFont
                    font.pixelSize: Preferences.sLabel
                    font.weight: slot.routineId > 0 ? Font.DemiBold : Font.Normal
                }
            }

            MouseArea {
                id: slotMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: pickMenu.open()
            }

            // The program's routines and Rest, under the slot.
            Popup {
                id: pickMenu
                y: slot.height + Preferences.sGapS
                width: Math.max(slot.width, Math.round(220 * Preferences.sizeScale))
                modal: true
                dim: false
                padding: Preferences.sGapS
                background: Rectangle {
                    radius: Preferences.sRadius
                    color: Preferences.backgroundSecondary
                    border.color: Preferences.borderColor
                }
                Column {
                    width: parent.width
                    spacing: Math.round(4 * Preferences.sizeScale)
                    Repeater {
                        model: slots.routines
                        PickRow {
                            required property var modelData
                            objectName: "daySlotOption-" + modelData.id
                            text: modelData.title
                            chosen: modelData.id === slot.routineId
                            onPicked: {
                                pickMenu.close()
                                if (modelData.id !== slot.routineId)
                                    slots.changed(slots.withDay(slot.modelData, modelData.id))
                            }
                        }
                    }
                    PickRow {
                        objectName: "daySlotOption-rest"
                        text: Words.restWord
                        chosen: slot.routineId === 0
                        onPicked: {
                            pickMenu.close()
                            if (slot.routineId !== 0)
                                slots.changed(slots.withDay(slot.modelData, 0))
                        }
                    }
                }
            }
        }
    }

    // A line of a slot's list.
    component PickRow: Rectangle {
        id: pickRow
        property string text: ""
        property bool chosen: false
        signal picked()
        width: parent ? parent.width : 0
        height: Math.round(36 * Preferences.sizeScale)
        radius: Preferences.sControlRadius
        color: pickMouse.containsMouse ? Preferences.backgroundTertiary : (pickRow.chosen ? Preferences.accentSubtle : "transparent")
        Text {
            x: Math.round(10 * Preferences.sizeScale)
            anchors.verticalCenter: parent.verticalCenter
            text: pickRow.text
            color: pickRow.chosen ? Preferences.accentColor : Preferences.textPrimary
            font.family: Preferences.appFont
            font.pixelSize: Preferences.sBody
        }
        MouseArea {
            id: pickMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: pickRow.picked()
        }
    }
}
