import QtQuick
import "../logic/words.mjs" as Words

// The planned weekdays (spec §6): seven chips in the person's week order; a click sends the whole new set. Programs
// asks for larger chips of one size (facelift spec §3: 52px wide, base) through chipWidth and chipHeight.
Row {
    id: chips

    property var days: []            // weekdays 0 = Monday
    property string weekStart: "mon"
    // A fixed size for every chip; 0 keeps each chip's own size.
    property int chipWidth: 0
    property int chipHeight: 0
    signal changed(var days)

    readonly property var order: chips.weekStart === "sun" ? [6, 0, 1, 2, 3, 4, 5] : [0, 1, 2, 3, 4, 5, 6]

    spacing: Preferences.sGapS

    Repeater {
        model: chips.order
        Chip {
            objectName: "day-" + modelData
            width: chips.chipWidth > 0 ? chips.chipWidth : implicitWidth
            height: chips.chipHeight > 0 ? chips.chipHeight : implicitHeight
            text: Words.weekdayShort(modelData)
            chosen: chips.days.indexOf(modelData) >= 0
            onToggled: {
                const next = chosen ? chips.days.filter(d => d !== modelData) : chips.days.concat([modelData])
                chips.changed(next.sort((a, b) => a - b))
            }
        }
    }
}
